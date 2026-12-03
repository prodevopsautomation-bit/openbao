# Diagram 01 - Cluster topology

[Back to Stage 2](../README.md) | [All diagrams](README.md)

What the four files in Stage 2 actually describe: three identical nodes, one
network, three volumes, and three ports published to your machine.

## The shape

```
                         YOUR MACHINE
       localhost:8200       localhost:8210       localhost:8220
              |                    |                    |
    ==========|====================|====================|==========
              |     Docker network "bao"                |
              v                    v                    v
     +------------------+ +------------------+ +------------------+
     |     bao-1        | |     bao-2        | |     bao-3        |
     |                  | |                  | |                  |
     |  api      :8200  | |  api      :8200  | |  api      :8200  |
     |  cluster  :8201  | |  cluster  :8201  | |  cluster  :8201  |
     |                  | |                  | |                  |
     |  node_id: bao-1  | |  node_id: bao-2  | |  node_id: bao-3  |
     +------------------+ +------------------+ +------------------+
              |                    |                    |
              |        Raft replication on 8201         |
              +--------------------+--------------------+
                       (every node to every node)
              |                    |                    |
              v                    v                    v
      [ bao-1-raft ]       [ bao-2-raft ]       [ bao-3-raft ]
       named volume         named volume         named volume
     mounted at /openbao/file in each container
```

```mermaid
graph TB
    subgraph host["Your machine"]
        H1["localhost:8200"]
        H2["localhost:8210"]
        H3["localhost:8220"]
    end

    subgraph net["Docker network: bao"]
        N1["bao-1<br/>api 8200 / cluster 8201"]
        N2["bao-2<br/>api 8200 / cluster 8201"]
        N3["bao-3<br/>api 8200 / cluster 8201"]
    end

    V1[("bao-1-raft")]
    V2[("bao-2-raft")]
    V3[("bao-3-raft")]

    H1 --> N1
    H2 --> N2
    H3 --> N3

    N1 <-->|Raft 8201| N2
    N2 <-->|Raft 8201| N3
    N1 <-->|Raft 8201| N3

    N1 --> V1
    N2 --> V2
    N3 --> V3
```

## What to read from it

**The three nodes are identical except for identity.** Same image, same
capabilities, same healthcheck - which is exactly why the Compose file defines
them once as `x-bao-common` and merges that block into all three. Only
`node_id`, the `retry_join` targets and the advertised addresses differ.

**There is no primary.** Nothing in the diagram or the files marks one node as
special. Whichever node you run `operator init` on becomes the cluster; the
other two are already retrying and join it. `bao-1` is the init target by
convention only.

**Every node talks to every other node.** This is why each config lists the
other two in `retry_join` - a ring would be fragile, so the mesh is complete.

**Each node has its own full copy of the data.** Raft is not sharding. Three
nodes means three complete databases kept in agreement, which is what lets any
one of them die without data loss.

**Only the API port is published.** 8201 carries cluster traffic and never
leaves the Docker network. There is no reason for your machine to reach it, and
publishing it would be surface for nothing.

## Why three and not two

Raft needs a majority to agree before committing a write. With three nodes the
majority is two, so one node can fail and the cluster keeps working.

| Nodes | Majority | Can survive |
|---|---|---|
| 1 | 1 | nothing |
| 2 | 2 | **nothing** |
| 3 | 2 | 1 failure |
| 5 | 3 | 2 failures |

Two nodes is the trap: it doubles your hardware and your failure surface while
tolerating exactly as many failures as one node. Lose either and you lose the
majority.

A healthy three-node cluster reports this, and `Failure Tolerance` is the number
that matters:

```
Healthy:              true
Failure Tolerance:    1
Leader:               bao-1
```

## The host ports

Published on your machine, so you can reach each node individually:

| Node | Host port | Set by |
|---|---|---|
| bao-1 | 8200 | `BAO_1_PORT` in `.env` |
| bao-2 | 8210 | `BAO_2_PORT` in `.env` |
| bao-3 | 8220 | `BAO_3_PORT` in `.env` |

They are spaced ten apart to leave room - Stage 8 adds a TLS port per node at
8300, 8310 and 8320.

Changing these changes only the **host** side. Inside the network every node
still listens on 8200, so `retry_join` and the advertised addresses are
unaffected. That is the whole reason the ports are in `.env`.

## Related

- [02-file-layout.md](02-file-layout.md) - which file maps to which path
- [03-ports-and-addresses.md](03-ports-and-addresses.md) - which address is used by whom
- [04-bootstrap-order.md](04-bootstrap-order.md) - how these three become one cluster
