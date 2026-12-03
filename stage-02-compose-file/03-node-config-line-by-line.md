# 03 - The node config, line by line

[Back to Stage 2](README.md) | Previous: [The Compose file](02-compose-line-by-line.md) | Next: [Settings reference](04-settings-reference.md)

The full file is [files/config/bao-1.hcl](files/config/bao-1.hcl). The other
two differ in three places only, listed in
[01-folder-layout.md](01-folder-layout.md#why-the-configs-are-separate-files).

The format is HCL. Blocks are `type "label" { ... }`, assignments are
`key = value`, and comments are `//` or `#`.

## How the file is found

The image entrypoint runs:

```
bao server -config=/openbao/config
```

When `-config` names a **directory**, every `.hcl` file in it is read and the
results merged. When it names a **file**, only that file is read.

The Compose file mounts one config onto `/openbao/config/bao.hcl`, so the
directory contains exactly one file and there is no merge order to think
about. Mount a second file there and both are loaded, which is a useful way to
add a block later without editing the original - and a good way to confuse
yourself if you forget it is there.

## `ui = true`

Serves the browser UI on the API listener. Visit `http://localhost:8200` after
Stage 3 and you get a login page.

Convenient in a lab. In production, decide deliberately: the UI is a login
surface, and if nobody uses it, it is surface for nothing.

## No `disable_mlock` line

You will see `disable_mlock = true` in nearly every OpenBao and Vault config
online. It is not in this file, and it is not an omission.

OpenBao removed mlock in 2.0.0 and the setting is obsolete. `true` is accepted
and ignored; `false` stops the node from starting. The full explanation, the
tested behaviour of all three cases, and what to do about swap instead are in
[02-compose-line-by-line.md](02-compose-line-by-line.md#cap_add-ipc_lock-and-disable_mlock---the-pair-this-file-does-not-have).

Leaving the line out is the honest option: there is no behaviour behind it to
describe.

## `cluster_name = "openbao-dev"`

Appears in `bao status` and in telemetry. Name it after the environment rather
than the product - `openbao-dev`, `openbao-prod` - because you will eventually
have more than one and metrics from two clusters both called `openbao` are
worthless.

## `log_level` and `log_format`

```hcl
log_level  = "info"
log_format = "json"
```

`info` is the right default: `debug` is extremely verbose and `warn` hides the
startup lines that tell you what the node decided about storage and listeners.

`json` is chosen for a reason that matters later: JSON lines can be filtered by
field, so when a cluster misbehaves you can ask precise questions of the log
instead of reading it. For a first boot `logfmt` is friendlier to the eye, and
switching this to `"standard"` while you are learning is reasonable. Switch it
back before anything ships.

## The storage block

```hcl
storage "raft" {
  path    = "/openbao/file"
  node_id = "bao-1"
  ...
}
```

`"raft"` selects integrated storage: each node keeps a full copy of the data in
a local database and the nodes agree on changes through the Raft consensus
protocol. There is no external database to run, back up or secure, which is
why it is the sensible default for a cluster of this size.

### `path = "/openbao/file"`

The directory the node's database lives in, **inside the container**. The
Compose file mounts a named volume here.

This specific path is not arbitrary, and choosing a different one is the single
most common way to make this lab fail to start. The short version:

- The server runs as `uid=100(openbao) gid=1000(openbao)`.
- `/openbao/file` exists in the image already, owned by that user.
- An empty named volume mounted over an existing directory **inherits that
  directory's ownership**, so the server can write.
- A named volume mounted on a path the image does not create - `/openbao/data`,
  for instance - gets a directory created by Docker and owned by `root`. The
  server cannot write, and the node dies at startup.

Confirmed on a real boot:

```
/openbao/file            owner=openbao:openbao  mode=755
/openbao/file/vault.db   owner=openbao:openbao  mode=600
```

The database file is `vault.db`, mode 600, owned by the runtime user. The name
is a legacy of the project's history and is not something you set.

### `node_id = "bao-1"`

The node's identity within the Raft cluster. Three rules:

1. It must be unique across the cluster.
2. It must match `BAO_RAFT_NODE_ID` in the Compose file.
3. Once the node has joined, do not change it. A node whose `node_id` changes
   is a **new** node as far as Raft is concerned; the old one remains in the
   peer list as a member that never answers, and on a three-node cluster two
   such ghosts cost you quorum.

This is the name you will see in `raft list-peers`:

```
Node     Address       State       Voter
----     -------       -----       -----
bao-1    bao-1:8201    leader      true
bao-2    bao-2:8201    follower    true
bao-3    bao-3:8201    follower    false
```

### `retry_join`

```hcl
  retry_join {
    leader_api_addr = "http://bao-2:8200"
  }
  retry_join {
    leader_api_addr = "http://bao-3:8200"
  }
```

Each node lists **the other two, and never itself**.

On start, a node that is not yet part of a cluster works through these
addresses asking to be let in. If nobody answers - because no node has been
initialised yet - it keeps retrying, indefinitely and harmlessly.

**Who wins the bootstrap.** Whichever node you run `operator init` on becomes
the cluster. The other two are already retrying, so within a few seconds of
that node being unsealed they find it and join. This is why:

- There is no "primary" setting anywhere in these files.
- The order you start the containers in does not matter.
- `bao-1` is the init target by convention only. Initialise `bao-3` instead
  and everything works identically.

**They are API addresses, port 8200, not cluster addresses.** The join request
is an ordinary API call. Using 8201 here is a natural mistake and produces a
node that retries forever against a port that will not answer it.

One consequence worth knowing: the joining node must reach the leader **and**
the leader must be unsealed. A node cannot join a sealed cluster. In practice
that means the unseal order in Stage 3 is: initialise and unseal one node
first, let the others join, then unseal them. Unseal the followers too early
and nothing bad happens - the command simply has no cluster to act on yet.

### Autopilot

```hcl
  autopilot_reconcile_interval = "10s"
  autopilot_update_interval    = "2s"
```

Autopilot manages the voter set without you. A node that stays unreachable is
eventually removed; a new node that catches up is promoted from non-voter to
voter.

You can watch the promotion happen. A node that has just joined appears with
`Voter false` and becomes `Voter true` once it has been stable long enough:

```
bao-3    bao-3:8201    follower    false     <- just joined
bao-3    bao-3:8201    follower    true      <- promoted
```

These two intervals are deliberately short so that the behaviour is visible
within a few seconds rather than a few minutes. **Leave them at their defaults
in production** - short intervals mean more frequent internal operations, and
a node flapping in and out of the voter set is worse than a node that is
briefly stale.

## The listener

```hcl
listener "tcp" {
  address         = "0.0.0.0:8200"
  cluster_address = "0.0.0.0:8201"
  tls_disable     = true
}
```

### `address`

Where the API and UI listen, inside the container. `0.0.0.0` binds all
interfaces, which is what makes the published port reachable from your machine.

Binding `127.0.0.1` here would make the node reachable only from inside its own
container - the published port would connect to nothing, and the other two
nodes could not reach it either.

### `cluster_address`

Where node-to-node traffic listens: Raft replication, and request forwarding
from a standby to the active node. Clients never connect here, and the Compose
file does not publish it.

The convention is API port plus one. Nothing enforces that; it is a convention
worth keeping because every runbook and every diagram assumes it.

### `tls_disable = true`

**The most important line in this file to remember.**

With this set, everything between a client and this node travels in plain text:
tokens, secret values, the root token you generate in Stage 3. Anything on the
network path can read them, and on a shared or corporate network that is not a
hypothetical.

It is here because TLS has prerequisites - a certificate authority, a
certificate with the right subject alternative names, a key distributed to
three nodes - and introducing all of that in the same stage as Raft, anchors,
healthchecks and volume ownership would teach none of it well.

Stage 8 turns it on properly. Until then:

- Keep the cluster on your own machine.
- Do not store anything in it you would mind seeing in plain text.
- Do not reuse the root token from this lab anywhere else.

See [07-what-changes-later.md](07-what-changes-later.md) for what the file
looks like afterwards.

## The advertised addresses

```hcl
api_addr     = "http://bao-1:8200"
cluster_addr = "http://bao-1:8201"
```

These are the addresses the node **advertises**: it tells its peers and
redirected clients "reach me here". They are not bind addresses - the listener
block does the binding - and they are the setting people most often get wrong.

They must resolve from wherever the caller is. Inside the Compose network,
`bao-1` resolves through Docker's embedded DNS. That is why the service name
appears here rather than an IP address, which would change, or `localhost`,
which would be catastrophic:

- Set `api_addr = "http://127.0.0.1:8200"` and the node tells its peers to
  reach it on **their own** loopback. Each peer then talks to itself. The
  cluster never forms, and the logs show join attempts that appear to succeed
  against the wrong node.
- The same mistake in `cluster_addr` breaks Raft replication in the same way.

`api_addr` has a second job once the cluster is running. A standby node answers
some requests with a redirect to the active node, and `api_addr` is the address
it puts in that redirect. If it is wrong, clients get redirected somewhere they
cannot reach - which looks like an intermittent client failure rather than a
configuration error.

See [diagrams/03-ports-and-addresses.md](diagrams/03-ports-and-addresses.md)
for which address is used by whom.

## What is deliberately not in this file

Four things you will see in other people's configs and will add in later
stages:

| Missing | Added in |
|---|---|
| A TLS listener | Stage 8 |
| A `telemetry` block | the metrics stage |
| An `audit` block | the audit stage |
| `seal` configuration for auto-unseal | the auto-unseal stage |

Every line in this file earns its place now. Adding settings whose purpose you
will not understand for six stages is how configuration files become folklore.
