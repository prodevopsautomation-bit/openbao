# 05 - Lab steps

[Back to Stage 2](README.md) | Previous: [Settings reference](04-settings-reference.md) | Next: [Troubleshooting](06-troubleshooting.md)

Follow these in order. Nothing here starts a container; by the end you have four
files you can explain and a script that proves they are correct.

Allow about twenty minutes.

**Before you start:** work through [Prerequisites](../prerequisites/README.md).
All four of its checks must pass.

---

## Step 1 - Make a working directory outside any repository

```powershell
New-Item -ItemType Directory -Force C:\openbao-lab
```

```bash
mkdir -p ~/openbao-lab
```

Do not work inside a clone of this repository. Stage 3 writes a file containing
five unseal keys and a root token, and you do not want it anywhere a `git add -A`
could reach.

Avoid paths with spaces.

---

## Step 2 - Copy the file set in

Copy the **contents** of `stage-02-compose-file/files/` into your new directory.

```powershell
Copy-Item -Recurse .\stage-02-compose-file\files\* C:\openbao-lab\
```

```bash
cp -r ./stage-02-compose-file/files/. ~/openbao-lab/
```

Then change into it. Every command after this runs from there.

```powershell
Set-Location C:\openbao-lab
```

```bash
cd ~/openbao-lab
```

---

## Step 3 - Check what you have

```powershell
Get-ChildItem -Recurse -Name
```

```bash
find . -type f | sort
```

You should see exactly this:

```
.env.example
docker-compose.yml
gitignore.example
config/bao-1.hcl
config/bao-2.hcl
config/bao-3.hcl
scripts/validate.ps1
scripts/validate.sh
```

Eight files. Four of them define the cluster, two are templates you are about to
activate, two are the validator.

---

## Step 4 - Activate the two templates

They ship with `.example` names so that copying the directory never overwrites
an `.env` or `.gitignore` you already have.

```powershell
Copy-Item .env.example .env
Copy-Item gitignore.example .gitignore
```

```bash
cp .env.example .env
cp gitignore.example .gitignore
```

**Do the `.gitignore` one now, not later.** It is what stops Stage 3's unseal
keys from being committed. It costs nothing to do early and is easy to forget
until after the damage.

---

## Step 5 - Read the compose file

```powershell
code docker-compose.yml
```

Do not skim it. The point of this stage is that you can explain every line, and
the file is commented so that reading it is the lesson.

Four things to find and understand before you move on:

1. **`x-bao-common: &bao-common`** near the top, and the three `<<: *bao-common`
   lines in the services. One definition, three users.
2. **The healthcheck URL**, and the three query parameters on it. Ask yourself
   what would happen on a first boot without them.
3. **`depends_on` with `condition: service_healthy`** on `bao-2` and `bao-3`,
   and not on `bao-1`.
4. **The comment block where `cap_add: IPC_LOCK` would be**, explaining why this
   file does not have it.

The full explanation is in
[02-compose-line-by-line.md](02-compose-line-by-line.md).

---

## Step 6 - Read one node config, then diff the other two

```powershell
code config\bao-1.hcl
```

`bao-1.hcl` is the commented one. Read it, then confirm for yourself that the
other two differ in only three ways:

```powershell
Compare-Object (Get-Content config\bao-2.hcl) (Get-Content config\bao-3.hcl)
```

```bash
diff config/bao-2.hcl config/bao-3.hcl
```

You should see differences in `node_id`, the two `retry_join` targets, and the
`api_addr` / `cluster_addr` pair. Nothing else.

If you see a difference anywhere else, you have a typo. Fix it now - a mismatch
here produces a cluster that forms wrongly rather than one that fails loudly.

---

## Step 7 - Have Compose parse the file

This is the first command that involves Docker, and it still starts nothing.

```powershell
docker compose config
```

Compose reads the file, resolves `.env`, merges the anchor into all three
services and prints the result. What it prints is what would actually run.

Two things to notice in the output:

- The `image`, `healthcheck` and `networks` keys now appear **inside each of the
  three services**. That is the anchor having been merged.
- The `${BAO_1_PORT:-8200}` placeholders are gone, replaced by real numbers.

If it prints an error instead, go to
[06-troubleshooting.md](06-troubleshooting.md). A YAML error here is almost
always indentation.

---

## Step 8 - Confirm the anchor merged into all three

```powershell
docker compose config --images
```

```bash
docker compose config --images
```

Exactly three lines, all the same image:

```
openbao/openbao:2.7.1
openbao/openbao:2.7.1
openbao/openbao:2.7.1
```

Three lines means all three services resolved an image, which they can only have
done through the anchor. Fewer than three means a `<<: *bao-common` line is
missing or misspelt.

Use `--images` rather than grepping the full `docker compose config` output.
The full output echoes the `x-bao-common` block as well, so counting
occurrences there gives four and looks like a bug when it is not.

---

## Step 9 - Run the validator

```powershell
.\scripts\validate.ps1
```

```bash
bash scripts/validate.sh
```

It checks, in order: your tooling versions, that all four files exist, that
Compose can parse the file, that the anchor merged, that each node config is
internally consistent with its own name, and whether your host ports are free.

What a pass looks like:

```
== Node configuration consistency ==
[ OK ] bao-1 : node_id is bao-1
[ OK ] bao-1 : retry_join points at bao-2 and bao-3
[ OK ] bao-1 : no disable_mlock line (correct for OpenBao 2.0.0+)
[ OK ] bao-1 : storage path is /openbao/file
...

-----------------------------------------------------------
Stage 2 complete. All checks passed.
Nothing has been started. Stage 3 runs 'docker compose up -d'.
-----------------------------------------------------------
```

The script's exit code is the number of failures, so you can use it in a
pipeline:

```powershell
.\scripts\validate.ps1; if ($LASTEXITCODE -eq 0) { "ready" }
```

```bash
bash scripts/validate.sh && echo ready
```

**`[WARN]` lines are not failures.** A warning about a port already in use means
something on your machine holds 8200, 8210 or 8220. Change the numbers in `.env`
before Stage 3 rather than stopping whatever owns them.

---

## Step 10 - Deliberately break it, then fix it

Optional, and the most useful twenty minutes in this stage. You will recognise
these failures instantly when they happen for real.

Make one change at a time, run the validator, then undo it.

| Break this | In | What the validator should say |
|---|---|---|
| Change `node_id = "bao-2"` to `"bao-two"` | `config/bao-2.hcl` | `node_id is bao-two, expected bao-2` |
| Add `leader_api_addr = "http://bao-1:8200"` to `bao-1.hcl`'s retry_join | `config/bao-1.hcl` | `retry_join lists itself` |
| Change `path` to `"/openbao/data"` | any config | `storage path is not /openbao/file` |
| Add `disable_mlock = false` | any config | `OpenBao 2.0.0+ refuses to start with this` |
| Delete a `<<: *bao-common` line | `docker-compose.yml` | fewer than 3 services resolved an image |
| Remove two spaces of indentation from a `ports:` key | `docker-compose.yml` | a YAML parse error from Compose |

Undo each one before trying the next, and finish with a clean run.

The `disable_mlock = false` case is worth doing properly, because it is the one
that costs a real cluster its startup. The validator catches it before Docker
ever sees it.

---

## Step 11 - Confirm nothing is running

```powershell
docker ps
```

Your cluster should not appear. This stage writes files; it does not start them.

```powershell
docker compose ps
```

Should list the three services with no state, or print nothing.

---

## What you have now

```
C:\openbao-lab\
  docker-compose.yml      the cluster
  .env                    your ports and image tag
  .gitignore              protects Stage 3's keys
  config\
    bao-1.hcl
    bao-2.hcl
    bao-3.hcl
  scripts\
    validate.ps1
    validate.sh
  .env.example            templates, keep them
  gitignore.example
```

Four files that define a three-node cluster, every line of which you can
explain, validated without starting anything.

## What Stage 3 does with it

So you know what you are walking into:

1. `docker compose up -d` - three containers start, all three sealed.
2. `bao operator init` on one node - this generates **five unseal keys and a
   root token, shown once and never again**. Have somewhere to put them before
   you run it.
3. Unseal that node with three of the five keys.
4. The other two nodes join it through `retry_join`, then get unsealed too.

The ordering in 3 and 4 matters and is not obvious: **a node cannot join a
sealed cluster.** Unseal the first node before expecting the other two to
appear in `raft list-peers`, and expect to re-run the unseal on the followers
after they have joined.

Confirmed on a real boot of exactly these files:

```
Node     Address       State       Voter
----     -------       -----       -----
bao-1    bao-1:8201    leader      true
bao-2    bao-2:8201    follower    true
bao-3    bao-3:8201    follower    true
```

```
Healthy:              true
Failure Tolerance:    1
Leader:               bao-1
```

## If something went wrong

[06-troubleshooting.md](06-troubleshooting.md) lists every error message this
stage can produce, with the cause and the fix.
