# Diagram 03 - Ports and addresses

[Back to Stage 2](../README.md) | [All diagrams](README.md)

There are six address-shaped settings across these files and they are the most
commonly confused part of the stage. This page says which is which, who reads
each one, and what breaks when it is wrong.

## The two ports

```
   8200  API and UI        clients, the CLI, the healthcheck, retry_join
   8201  cluster traffic   Raft replication, standby-to-active forwarding
```

Only 8200 is published to your machine. 8201 never leaves the Docker network.

## Who uses which address

```
                        +---------------------------+
   your browser  -->    |  localhost:8200           |  published port
   your CLI      -->    +---------------------------+
                                    |
                                    v
   ===================== Docker network "bao" =====================
                                    |
                         +----------------------+
                         |       bao-1          |
                         |                      |
   bind addresses:       |  0.0.0.0:8200  API   | <--- clients, healthcheck,
                         |  0.0.0.0:8201  clus. |      and peer join requests
                         +----------------------+
                                    |
   advertised:            api_addr     = http://bao-1:8200
                          cluster_addr = http://bao-1:8201
                                    |
                                    v
                    "peers and redirected clients: reach me here"
                                    |
                 +------------------+------------------+
                 v                                     v
            +----------+                          +----------+
            |  bao-2   |                          |  bao-3   |
            +----------+                          +----------+
```

```mermaid
graph TB
    CLI["Your CLI / browser<br/>localhost:8200"]

    subgraph n1["bao-1"]
        BIND1["binds 0.0.0.0:8200 (api)<br/>binds 0.0.0.0:8201 (cluster)"]
        ADV1["advertises<br/>api_addr http://bao-1:8200<br/>cluster_addr http://bao-1:8201"]
    end

    N2["bao-2"]
    N3["bao-3"]

    CLI -->|published port| BIND1
    ADV1 -->|"reach me here"| N2
    ADV1 -->|"reach me here"| N3
    N2 -->|join request to :8200| BIND1
    N2 <-->|Raft on :8201| BIND1
```

## Bind versus advertise

This is the distinction that matters, and getting it wrong produces a cluster
that silently never forms.

| | Setting | Says | Lives in |
|---|---|---|---|
| **Bind** | `listener.address` | where this process **listens** | the `listener` block |
| **Bind** | `listener.cluster_address` | where cluster traffic **listens** | the `listener` block |
| **Advertise** | `api_addr` | how **others should reach** this node's API | top level |
| **Advertise** | `cluster_addr` | how **others should reach** this node for Raft | top level |

Bind addresses are `0.0.0.0` - all interfaces. Advertised addresses are the
node's own service name.

### Why bind is 0.0.0.0

```hcl
address = "0.0.0.0:8200"
```

Binding `127.0.0.1` would make the node reachable only from inside its own
container. The published port would connect to nothing and the other two nodes
could not reach it either.

The container is the security boundary here, not the bind address.

### Why advertise is the service name

```hcl
api_addr     = "http://bao-1:8200"
cluster_addr = "http://bao-1:8201"
```

An advertised address must resolve **from wherever the caller is**. Inside the
Compose network, `bao-1` resolves through Docker's embedded DNS.

Not an IP address, which would change when a container is recreated. And
emphatically not `localhost`:

```
   WRONG:  api_addr = "http://127.0.0.1:8200"

   bao-1 tells bao-2: "reach me at 127.0.0.1:8200"
   bao-2 connects to 127.0.0.1:8200  --->  bao-2 itself

   Every node talks to itself. Nothing errors. The cluster never forms,
   and the logs look completely normal.
```

That is the worst class of configuration error: no error message, and a symptom
("only one node in `list-peers`") that points nowhere near the cause.

## `api_addr` has a second job

Once the cluster is running, a standby node answers some requests with a
redirect to the active node. `api_addr` is the address it puts in that redirect.

Wrong value, and clients get redirected somewhere they cannot reach - which
presents as an intermittent client failure rather than a configuration error,
because it only happens on the requests that redirect.

You can see which node is active from any node:

```
Active Node Address     http://bao-1:8200
```

That string is the active node's `api_addr`, read straight from its config. If
it looks wrong there, it is wrong.

## `retry_join` uses the API port

```hcl
retry_join {
  leader_api_addr = "http://bao-2:8200"
}
```

**8200, not 8201.** The join request is an ordinary API call. Using 8201 here
produces a node that retries forever against a port that will not answer it -
and because `retry_join` is designed to retry quietly, you get no error, just a
cluster that never grows.

The parameter name says so: `leader_api_addr`.

## Every address in the four files, at a glance

For `bao-1`. The other two are the same with their own names.

| Where | Setting | Value | Read by |
|---|---|---|---|
| Compose | `ports` | `8200:8200` | Docker |
| Compose | `BAO_ADDR` | `http://127.0.0.1:8200` | the **CLI inside the container** |
| Compose | `BAO_API_ADDR` | `http://bao-1:8200` | the server |
| Compose | `BAO_CLUSTER_ADDR` | `http://bao-1:8201` | the server |
| Compose | healthcheck URL | `http://127.0.0.1:8200/v1/sys/health?...` | Docker, from inside the container |
| HCL | `listener.address` | `0.0.0.0:8200` | the server, to bind |
| HCL | `listener.cluster_address` | `0.0.0.0:8201` | the server, to bind |
| HCL | `retry_join.leader_api_addr` | `http://bao-2:8200`, `http://bao-3:8200` | the server, to join |
| HCL | `api_addr` | `http://bao-1:8200` | peers and redirected clients |
| HCL | `cluster_addr` | `http://bao-1:8201` | peers, for Raft |

### The three loopback addresses are not mistakes

`BAO_ADDR` and the healthcheck URL both use `127.0.0.1`, and both are correct,
because both run **inside** the container and are talking to that same
container:

- `BAO_ADDR` configures the `bao` CLI, so `docker exec bao-1 bao status` works
  with no flags.
- The healthcheck is a local liveness probe. Docker runs it inside the
  container.

Everything that crosses between containers uses a service name. Everything that
stays inside one uses loopback. That rule resolves all six settings.

## After Stage 8

TLS adds a second listener per node rather than replacing the first:

| | Plain | TLS |
|---|---|---|
| API, in container | 8200 | 8300 |
| Cluster, in container | 8201 | 8301 |
| Host port, bao-1 | 8200 | 8300 |
| Host port, bao-2 | 8210 | 8310 |
| Host port, bao-3 | 8220 | 8320 |

Which is why the Stage 2 host ports are spaced ten apart - the room was left
deliberately.

The healthcheck keeps using plain 8200 on loopback even after TLS is on. A
liveness probe is not a client, and making a minimal container's `wget` verify
a certificate against itself buys nothing.

## Related

- [01-cluster-topology.md](01-cluster-topology.md) - the shape of the cluster
- [04-bootstrap-order.md](04-bootstrap-order.md) - how the three become one cluster
- [06-troubleshooting.md](../06-troubleshooting.md) - "the cluster never forms, and the logs look fine"
