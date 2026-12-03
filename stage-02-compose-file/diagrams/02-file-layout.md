# Diagram 02 - File layout and what it maps to

[Back to Stage 2](../README.md) | [All diagrams](README.md)

Where the files sit on your machine, and what each one becomes inside a
container.

## On your machine

```
C:\openbao-lab\                 (or ~/openbao-lab)
|
+-- docker-compose.yml          the cluster: 3 services, 1 network, 3 volumes
+-- .env                        your values: image tag, host ports
+-- .gitignore                  keeps Stage 3's keys out of version control
|
+-- config\
|   +-- bao-1.hcl               node 1: storage, listener, advertised addresses
|   +-- bao-2.hcl               node 2: same, with its own identity
|   +-- bao-3.hcl               node 3: same, with its own identity
|
+-- scripts\
    +-- validate.ps1            checks everything above, starts nothing
    +-- validate.sh             the same, for macOS and Linux
```

Four files define the cluster. Two configure your copy of it. Two check it.

## What the host sees versus what the container sees

```
   YOUR MACHINE                                CONTAINER bao-1
   ------------                                ---------------

   config\bao-1.hcl  ------- bind mount,  ---> /openbao/config/bao.hcl
                             read-only          (renamed)

   volume bao-1-raft ------- named volume ---> /openbao/file
                                                 +-- vault.db

   docker-compose.yml ------ read by  --------> (nothing; the container
                             Docker, not        never sees this file)
                             the server
```

```mermaid
graph LR
    subgraph hostfs["Your machine"]
        A["config/bao-1.hcl"]
        B["config/bao-2.hcl"]
        C["config/bao-3.hcl"]
        V1[("volume<br/>bao-1-raft")]
    end

    subgraph c1["Container bao-1"]
        P1["/openbao/config/bao.hcl"]
        D1["/openbao/file/vault.db"]
    end

    subgraph c2["Container bao-2"]
        P2["/openbao/config/bao.hcl"]
    end

    subgraph c3["Container bao-3"]
        P3["/openbao/config/bao.hcl"]
    end

    A -->|bind mount, ro| P1
    B -->|bind mount, ro| P2
    C -->|bind mount, ro| P3
    V1 -->|named volume| D1
```

## The rename is the point

```yaml
- ./config/bao-1.hcl:/openbao/config/bao.hcl:ro
```

Three different files on your machine arrive at the **same path** inside their
respective containers. That is what lets one image with one entrypoint serve all
three nodes - the entrypoint runs:

```
bao server -config=/openbao/config
```

and does not need to know which node it is on.

**`-config` naming a directory** means every `.hcl` file in it is read and the
results merged. We mount exactly one file, so there is no merge order to reason
about. Mount a second file there and both load - useful for adding a block later
without touching the original, and a good way to confuse yourself if you forget
it is there.

**`:ro` is deliberate.** The server reads its config at startup and on SIGHUP;
it never needs to write it. Read-only means a compromised server process cannot
rewrite its own configuration - it cannot switch the audit device off or point
storage somewhere else.

## Two mount types, and why each is which

| | Type | Why |
|---|---|---|
| `./config/bao-1.hcl` | bind mount | You edit it. A bind mount is a window onto a real file on your disk |
| `bao-1-raft` | named volume | The container writes it. Docker manages location, lifetime and - crucially - ownership |

The ownership point is the one that bites people:

```
/openbao/file            owner=openbao:openbao  mode=755
/openbao/file/vault.db   owner=openbao:openbao  mode=600
```

The server runs as `uid=100(openbao) gid=1000(openbao)`. `/openbao/file` exists
in the image already, owned by that user, and **an empty named volume mounted
over an existing directory inherits that directory's ownership**. So the server
can write.

Mount a named volume on a path the image does not create - `/openbao/data`, say
- and Docker creates that directory itself, owned by root:

```
drwxr-xr-x    2 root     root          4096 /openbao/data
```

The server then cannot open its database and the node dies at startup:

```
error initializing storage of type raft: failed to create fsm:
failed to open bolt file: open /openbao/data/vault.db: permission denied
```

Which is why `path = "/openbao/file"` is not a style choice.

## What `.env` reaches

```
.env                       docker-compose.yml
----                       ------------------
BAO_VERSION=2.7.1   -----> image: openbao/openbao:${BAO_VERSION:-2.7.1}
BAO_1_PORT=8200     -----> ports: "${BAO_1_PORT:-8200}:8200"
BAO_2_PORT=8210     -----> ports: "${BAO_2_PORT:-8210}:8200"
BAO_3_PORT=8220     -----> ports: "${BAO_3_PORT:-8220}:8200"
```

`.env` is read by **Compose**, not by the server. It substitutes values into the
Compose file before Docker sees it, which is why `docker compose config` shows
real numbers rather than placeholders.

The `:-8200` part is a default. Delete `.env` entirely and the file still works.

Nothing in `.env` reaches the node configs - HCL has no variable substitution
here. That is why the ports appear only in the Compose file and the HCL always
says 8200.

## Where Stage 3's secrets will go

Not created yet, but plan for it now:

```
C:\openbao-lab\
+-- .secrets\                   <-- Stage 3 writes here
    +-- init.json               5 unseal keys + the root token
```

`gitignore.example` already covers it. This is the reason for Step 1's
instruction to work **outside** any git checkout: belt and braces. The
`.gitignore` protects you inside a repository; being outside one removes the
possibility altogether.

Nothing in `.secrets` should ever be printed to a terminal you are recording,
pasted into an issue, or committed.

## Related

- [01-cluster-topology.md](01-cluster-topology.md) - the shape of the cluster
- [03-ports-and-addresses.md](03-ports-and-addresses.md) - which address is used by whom
