# 02 - The Compose file, line by line

[Back to Stage 2](README.md) | Previous: [Folder layout](01-folder-layout.md) | Next: [The node config](03-node-config-line-by-line.md)

The full file is [files/docker-compose.yml](files/docker-compose.yml). This
page explains it in the order it is written.

## There is no `version:` key

Older Compose files start with `version: "3.8"`. This one does not, and should
not. The `version` key has been obsolete since Compose v2 and current versions
warn about it:

```
warning  docker-compose.yml: the attribute `version` is obsolete, it will be
         ignored, please remove it to avoid potential confusion
```

Compose now works out what it needs from the contents. Delete the line if you
inherit a file that has it.

## The shared block

```yaml
x-bao-common: &bao-common
  image: openbao/openbao:${BAO_VERSION:-2.7.1}
  command: server
  restart: unless-stopped
```

Two separate mechanisms are at work in the first line.

**`x-bao-common`** is a top-level key beginning with `x-`. Compose ignores any
such key by design - it is the documented place to put your own content in a
Compose file without Compose trying to interpret it.

**`&bao-common`** is a YAML anchor. It labels this block so other parts of the
file can refer to it. Anchors are a YAML feature, not a Compose feature, which
is why they work in any YAML file.

The two are used together: the `x-` prefix stops Compose complaining about a
block that is not a service, and the anchor makes the block reusable.

Each service then merges it:

```yaml
services:
  bao-1:
    <<: *bao-common
```

`<<:` is the YAML merge key. `*bao-common` dereferences the anchor. The result
is as if every key from the block were typed into the service, with anything
the service defines itself taking precedence.

**Why this matters more than it looks.** Three nodes must run the same image
and the same healthcheck. Written out three times, a change means three edits,
and the failure mode of getting one wrong is nasty: two nodes on one version
and one on another produces a cluster that forms, mostly works, and fails in a
way that does not point at the version. With an anchor the change is one line.

You can confirm the merge worked without starting anything:

```bash
docker compose config --images
```

Three lines, all the same image. If a `<<:` line were missing or misspelled,
that service would have no image and Compose would refuse the file.

### `command: server`

The image's entrypoint is the `bao` binary, so this is the subcommand:
`bao server`. The entrypoint supplies `-config=/openbao/config`, which is why
no config path appears here.

### `restart: unless-stopped`

Restart the container if it exits or if Docker restarts, but not if you stopped
it yourself. The distinction matters in a lab: `docker stop bao-2` is how you
simulate losing a node, and `always` would undo the experiment immediately.

Note what restart policies do **not** do: a restarted OpenBao node comes back
**sealed**. The container restarts; the cluster does not resume. Stage 4 covers
that properly.

## `cap_add: IPC_LOCK` and `disable_mlock` - the pair this file does not have

Almost every OpenBao and Vault Compose file you will find online contains these
two lines:

```yaml
  cap_add:
    - IPC_LOCK
```

```hcl
disable_mlock = true
```

They look like a contradiction - one grants the Linux capability that permits
`mlock(2)`, the other switches mlock off - and explaining that apparent
contradiction is a stock interview question.

**Neither line does anything in OpenBao, and this lab ships without them.**
That is worth understanding properly, because it is the clearest example in the
whole series of config copied from one product into another.

### What mlock was for

`mlock(2)` pins pages in memory so the kernel cannot write them to swap. For a
secrets manager the appeal is obvious: the encryption key sitting in RAM should
never land in a swap file, where it survives a reboot and outlives the process.
`IPC_LOCK` is the capability that permits the call; a container without it
cannot lock memory however much it wants to.

### What OpenBao did about it

OpenBao removed the feature outright in **2.0.0** (16 July 2024). The changelog
entry reads:

```
core: Remove mlock functionality from OpenBao and make the
"disable_mlock" config option obsolete. [GH-363]
```

So on any OpenBao from 2.0.0 onwards there is no mlock to enable, no mlock to
disable, and nothing for `IPC_LOCK` to permit.

### The three behaviours, tested

Verified directly against `openbao/openbao:2.7.1`:

| In the node config | Result |
|---|---|
| `disable_mlock` absent | Starts normally. No warning. |
| `disable_mlock = true` | Starts normally. Accepted and ignored. No warning. |
| `disable_mlock = false` | **Refuses to start.** Exit code 1. |

The failure case is worth seeing, because it is the one that will bite someone
porting a Vault config across:

```
error loading configuration from /openbao/config:
error loading "/openbao/config/bao.hcl":
OpenBao has dropped support for mlock. Please remove
the line "disable_mlock" = false from your config and disable
or encrypt swap instead. For more information, see:
https://openbao.org/docs/install/#post-installation-hardening
```

Note the asymmetry. The value that *sounds* safer - `false`, meaning "do not
disable memory locking" - is the one that stops the node dead. `true` is
tolerated silently. A config inherited from Vault will usually say `true` and
so will appear to work, which is exactly why this folklore spreads.

And `IPC_LOCK` grants a capability nothing asks for. You can confirm the server
locks no memory either way:

```
# with cap_add: IPC_LOCK      VmLck:  0 kB
# without cap_add: IPC_LOCK   VmLck:  0 kB
```

### What to do instead

The protection mlock offered was against secrets reaching swap. That concern is
real and did not go away with the feature; OpenBao now expects you to handle it
at the operating system rather than in the process. From the official
post-installation hardening guidance:

| Platform | What to do |
|---|---|
| Linux, systemd | `MemorySwapMax=0` on the unit |
| Linux, no systemd | cgroup v2 `memory.swap.max` set to `0` |
| Windows | `fsutil behavior query encryptpagingfile`; set to `1` and reboot if it reports `0` |
| macOS | Nothing - swap is always encrypted |
| BSD | Confirm the swap device is encrypted |

Turning swap off for the whole machine is explicitly **not** recommended;
constrain the process, or encrypt the swap device.

### Docker is a special case, and the usual advice is wrong

The official hardening page tells you to run the container with
`--memory-swappiness=0`. **On a cgroup v2 host that flag does nothing.**
`memory.swappiness` is a cgroup v1 knob; cgroup v2 removed it. Docker says so,
if you are watching:

```
$ docker run --rm --memory-swappiness=0 busybox sh -c '...'
WARNING: Your kernel does not support memory swappiness capabilities
         or the cgroup is not mounted. Memory swappiness discarded.
memory.max      = max
memory.swap.max = max
```

Discarded. And the Compose key for it is worse than the flag, because it does
not even warn:

```yaml
    mem_swappiness: 0        # accepted by the schema, silently dropped
```

Compose validates that key as legitimate - an invented key is rejected
outright with `false schema` - then omits it from `docker compose config` and
never applies it. `MemorySwappiness` on the container comes back empty.

**What actually works on cgroup v2** is to give the container a memory limit and
an identical memory-plus-swap limit, which leaves it zero swap:

```yaml
    mem_limit: 512m
    memswap_limit: 512m       # equal to mem_limit, so: no swap
```

Verified inside the resulting container:

```
memory.max      = 536870912
memory.swap.max = 0
```

Both keys survive into `docker compose config`, unlike `mem_swappiness`.

The equivalent on the command line:

```bash
docker run --memory=512m --memory-swap=512m ...
```

Check which cgroup version you are on before trusting any of this:

```bash
docker run --rm busybox cat /sys/fs/cgroup/cgroup.controllers
```

A list of controller names means cgroup v2. An error means v1, where
`--memory-swappiness=0` does work.

This lab sets neither, because it holds nothing worth protecting and a memory
limit on a learning cluster causes more confusion than it prevents. On a host
with real secrets, set `mem_limit` and `memswap_limit` together - and confirm
`memory.swap.max` is `0` afterwards rather than assuming it.

One more thing worth knowing if you run Docker Desktop on Windows: the Linux VM
behind it has its own swap, independent of anything you set per container.

```
Swap:       2097152    (2 GB, in the WSL2 VM)
vm.swappiness = 60     (the default - swapping is active)
```

And the Windows paging file underneath it may well be unencrypted:

```
> fsutil behavior query encryptpagingfile
EncryptPagingFile = 0  (PageFile encryption is DISABLED)
```

So on a Docker Desktop host there are three layers to think about, not one, and
the container-level control is only the innermost. That is a reason to keep
development clusters free of real secrets, not a reason to tinker.

### The lesson to carry forward

OpenBao forked from Vault, and the two have diverged. Configuration that is
correct for one is not automatically correct for the other, and a setting that
is merely *ignored* rather than rejected will sit in your file for years looking
load-bearing. When you inherit a config, check each setting against the docs for
the product you are actually running.

Three places in this series where the two products differ in a way that matters:

| | Vault | OpenBao |
|---|---|---|
| mlock / `disable_mlock` | in use | removed in 2.0.0 |
| Namespaces | Enterprise only | free, in the open-source build |
| Binary and CLI name | `vault` | `bao` |

## The healthcheck

```yaml
  healthcheck:
    test:
      - CMD
      - wget
      - -q
      - -O
      - "-"
      - "http://127.0.0.1:8200/v1/sys/health?standbyok=true&sealedcode=200&uninitcode=200"
    interval: 10s
    timeout: 3s
    retries: 12
    start_period: 10s
```

### Why `wget` and not `curl`

The image is Alpine-based and ships BusyBox `wget`. It does not ship `curl`.
A healthcheck calling `curl` fails with `curl: not found`, and because that is
a non-zero exit the node is marked unhealthy - which looks like OpenBao is
broken when the problem is the test.

`-q` is quiet, `-O -` writes the body to stdout. The healthcheck only cares
about the exit code.

### Why the URL has three query parameters

This is the part worth understanding. By default `/v1/sys/health` answers with
a status code that encodes the node's state:

| State | Default status |
|---|---|
| Initialised, unsealed, active | 200 |
| Unsealed, standby | 429 |
| Sealed | 503 |
| Not yet initialised | 501 |

A freshly started cluster is **sealed and uninitialised**, so every node would
answer 503 or 501, `wget` would exit non-zero, and all three would be marked
unhealthy. They are not unhealthy. They are doing exactly what a new cluster
does, and they will stay that way until you initialise them in Stage 3.

The three parameters reshape that:

| Parameter | Effect |
|---|---|
| `standbyok=true` | a standby node answers 200 instead of 429 |
| `sealedcode=200` | a sealed node answers 200 instead of 503 |
| `uninitcode=200` | an uninitialised node answers 200 instead of 501 |

So "healthy" here means **the process is up and the API is listening**, not
"the cluster is ready to serve secrets". That is the right definition for this
file, because of what depends on it.

You can see both answers for yourself on a sealed node:

```
GET /v1/sys/health                                          -> 503
GET /v1/sys/health?standbyok=true&sealedcode=200&uninitcode=200  -> 200
```

The body is unchanged either way and still reports the truth:

```json
{"initialized":true,"sealed":true,"standby":true,...,"version":"2.7.1"}
```

The status code is what the healthcheck reads; the body is what you read. Do
not mistake a 200 here for an unsealed cluster - ask `bao status` for that.

### One quoting trap

If you run that URL by hand, quote it. The `&` characters separate query
parameters, but an unquoted `&` in most shells means "run in the background",
and you will get a 503 from a truncated URL and conclude the parameters do not
work. In the Compose file the quotes around the string handle this.

### The four timings

| Key | Value | Meaning |
|---|---|---|
| `interval` | 10s | how often to run the test |
| `timeout` | 3s | how long one test may take before it counts as a failure |
| `retries` | 12 | consecutive failures before the container is marked unhealthy |
| `start_period` | 10s | a grace window at startup during which failures do not count towards `retries` |

`start_period` is the one people leave out. Without it, a node that takes eight
seconds to open its listener accumulates failures from the first second, and on
a slow machine can be declared unhealthy before it has finished starting.

## `depends_on` with a condition

```yaml
    depends_on:
      bao-1:
        condition: service_healthy
```

On bao-2 and bao-3 only. It means: start bao-1 first, and do not start this
node until bao-1's healthcheck passes.

This is where the healthcheck definition pays off. Because the check accepts a
sealed node, bao-1 reports healthy within a few seconds of starting, and the
other two follow. Had the check used the default 503-when-sealed behaviour,
`service_healthy` would never be satisfied on a first boot, and bao-2 and bao-3
would never start at all. The cluster would deadlock waiting for a condition
that only initialising the cluster could satisfy - and you cannot initialise a
cluster whose nodes have not started.

What the real startup looks like:

```
Container bao-1   Starting
Container bao-1   Started
Container bao-1   Waiting
Container bao-1   Healthy
Container bao-2   Starting
Container bao-3   Starting
Container bao-2   Started
Container bao-3   Started
```

Note that this is **ordering, not dependency**. Raft does not need bao-1 up
first; `retry_join` would sort it out whatever order they came up in. The
ordering exists to make the logs legible and the behaviour repeatable. See
[diagrams/04-bootstrap-order.md](diagrams/04-bootstrap-order.md).

## Identity and environment

```yaml
    container_name: bao-1
    hostname: bao-1
    environment:
      BAO_ADDR: http://127.0.0.1:8200
      BAO_API_ADDR: http://bao-1:8200
      BAO_CLUSTER_ADDR: http://bao-1:8201
      BAO_RAFT_NODE_ID: bao-1
```

`container_name` fixes the name so `docker exec bao-1 ...` works. Without it
Compose generates `project-service-1`, which changes with the directory name.

`hostname` sets the hostname inside the container, so log lines identify
themselves.

The environment variables split into two groups, and confusing them is a common
error:

- **`BAO_ADDR`** is read by the `bao` **CLI**, not the server. When you run
  `docker exec bao-1 bao status`, the CLI needs to know which server to talk
  to, and the answer is "the one in this container" - hence loopback.

  It is not optional. The CLI defaults to **`https://`**, and this listener
  speaks plain HTTP until Stage 8, so without `BAO_ADDR` every CLI command in
  the container fails like this:

  ```
  Error checking seal status: Get "https://127.0.0.1:8200/v1/sys/seal-status":
  http: server gave HTTP response to HTTPS client
  ```

  That message is confusing because it looks like a TLS problem with the
  server. It is not: the server is fine, the client guessed the wrong scheme.
- **`BAO_API_ADDR`, `BAO_CLUSTER_ADDR`, `BAO_RAFT_NODE_ID`** are read by the
  **server** and must agree with what `config/bao-1.hcl` declares. They are set
  in both places so that neither file is misleading on its own.

If you only ever change one of the pair, change the config file - it is the
authority, and the environment variable is the convenience.

## Ports

```yaml
    ports:
      - "${BAO_1_PORT:-8200}:8200"
```

Read as `host:container`. `${BAO_1_PORT:-8200}` means "the value of
`BAO_1_PORT`, or 8200 if it is unset", so the file works with no `.env` at all
but lets you move the port without editing it.

Inside the container every node listens on 8200. On the host they must differ,
hence 8200, 8210 and 8220.

**8201 is not published, and should not be.** It carries cluster traffic: Raft
replication, and request forwarding from a standby to the active node. Nodes
reach each other inside the Compose network, where all ports are open between
containers. Publishing 8201 to the host exposes inter-node traffic for no
benefit. See [diagrams/03-ports-and-addresses.md](diagrams/03-ports-and-addresses.md).

## Volumes

```yaml
    volumes:
      - ./config/bao-1.hcl:/openbao/config/bao.hcl:ro
      - bao-1-raft:/openbao/file
```

Two different kinds of mount on adjacent lines.

The first is a **bind mount**: a path on your machine appears inside the
container. It is `:ro` because the server never needs to write its own config.

The second is a **named volume**: Docker manages the storage and you refer to
it by name. Raft data belongs here rather than in a bind mount, because the
database is written by a non-root user inside the container and bind-mount
ownership on Windows and macOS does not behave the way you want.

### Why the mount path is `/openbao/file`

```yaml
volumes:
  bao-1-raft:
  bao-2-raft:
  bao-3-raft:
```

The declarations at the bottom are empty, which means default driver and
default options. The interesting part is the path they are mounted at.

The server runs as a non-root user. You can see it:

```
uid=100(openbao) gid=1000(openbao) groups=1000(openbao)
```

`/openbao/file` already exists in the image and is owned by that user. **An
empty named volume mounted over an existing directory inherits that
directory's ownership**, so the server can write there. After a boot:

```
/openbao/file            owner=openbao:openbao  mode=755
/openbao/file/vault.db   owner=openbao:openbao  mode=600
```

Mount the volume somewhere the image does not create - `/openbao/data` is the
natural guess, and wrong - and Docker creates that directory owned by `root`.
The server cannot open its database and the node dies at startup with a
permission error that does not mention ownership. See
[06-troubleshooting.md](06-troubleshooting.md#permission-denied-on-the-bolt-file).

## The network

```yaml
networks:
  bao:
    name: bao
```

The service is attached to a network called `bao`. The nested `name: bao`
overrides Compose's default of prefixing the project name, which would give
`openbao-lab_bao` and change if you renamed the directory.

Pinning it matters because the node configs hardcode service names -
`http://bao-2:8200` in `retry_join`. Those names resolve through Docker's
embedded DNS on this network. A predictable network name keeps
`docker network inspect bao` useful and keeps the configs portable between
stages.

Within this network, containers reach each other by service name on any port.
That is why only 8200 needs publishing, and why `cluster_addr` can be a service
name rather than an IP address.
