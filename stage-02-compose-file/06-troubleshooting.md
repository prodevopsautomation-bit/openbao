# 06 - Troubleshooting

[Back to Stage 2](README.md) | Previous: [Lab steps](05-lab-steps.md) | Next: [What changes later](07-what-changes-later.md)

Every error this stage can produce, with the real message, the cause and the
fix. All messages below were captured from actual runs against
`openbao/openbao:2.7.1`, Docker Engine 29.9.2 and Compose v5.6.1 - they are not
paraphrased.

Find your message with your editor's search. The exact wording may differ
slightly between versions; the distinctive middle of each message is what to
search for.

---

## Docker is not running

```
error during connect: Get "http://%2F%2F.%2Fpipe%2FdockerDesktopLinuxEngine/v1.52/version":
open //./pipe/dockerDesktopLinuxEngine: The system cannot find the file specified.
```

**Cause.** The Docker CLI is installed and on your `PATH`, but the engine behind
it is not running. On Windows and macOS that means Docker Desktop has not
started, or is still starting.

**Fix.** Start Docker Desktop and wait until the dashboard says **Running** -
not just until the window appears. Then re-run the command.

```powershell
Start-Process "$env:ProgramFiles\Docker\Docker\Docker Desktop.exe"
```

On Linux:

```bash
sudo systemctl start docker
```

If `docker version` prints a Client block but no Server block, this is your
problem.

---

## `docker compose` is not a command

```
docker: 'compose' is not a docker command.
```

**Cause.** You have the old standalone `docker-compose` v1, not the Compose
plugin. This lab uses YAML anchors and `depends_on` with a `condition`, and v1
supports neither.

**Fix.** Install the Compose plugin. Check with:

```bash
docker compose version
```

It must report v2 or later. Do not work around this by rewriting the file for
v1 - you would lose the two features the stage is teaching.

---

## YAML indentation error

```
go-yaml load error in parser (while parsing a block mapping) at L72.C5-L89.C6:
did not find expected key
```

**Cause.** Indentation. YAML is whitespace-significant and this is the single
most common failure when editing a Compose file by hand.

**Fix.** Note the two line numbers. The error is reported at the point where
the parser gave up, which is **after** the mistake - often many lines after. The
real error is at or just before the **first** number.

Rules that prevent nearly all of these:

- Two spaces per level. Never tabs. A tab is not valid indentation in YAML.
- Every key at the same level in the same block must have identical indentation.
- A list item `- x` is indented relative to the key it belongs to.

Install the YAML extension for Visual Studio Code. It flags this as you type,
which is considerably cheaper than reading a parser error.

---

## The `version` key warning

```
warning msg="docker-compose.yml: the attribute `version` is obsolete,
it will be ignored, please remove it to avoid potential confusion"
```

**Cause.** A `version: '3.8'` line at the top of the file, copied from an older
example.

**Fix.** Delete the line. It is a warning, not an error - Compose carries on and
produces correct output - but the warning is right that it causes confusion.
There is no `version` key in the modern Compose specification.

---

## Two compose files in one directory

```
warning  Found multiple config files with supported names:
         /path/docker-compose.yml, /path/docker-compose.yaml
warning  Using /path/docker-compose.yml
```

**Cause.** Both `docker-compose.yml` and `docker-compose.yaml` exist. Compose
picks `.yml`.

**Fix.** Delete or rename one. This matters more than it looks: the two warning
lines scroll past in the noise of a `docker compose up`, and if you have been
editing the `.yaml` one you will spend a confusing half hour wondering why your
changes do nothing.

---

## Host port already allocated

```
docker: Error response from daemon: failed to set up container networking:
driver failed programming external connectivity on endpoint bao-1 (...):
Bind for 0.0.0.0:8200 failed: port is already allocated
```

**Cause.** Something else on your machine already holds the host port. Often
another OpenBao or Vault container from an earlier experiment.

**Fix.** Find it, or move out of its way.

```powershell
Get-NetTCPConnection -LocalPort 8200 -State Listen
docker ps --filter "publish=8200"
```

```bash
lsof -i :8200
docker ps --filter "publish=8200"
```

Then either stop the holder, or change the port in `.env` - which is what `.env`
is for:

```
BAO_1_PORT=9200
BAO_2_PORT=9210
BAO_3_PORT=9220
```

Only the **host** side changes. The container still listens on 8200, so nothing
inside the cluster is affected and `retry_join` is unchanged.

`validate.ps1` and `validate.sh` warn about this before you ever run
`docker compose up`.

---

## `illegal char` when loading the config

```
error loading configuration from /openbao/config:
error loading "/openbao/config/bao.hcl": At 1:1: illegal char
```

**Cause.** A byte-order mark at the start of the file. HCL does not accept one.
This is almost exclusively a Windows problem: in Windows PowerShell 5.1,
`Set-Content -Encoding utf8` and `Out-File -Encoding utf8` both write a BOM.

**Fix.** Rewrite the file without a BOM. In Visual Studio Code, the status bar
shows the encoding - click it and choose **UTF-8**, not *UTF-8 with BOM*, then
save.

From PowerShell:

```powershell
$c = [IO.File]::ReadAllText('config\bao-1.hcl')
[IO.File]::WriteAllText('config\bao-1.hcl', $c, (New-Object Text.UTF8Encoding $false))
```

Note that `At 1:1` points at the very first character, which is the BOM you
cannot see. If line 1 looks perfectly fine, this is why.

---

## OpenBao has dropped support for mlock

```
error loading configuration from /openbao/config:
error loading "/openbao/config/bao.hcl":
OpenBao has dropped support for mlock. Please remove
the line "disable_mlock" = false from your config and disable
or encrypt swap instead. For more information, see:
https://openbao.org/docs/install/#post-installation-hardening
```

**Cause.** `disable_mlock = false` in a node config. OpenBao removed mlock in
2.0.0 and the option is obsolete; the `false` value is rejected outright.

**Fix.** Delete the line. Do not change it to `true` - that is accepted but
meaningless.

Note the asymmetry, because it is what makes this confusing: `true` starts
silently, `false` kills the node. A config inherited from Vault usually says
`true`, which is why this normally goes unnoticed until someone "corrects" it.

Address the underlying swap concern at the operating system instead - see
[02-compose-line-by-line.md](02-compose-line-by-line.md#what-to-do-instead).

---

## Permission denied on the bolt file

```
error initializing storage of type raft: failed to create fsm:
failed to open bolt file: open /openbao/data/vault.db: permission denied
```

**Cause.** The storage `path` points at a directory the image does not create.
Docker then creates that directory itself, owned by `root`, and the server -
which runs as `uid=100(openbao) gid=1000(openbao)` - cannot write there.

Confirmed:

```
docker run --rm -v s2-badpath:/x busybox ls -ld /x
drwxr-xr-x    2 root     root          4096 /x
```

**Fix.** Use `/openbao/file`. That directory exists in the image and is owned by
the runtime user, and an empty named volume mounted over an existing directory
inherits that directory's ownership.

Change it in **both** places - the `path` in the HCL and the volume mount in the
Compose file - then remove the bad volume, because it keeps its root ownership:

```bash
docker compose down -v
```

A correct boot looks like this:

```
/openbao/file            owner=openbao:openbao  mode=755
/openbao/file/vault.db   owner=openbao:openbao  mode=600
```

---

## The healthcheck never passes

Symptom: `docker compose up -d` hangs on `Container bao-1 Waiting`, and
`docker ps` shows `health: starting` then `unhealthy`.

**Cause, most likely.** The query parameters are missing from the health URL, or
the `&` characters between them were lost. On a first boot every node is both
uninitialised and sealed, so `/v1/sys/health` answers 501 or 503 and Docker
calls the container unhealthy. `bao-2` and `bao-3` then wait forever, because
their `depends_on` requires `bao-1` to be healthy.

**Fix.** The URL must be exactly this, with all three parameters:

```
http://127.0.0.1:8200/v1/sys/health?standbyok=true&sealedcode=200&uninitcode=200
```

Check what the container actually received:

```powershell
docker inspect --format "{{json .Config.Healthcheck.Test}}" bao-1
```

Run the check by hand to see the code:

```powershell
docker exec bao-1 wget -S -q -O - "http://127.0.0.1:8200/v1/sys/health?standbyok=true&sealedcode=200&uninitcode=200"
```

**Quote the whole URL.** This is a real trap and it will make you believe the
parameters do not work:

- In `sh`, an unquoted `&` backgrounds the command at that point, so only
  `?standbyok=true` is sent.
- In PowerShell, `&` is a reserved statement separator.

Either way you get 503 from a sealed node and conclude the override is broken.
Verified: unquoted gives 503, quoted gives 200.

---

## `depends_on` waits forever

Symptom:

```
Container bao-1  Waiting
Container bao-1  Waiting
```

...and it never reaches `Healthy`.

**Cause.** This is the healthcheck problem above, seen from the other two
services. `condition: service_healthy` is doing exactly what it was told.

**Fix.** Fix the healthcheck. To confirm that is the cause, look at the node
directly:

```powershell
docker logs bao-1 --tail 20
docker inspect --format "{{.State.Health.Status}}" bao-1
```

If the node is running and only the healthcheck is wrong, the logs will look
completely normal, which is the confusing part.

---

## `retry_join` returns 503

In a follower's logs, during a first boot:

```
Error making API request.
URL: PUT http://bao-3:8200/v1/sys/storage/raft/bootstrap/challenge
Code: 503.
```

**This is normal.** It is not a fault, and you will see it on every correct
first boot.

**Cause.** The node is asking a peer for membership, and that peer is still
sealed. A sealed node answers 503 to everything. The joining node keeps retrying.

**Fix.** Nothing. Initialise and unseal one node; the others find it within a
few seconds. The log line that follows is:

```
successfully joined the raft cluster
```

What you must **not** do is conclude the configuration is broken and start
changing `retry_join` addresses.

---

## A node will not unseal, or unseal has no effect

Symptom: you unseal `bao-2`, it reports `Sealed true`, and `Unseal Progress`
resets to `0/3`.

**Cause.** The node has not joined the cluster yet. Until it has, there is no
cluster for the unseal to act on.

**Fix.** Order matters:

1. `bao operator init` on one node.
2. Unseal **that** node to the threshold.
3. Wait a few seconds for the other two to join through `retry_join`.
4. Then unseal the other two, with the **same** keys.

Observed on a real boot of these exact files: unsealing the followers
immediately after the leader left them at `Sealed true`, and repeating the same
unseal a few seconds later brought both to `Sealed false, HA Mode standby`.
Nothing was wrong; they were simply not members yet.

There is one unseal key set for the whole cluster, not one per node.

---

## `Vault is sealed` from the API

```
Code: 503. Errors:
* Vault is sealed
```

**Cause.** Exactly what it says. Most often: the containers were restarted.

**A restarted node comes back sealed.** `restart: unless-stopped` brings the
container back; it does not bring the cluster back. With Shamir seal - which is
what this lab uses - somebody has to supply the keys again, every time.

**Fix.** Unseal each node to the threshold. Stage 7 covers auto-unseal, which is
the real answer to this.

The message says "Vault" rather than "OpenBao" in places. OpenBao forked from
Vault and some strings are inherited; the data file is called `vault.db` for the
same reason. It is not a sign that you are running the wrong product.

---

## `permission denied` on a raft command

```
Code: 403. Errors:
* permission denied
```

**Cause.** No token, or a token without the necessary policy.
`bao operator raft list-peers` reads `sys/storage/raft/configuration`, which is
privileged.

**Fix.** Provide a token:

```powershell
docker exec -e BAO_TOKEN=$env:BAO_TOKEN bao-1 bao operator raft list-peers
```

Pass the token through the environment rather than as `-token=` on the command
line, which lands it in your shell history.

---

## `list-peers` shows all three as followers

```
Node     Address       State       Voter
bao-1    bao-1:8201    follower    true
bao-2    bao-2:8201    follower    true
bao-3    bao-3:8201    follower    true
```

**Cause.** Usually a transient view during a leader election - immediately after
an unseal, for instance. Observed and confirmed transient on a healthy cluster.

**Fix.** Wait a few seconds and ask again, ideally against the active node.
`bao status` on any node names the active one:

```
Active Node Address     http://bao-1:8200
```

If it persists for more than a minute, check that `cluster_addr` on each node
uses its own service name and not `localhost`.

---

## A node shows `Voter false`

```
bao-3    bao-3:8201    follower    false
```

**Cause.** Normal for a node that has just joined. Autopilot promotes a node to
voter once it has been stable and caught up.

**Fix.** Wait. With this lab's deliberately short autopilot intervals it takes
a few seconds. Confirm with:

```powershell
docker exec -e BAO_TOKEN=$env:BAO_TOKEN bao-1 bao operator raft autopilot state
```

A healthy three-node cluster reports:

```
Healthy:              true
Failure Tolerance:    1
```

`Failure Tolerance: 1` is the number that matters - it means one node can die
without losing quorum. If it reads `0` with three nodes up, one of them is not
a voter yet.

---

## The cluster never forms, and the logs look fine

Symptom: all three nodes run, none errors, but `list-peers` shows one node.

**Cause, nearly always.** `api_addr` or `cluster_addr` set to `127.0.0.1` or
`localhost`.

Those are **advertised** addresses: the node tells its peers "reach me here". Set
to loopback, every peer tries to reach the node on the peer's own loopback and
talks to itself. Nothing errors, because each node is successfully reaching
something.

**Fix.** Each node's advertised addresses must be its own service name:

```hcl
api_addr     = "http://bao-1:8200"
cluster_addr = "http://bao-1:8201"
```

Check all three at once:

```powershell
Select-String -Path config\*.hcl -Pattern "api_addr|cluster_addr"
```

Each file must name itself, and no file may name another.

---

## The anchor did not merge

Symptom: a service starts with no image, or Compose reports a missing `image`.

**Check.**

```powershell
docker compose config --images
```

Exactly three lines of `openbao/openbao:2.7.1`. Fewer means a service did not
inherit the anchor.

**Cause.** A misspelt or missing `<<: *bao-common`, or an anchor name that does
not match. `&bao-common` defines; `*bao-common` references. They must be
identical.

**Do not** count occurrences in the full `docker compose config` output. It
echoes the `x-bao-common` block too, so you will count four and think something
is wrong when nothing is. Use `--images`.

---

## Still stuck

Collect this before asking anyone:

```powershell
docker version
docker compose version
docker compose config
docker compose ps
docker logs bao-1 --tail 50
.\scripts\validate.ps1
```

The validator output alone identifies most problems in this stage, and it runs
without starting anything.
