# File manifest

Every file in this repository, what it is for, and whether it is something a
viewer reads or something they run.

Use this to verify the set before uploading, and to check nothing is missing
after a clone.

- **27 files, 166 KB total.** No binaries, no images, no generated output.
- Every file is plain ASCII: no emoji, no smart quotes, no em dashes, no
  byte-order marks. Verified by scan.
- Every relative link and heading anchor resolves. Verified by scan.

## Repository root

| # | File | Lines | KB | Kind | Purpose |
|---|---|---|---|---|---|
| 1 | `README.md` | 62 | 3.4 | read | Entry point. How to use the repository, the stage index, scope and warnings |
| 2 | `MANIFEST.md` | 123 | 8.5 | read | This file |
| 3 | `CHANGELOG.md` | 134 | 6.8 | read | What changed and why. Versioning scheme. The mlock correction is recorded here |
| 4 | `.gitignore` | 64 | 1.7 | config | Keeps unseal keys, tokens, certificates and `.env` out of version control |
| 5 | `.vscode/extensions.json` | 9 | 0.4 | config | Extension recommendations VS Code offers when the folder is opened |

## Prerequisites, shared by every stage

| # | File | Lines | KB | Kind | Purpose |
|---|---|---|---|---|---|
| 6 | `prerequisites/README.md` | 99 | 4.6 | read | Docker install per OS, four verification commands, VS Code extensions, what the labs do to your machine, knowledge assumed |

## Stage 2 - documents

| # | File | Lines | KB | Kind | Purpose |
|---|---|---|---|---|---|
| 7 | `stage-02-compose-file/README.md` | 79 | 4.0 | read | What the stage builds, tested-against versions, reading order, the four questions it answers |
| 8 | `stage-02-compose-file/01-folder-layout.md` | 71 | 3.5 | read | Where the files go, why the configs are separate and read-only, where to work, `.yml` versus `.yaml` |
| 9 | `stage-02-compose-file/02-compose-line-by-line.md` | 408 | 18.8 | read | Every line of the Compose file: the anchor, the healthcheck and its status codes, `depends_on`, ports, volumes, network, and the `IPC_LOCK` / `disable_mlock` question |
| 10 | `stage-02-compose-file/03-node-config-line-by-line.md` | 215 | 10.7 | read | Every line of a node config: storage, `node_id`, `retry_join`, autopilot, listener, advertised addresses |
| 11 | `stage-02-compose-file/04-settings-reference.md` | 136 | 9.7 | read | Every setting in one set of tables, for looking things up later. Includes the health endpoint status-code table |
| 12 | `stage-02-compose-file/05-lab-steps.md` | 250 | 9.2 | **do** | Eleven numbered steps, start to finish, plus a "break it deliberately" exercise |
| 13 | `stage-02-compose-file/06-troubleshooting.md` | 373 | 15.2 | read | Nineteen real error messages with cause and fix. All captured from actual runs, not paraphrased |
| 14 | `stage-02-compose-file/07-what-changes-later.md` | 194 | 9.8 | read | The debt this stage carries, which stage pays it, and a pre-production checklist |

## Stage 2 - diagrams

Each is drawn twice: plain ASCII, and Mermaid for GitHub and VS Code.

| # | File | Lines | KB | Kind | Purpose |
|---|---|---|---|---|---|
| 15 | `stage-02-compose-file/diagrams/README.md` | 27 | 1.6 | read | Diagram index and which one answers which question |
| 16 | `stage-02-compose-file/diagrams/01-cluster-topology.md` | 107 | 4.7 | read | Three nodes, one network, three volumes, three ports. Why three and not two |
| 17 | `stage-02-compose-file/diagrams/02-file-layout.md` | 134 | 5.8 | read | Host path to container path for every file. Bind mount versus named volume, and the ownership trap |
| 18 | `stage-02-compose-file/diagrams/03-ports-and-addresses.md` | 156 | 7.4 | read | All six address settings, bind versus advertise, who reads each one |
| 19 | `stage-02-compose-file/diagrams/04-bootstrap-order.md` | 186 | 7.6 | read | The seven-step boot sequence, and the three things people get wrong |

## Stage 2 - the lab files

This is the set a viewer copies into their own directory. Everything above
explains these.

| # | File | Lines | KB | Kind | Purpose |
|---|---|---|---|---|---|
| 20 | `stage-02-compose-file/files/docker-compose.yml` | 152 | 6.4 | **run** | The cluster: three services, one network, three volumes. Fully commented |
| 21 | `stage-02-compose-file/files/config/bao-1.hcl` | 100 | 4.9 | **run** | Node 1 config. The commented one - read this to understand all three |
| 22 | `stage-02-compose-file/files/config/bao-2.hcl` | 32 | 1.0 | **run** | Node 2 config. Differs from node 1 in three places only |
| 23 | `stage-02-compose-file/files/config/bao-3.hcl` | 32 | 1.0 | **run** | Node 3 config. Same |
| 24 | `stage-02-compose-file/files/.env.example` | 36 | 1.7 | template | Image tag and host ports. Copy to `.env` |
| 25 | `stage-02-compose-file/files/gitignore.example` | 25 | 0.9 | template | Copy to `.gitignore` in your working directory, before Stage 3 |
| 26 | `stage-02-compose-file/files/scripts/validate.ps1` | 193 | 8.7 | **run** | Validates the whole set without starting anything. Windows |
| 27 | `stage-02-compose-file/files/scripts/validate.sh` | 170 | 7.8 | **run** | The same checks. macOS, Linux, WSL |

## Dependencies

Nothing in this repository depends on anything outside it except the tools below.
There is no build step, no package manifest and nothing to install from this
repository itself.

| Dependency | Minimum | Used by | Notes |
|---|---|---|---|
| Docker Engine | 20.10 | the lab | Tested on 29.9.2 |
| Docker Compose | v2 | `docker-compose.yml`, both validators | Tested on v5.6.1. The old standalone `docker-compose` v1 will not work: it supports neither YAML anchors nor `depends_on` conditions |
| `openbao/openbao` image | 2.0.0 | the lab | Tested on 2.7.1. Pinned in `.env.example`. Below 2.0.0 the `disable_mlock` guidance in these documents does not apply |
| PowerShell | 5.1 | `validate.ps1` | Ships with Windows. PowerShell 7 also works |
| Bash | 4.0 | `validate.sh` | macOS, Linux, WSL. Syntax-checked with `bash -n` |
| Git | any | cloning | Optional; the files can be downloaded as a zip instead |

Nothing requires a cloud account, a licence key, a VM or a Linux server.

### Order of dependency between documents

```
prerequisites/README.md
        |
        v
stage-02-compose-file/README.md
        |
        +--> 01-folder-layout.md
        +--> 02-compose-line-by-line.md ---+
        +--> 03-node-config-line-by-line.md|
        +--> 04-settings-reference.md      | all four reference diagrams/
        |                                  |
        v                                  v
   05-lab-steps.md  <--- needs files/ copied into a working directory
        |
        +--> 06-troubleshooting.md   (when something fails)
        +--> 07-what-changes-later.md (after it works)
```

`05-lab-steps.md` is the only document that requires anything to have been done
first. The rest can be read in any order.

## Verification before upload

Run these from the repository root. All three should report nothing.

**No non-ASCII characters anywhere:**

```powershell
Get-ChildItem -Recurse -File -Force | ForEach-Object { if ((Get-Content $_.FullName -Raw) -match '[^\x00-\x7F]') { $_.FullName } }
```

**No byte-order marks** (a BOM in an `.hcl` file makes OpenBao fail with
`At 1:1: illegal char`):

```powershell
Get-ChildItem -Recurse -File -Force | ForEach-Object { $b=[IO.File]::ReadAllBytes($_.FullName); if ($b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF) { $_.FullName } }
```

**No secrets:**

```powershell
Get-ChildItem -Recurse -File -Force | Select-String -Pattern 'hvs\.|unseal_key|root_token|BEGIN .*PRIVATE KEY' | Select-Object Path, Line
```

That last one matches one line in this file - the command itself, printed above.
That single hit is expected. Any other hit is not, and must be removed before
the repository goes anywhere public.

Then confirm the lab files themselves are sound:

```powershell
cd stage-02-compose-file\files; Copy-Item .env.example .env; .\scripts\validate.ps1
```

Expected: `Stage 2 complete`, exit code 0. Port warnings are expected if you
already have something listening on 8200, 8210 or 8220.

## Files a viewer creates, which are not in this repository

So the absence is not mistaken for something missing:

| They create | From | When |
|---|---|---|
| `.env` | `.env.example` | Stage 2, step 4 |
| `.gitignore` | `gitignore.example` | Stage 2, step 4 |
| `.secrets/init.json` | `bao operator init` | Stage 3 |
| `tls/` | a CA script | Stage 8 |

The two `.example` files are named that way so copying the directory can never
overwrite an `.env` or `.gitignore` the viewer already has.

Nothing in the right-hand column should ever be committed. The root
`.gitignore` covers all of it.
