# Diagram 04 - Bootstrap order

[Back to Stage 2](../README.md) | [All diagrams](README.md)

How three identical nodes become one cluster, and why the order is not what most
people expect.

Stage 2 writes the files; Stage 3 runs this. It is here because the files were
designed around it - `retry_join`, the healthcheck overrides and `depends_on`
only make sense once you can see this sequence.

Every step below was observed on a real boot of the Stage 2 file set.

## The sequence

```
  1. docker compose up -d
     +-- bao-1 starts            sealed, uninitialised
     |   healthcheck -> 200      (because uninitcode=200)
     |   depends_on released
     +-- bao-2 starts            sealed, uninitialised
     +-- bao-3 starts            sealed, uninitialised

     All three now retry_join in a loop. Nobody answers, because
     no node is a cluster yet. This is harmless and indefinite.

                 |
                 v

  2. bao operator init   (on any one node; bao-1 by convention)

     +-- that node becomes THE cluster
     +-- prints 5 unseal keys and a root token  <-- ONCE. NEVER AGAIN.
     +-- node is still SEALED

     Followers are still retrying. They get 503 from bao-1,
     because a sealed node answers 503 to everything:

        Error making API request.
        URL: PUT http://bao-3:8200/v1/sys/storage/raft/bootstrap/challenge
        Code: 503.

     This log line is NORMAL. It is not a fault.

                 |
                 v

  3. unseal bao-1   (3 of the 5 keys)

     +-- bao-1 becomes unsealed and active (leader)
     +-- it now answers the join requests that were failing

                 |
                 v

  4. bao-2 and bao-3 join, automatically, within seconds

        successfully joined the raft cluster

     +-- both are now MEMBERS
     +-- both are still SEALED

                 |
                 v

  5. unseal bao-2 and bao-3   (the SAME 3 keys)

     +-- both become unsealed, HA Mode: standby

                 |
                 v

  6. autopilot promotes them to voters

        bao-3   follower   Voter false   <-- just joined
        bao-3   follower   Voter true    <-- promoted

                 |
                 v

  7. Done.

        Healthy:              true
        Failure Tolerance:    1
        Leader:               bao-1
```

```mermaid
sequenceDiagram
    participant You
    participant B1 as bao-1
    participant B2 as bao-2
    participant B3 as bao-3

    You->>B1: compose up
    You->>B2: compose up
    You->>B3: compose up
    Note over B1,B3: all sealed, uninitialised
    B2->>B1: retry_join
    B1--xB2: 503 (sealed)
    B3->>B1: retry_join
    B1--xB3: 503 (sealed)

    You->>B1: operator init
    B1->>You: 5 unseal keys + root token (once)
    Note over B1: is now the cluster, still sealed

    You->>B1: unseal x3
    Note over B1: unsealed, active (leader)

    B2->>B1: retry_join
    B1->>B2: joined
    B3->>B1: retry_join
    B1->>B3: joined
    Note over B2,B3: members, still sealed

    You->>B2: unseal x3 (same keys)
    You->>B3: unseal x3 (same keys)
    Note over B2,B3: unsealed, standby

    Note over B1,B3: autopilot promotes to voter<br/>Failure Tolerance: 1
```

## The three things people get wrong

### 1. Unsealing the followers too early does nothing

If you unseal `bao-2` before it has joined, it reports `Sealed true` and
`Unseal Progress` resets to `0/3`. Nothing is broken - there is simply no
cluster for the unseal to act on yet.

Observed on a real boot: unsealing the followers immediately after the leader
left both at `Sealed true`. Repeating exactly the same unseal a few seconds
later, once they had joined, brought both to `Sealed false, HA Mode standby`.

**A node cannot join a sealed cluster, and cannot be unsealed before it joins.**
Leader first, then followers. Expect to run the follower unseal twice.

### 2. There is one key set for the whole cluster

Not one per node. `operator init` generates five keys once, and the same three
unseal every node. Running `operator init` a second time on another node does
not create a second cluster - it fails, because that node is already a member.

### 3. The 503 in the logs is not an error

```
Code: 503.
```

Every correct first boot produces this. The joining node is asking a sealed peer
for membership. Do not start changing `retry_join` addresses because of it.

## Why the healthcheck has to accept a sealed node

Look at step 1 again. At the moment `docker compose up` runs, every node is
uninitialised **and** sealed. By default `/v1/sys/health` answers:

- 501 when uninitialised
- 503 when sealed

So without the query parameters, no node is ever healthy, `bao-2` and `bao-3`
wait on `depends_on: condition: service_healthy` forever, and the cluster can
never be initialised - a deadlock created entirely by a healthcheck that was
technically correct.

Hence:

```
?standbyok=true&sealedcode=200&uninitcode=200
```

"Healthy" here means **listening**, which is all a peer needs before it can
start its join attempts. Liveness, not readiness.

| Node state | Default | With the parameters |
|---|---|---|
| Active, unsealed | 200 | 200 |
| Standby, unsealed | 429 | 200 |
| Sealed | 503 | 200 |
| Uninitialised | 501 | 200 |

Verified: the same request without the parameters answers 503 on a sealed node;
with them it answers 200.

## Why `depends_on` is ordering only

```yaml
    depends_on:
      bao-1:
        condition: service_healthy
```

This is not a functional dependency. `bao-2` does not need `bao-1` to exist -
if all three started simultaneously they would all retry and the cluster would
form just the same.

It is there to make the boot **legible**: logs in a predictable order, and the
same sequence every time, which matters when you are learning or demonstrating.

The proof that it is cosmetic: `bao-1` has no `depends_on` at all, and
initialising `bao-3` instead works identically.

## There is no primary

Worth stating plainly, because people look for the setting:

- No `primary`, `leader` or `bootstrap` key exists in these files.
- The order you start the containers in does not matter.
- Whichever node you run `operator init` on becomes the cluster.
- `bao-1` is the init target **by convention only**.

Each node lists the other two in `retry_join` and never itself. The cluster
resolves who leads by election, not configuration.

## After a restart

The part that surprises everyone:

```
  docker compose restart
         |
         v
  all three containers come back UP
         |
         v
  all three come back SEALED
```

`restart: unless-stopped` restores the container, not the cluster. With the
Shamir seal - which is what Stage 2 uses - somebody must supply three keys to
three nodes, every single time.

Confirmed: after a restart all three nodes report

```
Initialized        true
Sealed             true
Unseal Progress    0/3
```

They remain members - no rejoin is needed, since Raft membership is in the
storage - but they serve nothing until unsealed.

Stage 7 covers auto-unseal, which is the real answer to this.

## Before you run step 2

`operator init` prints five unseal keys and a root token **once**. Nothing can
recover them. Before you run it:

- Have somewhere to put them that is not your terminal scrollback.
- Make sure `.gitignore` is in place - Step 4 of the lab.
- In a real deployment, distribute the keys to different people. A threshold of
  three is meaningless if one person holds all five.
- Revoke the root token once bootstrap is finished. It is not a working
  credential.

## Related

- [01-cluster-topology.md](01-cluster-topology.md) - the shape of the cluster
- [03-ports-and-addresses.md](03-ports-and-addresses.md) - why `retry_join` uses 8200
- [06-troubleshooting.md](../06-troubleshooting.md) - the failures in this sequence
