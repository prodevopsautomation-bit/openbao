# Changelog

All notable changes to this documentation and its lab files.

This file exists so that a viewer who cloned the repository three months ago can
tell what changed and whether it affects them. Entries are newest first.

Format: each entry says what changed, and - where it matters - **why**, because
a correction to a technical claim is more useful than a note that a file was
edited.

Versioning: `MAJOR.MINOR.PATCH` for the documentation set as a whole.

- **MAJOR** - a lab file changed in a way that breaks a cluster built from an
  earlier version.
- **MINOR** - a stage was added, or a document was substantially rewritten.
- **PATCH** - corrections, clarifications, typos.

---

## 1.0.0 - 2026-12-02

First release. Covers Stage 2 and the shared prerequisites.

### Added

- `prerequisites/` - Docker installation per operating system, four verification
  commands, recommended Visual Studio Code extensions, and a plain statement of
  what the labs do to your machine.
- `stage-02-compose-file/` - the full Stage 2 set:
  - `01-folder-layout.md`
  - `02-compose-line-by-line.md`
  - `03-node-config-line-by-line.md`
  - `04-settings-reference.md`
  - `05-lab-steps.md`
  - `06-troubleshooting.md`
  - `07-what-changes-later.md`
  - `diagrams/` - cluster topology, file layout, ports and addresses, bootstrap
    order. Each drawn as both plain text and Mermaid.
- `stage-02-compose-file/files/` - the lab file set, ready to copy:
  `docker-compose.yml`, three node configs, `.env.example`,
  `gitignore.example`, and `scripts/validate.ps1` / `scripts/validate.sh`.

### Verified

Every behavioural claim in this release was confirmed against a running cluster
rather than taken from documentation. Specifically:

- The complete file set boots to a three-node Raft cluster: leader elected, all
  three voters, autopilot healthy, `Failure Tolerance: 1`.
- `/openbao/file` and `/openbao/file/vault.db` are owned by `openbao:openbao`
  with modes 755 and 600 on a real boot.
- A named volume on `/openbao/data` is created root-owned and the node fails
  with `failed to open bolt file: ... permission denied`.
- The health endpoint answers 503 on a sealed node without the query
  parameters, and 200 with them.
- A follower cannot be unsealed before it has joined; the unseal must be
  repeated after the join completes.
- `retry_join` logs a 503 against a sealed peer on every correct first boot.
- Compose warns when both `docker-compose.yml` and `docker-compose.yaml` exist,
  and uses `.yml`.
- `docker compose config --images` returns exactly three lines when the
  `x-bao-common` anchor has merged correctly.

### Notes on the lab files

The Stage 2 file set is a **reconstruction of the Stage 2 baseline**, not a copy
of a later cluster. TLS, telemetry and audit are deliberately absent so that
every line in the files can be explained at this point in the series.
[07-what-changes-later.md](stage-02-compose-file/07-what-changes-later.md) lists
what gets added and when.

### Correction carried into this first release

The lab files ship with **neither** `cap_add: IPC_LOCK` nor `disable_mlock`,
which differs from almost every OpenBao and Vault example in circulation, and
from earlier drafts of this material.

Reason: **OpenBao removed mlock in 2.0.0** (16 July 2024). The upstream
changelog entry reads:

```
core: Remove mlock functionality from OpenBao and make the
"disable_mlock" config option obsolete. [GH-363]
```

Confirmed against `openbao/openbao:2.7.1`:

| In the node config | Result |
|---|---|
| `disable_mlock` absent | starts normally, no warning |
| `disable_mlock = true` | starts normally, accepted and ignored |
| `disable_mlock = false` | refuses to start, exit 1 |

`cap_add: IPC_LOCK` grants a capability nothing in OpenBao asks for; the server
locks no memory either way (`VmLck: 0 kB` measured with and without it).

The swap exposure mlock addressed is still real and is now handled outside the
process. See
[02-compose-line-by-line.md](stage-02-compose-file/02-compose-line-by-line.md#what-to-do-instead).

### A second correction: the usual Docker swap advice does not work

Tested while writing the above, and it changes the remedy these documents give.

The official hardening page recommends running the container with
`--memory-swappiness=0`. **On a cgroup v2 host it has no effect**, because
`memory.swappiness` is a cgroup v1 knob that cgroup v2 removed. Docker warns and
discards it:

```
WARNING: Your kernel does not support memory swappiness capabilities
         or the cgroup is not mounted. Memory swappiness discarded.
```

The Compose equivalent is worse. `mem_swappiness: 0` **passes schema
validation** - an invented key is rejected with `false schema` - and is then
silently omitted from `docker compose config` and never applied. No warning at
all.

What works on cgroup v2 is an equal memory and memory-plus-swap limit:

| Setting | `memory.swap.max` in the container |
|---|---|
| nothing | `max` |
| `--memory-swappiness=0` | `max` (discarded, with a warning) |
| `mem_swappiness: 0` in Compose | `max` (dropped, silently) |
| `mem_limit` = `memswap_limit` = 512m | **`0`** |

Verified by reading `/sys/fs/cgroup/memory.swap.max` inside the container in
each case.

These documents now recommend the last row and explicitly warn against the
first two. Note also that on Docker Desktop the WSL2 VM has its own swap (2 GB,
`vm.swappiness = 60`) regardless of per-container settings, and the Windows
paging file beneath it may be unencrypted - `fsutil behavior query
encryptpagingfile` reported `0` on the test host.

If you are following along with an older recording and see those two lines on
screen, this is why they are not in the files.

### Validator behaviour in this release

`validate.ps1` and `validate.sh` check the same things and report identically.
In this release they:

- reject `disable_mlock = false` as a failure, and flag `= true` as a warning
  rather than a failure, since it is harmless but obsolete;
- read the storage `path` value out of the comment-stripped config rather than
  searching the file for the string, so a stale comment mentioning
  `/openbao/file` cannot mask a changed setting;
- use `docker compose config --images` to confirm the anchor merged, because the
  full `docker compose config` output echoes the `x-bao-common` block and makes
  a naive count read four instead of three.

Exit code is the number of failures. Warnings do not affect it.

---

## Planned

Not yet written. Listed so you know what this repository will grow into.

| Stage | Subject |
|---|---|
| 1 | Why three nodes |
| 3 | First boot: init, unseal, and the keys |
| 4 | Storing secrets |
| 5 | Policies: who can read what |
| 6 | Failure drills |
| 7 | Auto-unseal, and what it costs |
| 8 | TLS on all three nodes, and config as code |
| 9 | Dynamic secrets |

Stage 2 is published first because it is the one people most often copy without
reading.
