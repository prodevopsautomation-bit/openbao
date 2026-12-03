#!/usr/bin/env bash
# Stage 2 validation - macOS, Linux, WSL.
#
# Checks that the four files are present, that Compose can parse them, and
# that the three node configs are internally consistent. It does NOT start the
# cluster; that is Stage 3.
#
# Run it from the directory that holds docker-compose.yml:
#
#   chmod +x scripts/validate.sh
#   ./scripts/validate.sh
#
# Exit code 0 means everything passed.

set -u

FAILURES=0
WARNINGS=0

ok()   { echo "[ OK ] $1"; }
fail() { echo "[FAIL] $1"; FAILURES=$((FAILURES + 1)); }
warn() { echo "[WARN] $1"; WARNINGS=$((WARNINGS + 1)); }
info() { echo "       $1"; }
section() { echo; echo "== $1 =="; }

# ---------------------------------------------------------------------------
section "Working directory"

if [ ! -f docker-compose.yml ]; then
  fail "docker-compose.yml not found in the current directory."
  info "Change to the directory that holds docker-compose.yml and run this again."
  exit 1
fi
ok "Running in $(pwd)"

# ---------------------------------------------------------------------------
section "Tooling"

if ! command -v docker >/dev/null 2>&1; then
  fail "docker is not on PATH. Install Docker Engine or Docker Desktop."
else
  ok "docker client $(docker version --format '{{.Client.Version}}' 2>/dev/null)"

  if docker ps >/dev/null 2>&1; then
    ok "Docker engine is responding"
  else
    fail "Docker engine is not responding. Start it, then run this again."
    info "Linux: sudo systemctl start docker"
    info "macOS/Windows: start Docker Desktop and wait for Running."
  fi

  if COMPOSE_VERSION=$(docker compose version --short 2>/dev/null); then
    ok "docker compose ${COMPOSE_VERSION}"
  else
    fail "'docker compose' is unavailable. This lab needs Compose v2 or later, not the old docker-compose v1."
  fi
fi

# ---------------------------------------------------------------------------
section "Files"

for f in docker-compose.yml config/bao-1.hcl config/bao-2.hcl config/bao-3.hcl; do
  if [ -f "$f" ]; then ok "$f"; else fail "$f is missing"; fi
done

if [ -f .env ]; then
  ok ".env present"
else
  warn ".env not present. Defaults from docker-compose.yml will be used. Copy .env.example to .env to pin the image tag."
fi

if [ -f .gitignore ]; then
  ok ".gitignore present"
else
  warn ".gitignore not present. Copy gitignore.example to .gitignore before Stage 3 writes your unseal keys."
fi

# ---------------------------------------------------------------------------
section "Compose can parse the file"

if CONFIG_OUT=$(docker compose config 2>&1); then
  ok "docker compose config parsed without error"

  SERVICE_COUNT=$(docker compose config --services 2>/dev/null | grep -c '[^[:space:]]')
  if [ "$SERVICE_COUNT" -eq 3 ]; then
    ok "three services defined: $(docker compose config --services 2>/dev/null | tr '\n' ' ')"
  else
    fail "expected 3 services, found ${SERVICE_COUNT}"
  fi

  # The anchor must have been merged into every service. If a '<<:' line were
  # missing, that service would have no image at all. Asking Compose for the
  # resolved image list is the reliable way to check: counting text in the full
  # config output also matches the x-bao-common block itself.
  IMAGE_COUNT=$(docker compose config --images 2>/dev/null | grep -c 'openbao/openbao')
  if [ "$IMAGE_COUNT" -eq 3 ]; then
    ok "the x-bao-common anchor merged into all three services ($(docker compose config --images 2>/dev/null | head -1))"
  else
    fail "${IMAGE_COUNT} of 3 services resolved to an OpenBao image. Check the '<<: *bao-common' lines."
  fi
else
  fail "docker compose config failed:"
  printf '%s\n' "$CONFIG_OUT" | while IFS= read -r line; do info "$line"; done
fi

# ---------------------------------------------------------------------------
section "Node configuration consistency"

for n in bao-1 bao-2 bao-3; do
  path="config/${n}.hcl"
  [ -f "$path" ] || continue

  node_id=$(grep -oE 'node_id[[:space:]]*=[[:space:]]*"[^"]+"' "$path" | head -1 | sed -E 's/.*"([^"]+)".*/\1/')
  if [ -z "$node_id" ]; then
    fail "${n} : no node_id found"
  elif [ "$node_id" = "$n" ]; then
    ok "${n} : node_id is ${node_id}"
  else
    fail "${n} : node_id is '${node_id}' but the file is ${n}.hcl. Each node_id must be unique and match its node."
  fi

  joins=$(grep -oE 'leader_api_addr[[:space:]]*=[[:space:]]*"http://[^:]+:8200"' "$path" |
          sed -E 's#.*http://([^:]+):8200.*#\1#' | sort | tr '\n' ' ' | sed 's/ $//')
  expected=$(for x in bao-1 bao-2 bao-3; do [ "$x" != "$n" ] && echo "$x"; done | sort | tr '\n' ' ' | sed 's/ $//')
  if [ "$joins" = "$expected" ]; then
    ok "${n} : retry_join points at ${joins}"
  else
    fail "${n} : retry_join is [${joins}], expected [${expected}]"
  fi
  case " $joins " in
    *" $n "*) fail "${n} : retry_join lists itself. A node must list only its peers." ;;
  esac

  # mlock was removed in OpenBao 2.0.0 and disable_mlock is obsolete.
  # "= false" refuses to start; "= true" is accepted and ignored; absent is
  # correct. Strip comments first so the explanatory notes do not match.
  code=$(sed -e 's,//.*,,' -e 's,#.*,,' "$path")
  if printf '%s' "$code" | grep -qE 'disable_mlock[[:space:]]*=[[:space:]]*false'; then
    fail "${n} : disable_mlock = false. OpenBao 2.0.0+ refuses to start with this. Delete the line."
  elif printf '%s' "$code" | grep -qE 'disable_mlock[[:space:]]*=[[:space:]]*true'; then
    warn "${n} : disable_mlock = true is obsolete since OpenBao 2.0.0. Harmless, but delete it."
  else
    ok "${n} : no disable_mlock line (correct for OpenBao 2.0.0+)"
  fi

  # Read the actual value out of the comment-stripped text rather than looking
  # for the string anywhere in the file - the comments mention the correct path,
  # so a presence test would pass even after the setting itself was changed.
  storagepath=$(printf '%s' "$code" | sed -n 's/.*path[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' | head -1)
  if [ -z "$storagepath" ]; then
    fail "${n} : no storage path set. The storage block needs path = \"/openbao/file\"."
  elif [ "$storagepath" = "/openbao/file" ]; then
    ok "${n} : storage path is /openbao/file"
  else
    fail "${n} : storage path is '${storagepath}', expected /openbao/file. A named volume on any other path is created root-owned and the server cannot write to it."
  fi
done

# ---------------------------------------------------------------------------
section "Host ports"

PORTS="8200 8210 8220"
if [ -f .env ]; then
  P1=$(grep -E '^[[:space:]]*BAO_1_PORT[[:space:]]*=' .env | tail -1 | sed -E 's/.*=[[:space:]]*([0-9]+).*/\1/')
  P2=$(grep -E '^[[:space:]]*BAO_2_PORT[[:space:]]*=' .env | tail -1 | sed -E 's/.*=[[:space:]]*([0-9]+).*/\1/')
  P3=$(grep -E '^[[:space:]]*BAO_3_PORT[[:space:]]*=' .env | tail -1 | sed -E 's/.*=[[:space:]]*([0-9]+).*/\1/')
  if [ -n "$P1" ] && [ -n "$P2" ] && [ -n "$P3" ]; then PORTS="$P1 $P2 $P3"; fi
fi

for p in $PORTS; do
  in_use=""
  if command -v lsof >/dev/null 2>&1; then
    in_use=$(lsof -nP -iTCP:"$p" -sTCP:LISTEN 2>/dev/null | tail -n +2)
  elif command -v ss >/dev/null 2>&1; then
    in_use=$(ss -ltn "sport = :$p" 2>/dev/null | tail -n +2)
  fi
  if [ -n "$in_use" ]; then
    warn "port ${p} is already in use. Change it in .env before Stage 3, or stop whatever holds it."
  else
    ok "port ${p} is free"
  fi
done

# ---------------------------------------------------------------------------
echo
echo "-----------------------------------------------------------"
if [ "$FAILURES" -eq 0 ] && [ "$WARNINGS" -eq 0 ]; then
  echo "Stage 2 complete. All checks passed."
elif [ "$FAILURES" -eq 0 ]; then
  echo "Stage 2 complete. ${WARNINGS} warning(s) - read them, but nothing is broken."
else
  echo "${FAILURES} check(s) failed, ${WARNINGS} warning(s)."
  echo "See 06-troubleshooting.md for each message."
fi
echo "Nothing has been started. Stage 3 runs 'docker compose up -d'."
echo "-----------------------------------------------------------"

exit "$FAILURES"
