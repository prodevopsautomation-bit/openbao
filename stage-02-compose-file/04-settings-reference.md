# 04 - Settings reference

[Back to Stage 2](README.md) | Previous: [The node config](03-node-config-line-by-line.md) | Next: [Lab steps](05-lab-steps.md)

Every setting in the four files, in one place, for looking things up later.
The line-by-line documents explain *why*; this one is for *what*.

Tested against `openbao/openbao:2.7.1`, Docker Engine 29.9.2, Compose v5.6.1.

## Compose: the shared block

All three services inherit these through `<<: *bao-common`.

| Key | Value here | What it does | Change it when |
|---|---|---|---|
| `image` | `openbao/openbao:${BAO_VERSION:-2.7.1}` | The image and tag. Pinned, with the tag overridable from `.env`. | Upgrading. Never use `latest` - a silent image change is the hardest cluster fault to diagnose. |
| `command` | `server` | Overrides the image's default command. `bao server` with `-config=/openbao/config` from the entrypoint. | Never, in this lab. |
| `restart` | `unless-stopped` | Docker restarts a crashed container, but respects an explicit `docker stop`. | Use `no` if you want a crash to stay visible. |
| `networks` | `[bao]` | Attaches to the user-defined network where service names resolve. | Never, in this lab. |
| `healthcheck.test` | `wget` against `/v1/sys/health` with three query parameters | Decides whether Docker calls the container healthy. See the status table below. | Only if you change the API port. |
| `healthcheck.interval` | `10s` | Gap between checks once running. | Lengthen on a slow machine. |
| `healthcheck.timeout` | `3s` | A check that takes longer counts as a failure. | Lengthen if the host is heavily loaded. |
| `healthcheck.retries` | `12` | Consecutive failures before `unhealthy`. | Raise if first boot is slow. |
| `healthcheck.start_period` | `10s` | Grace window where failures do not count toward `retries`. | Raise on a slow disk. |

### The health endpoint's status codes

`/v1/sys/health` answers with a status code that encodes the node's state. The
default codes are not what a Compose healthcheck wants on a first boot.

| Node state | Default code | With this lab's parameters |
|---|---|---|
| Active (leader), unsealed | 200 | 200 |
| Standby, unsealed | 429 | 200, because `standbyok=true` |
| Sealed | 503 | 200, because `sealedcode=200` |
| Uninitialised | 501 | 200, because `uninitcode=200` |

Verified: the same request without the parameters answers 503 on a sealed node,
with them it answers 200.

| Parameter | Effect |
|---|---|
| `standbyok=true` | A standby node is healthy rather than 429 |
| `sealedcode=200` | A sealed node answers 200 rather than 503 |
| `uninitcode=200` | An uninitialised node answers 200 rather than 501 |

The reason all three are needed: at the moment `docker compose up` runs,
every node is uninitialised *and* sealed. Without these, no node ever becomes
healthy, and `depends_on: condition: service_healthy` waits forever.

**Quoting trap.** The URL contains `&`. In the Compose file it is inside a
quoted YAML string in exec form, which is safe. If you retype this check at a
shell prompt, quote the whole URL - an unquoted `&` backgrounds the command in
`sh` and is a statement separator in PowerShell, and you will get a 503 and
conclude the parameters do not work.

## Compose: per-service keys

| Key | What it does | Notes |
|---|---|---|
| `container_name` | Fixes the container's name | Without it you get `<project>_bao-1_1`. Fixed names make `docker exec bao-1 ...` work from any directory. A fixed name means only one copy can run at a time. |
| `hostname` | The name the container answers to on the network | Must match what `retry_join` and `api_addr` use. |
| `environment` | Variables for the server and the in-container CLI | See the table below. |
| `ports` | `host:container` publication | Only 8200 is published. 8201 is internal. |
| `volumes` | The config bind mount and the Raft data volume | Order within the list does not matter. |
| `depends_on` | Start ordering with a health condition | `bao-2` and `bao-3` wait for `bao-1` to be healthy. Ordering only - not a functional dependency. |

### The environment variables

| Variable | Value | Read by |
|---|---|---|
| `BAO_ADDR` | `http://127.0.0.1:8200` | The `bao` **CLI inside this container**. Points at the node's own loopback so `docker exec bao-1 bao status` works with no flags. |
| `BAO_API_ADDR` | `http://bao-1:8200` | The **server**. Must agree with `api_addr` in the HCL. |
| `BAO_CLUSTER_ADDR` | `http://bao-1:8201` | The **server**. Must agree with `cluster_addr` in the HCL. |
| `BAO_RAFT_NODE_ID` | `bao-1` | The **server**. Must agree with `node_id` in the HCL. |

The last three duplicate what the HCL already says, deliberately. Keep them
identical. If you ever let them disagree you are relying on a precedence rule
between environment and config file that is easy to get wrong and tedious to
debug, because the symptom is a cluster that half-forms. Change both or neither.

`BAO_ADDR` is the odd one out and is *not* a duplicate: it configures the CLI,
not the server, which is why it is loopback while the others are service names.

## Compose: top-level keys

| Key | Value | Notes |
|---|---|---|
| `x-bao-common` | the anchor | `x-` prefixed keys are ignored by Compose itself. This is how you define a reusable block. |
| `networks.bao.name` | `bao` | Without an explicit `name`, Compose would call it `<project>_bao`. |
| `volumes.bao-N-raft` | empty definition | An empty body means "a named volume with default settings". |

There is **no `version:` key**. It was deprecated in the Compose spec; Compose
v2 and later warn about it if present. Leave it out.

## Node config: top-level settings

| Setting | Value here | What it does |
|---|---|---|
| `ui` | `true` | Serves the browser UI on the API listener |
| `cluster_name` | `"openbao-dev"` | A label shown in `bao status` and in telemetry |
| `log_level` | `"info"` | `trace`, `debug`, `info`, `warn`, `error`. `info` shows the startup decisions; `warn` hides them |
| `log_format` | `"json"` | `standard` or `json`. JSON lines can be filtered by field |
| `api_addr` | `"http://bao-1:8200"` | The address this node **advertises** to clients and peers |
| `cluster_addr` | `"http://bao-1:8201"` | The address this node advertises for node-to-node traffic |

`api_addr` and `cluster_addr` are advertised addresses, not bind addresses. The
`listener` block binds. Setting these to `127.0.0.1` tells every peer to reach
this node on the peer's own loopback, and the cluster never forms.

## Node config: the storage block

| Setting | Value here | What it does |
|---|---|---|
| `storage "raft"` | - | Selects integrated storage. No external database |
| `path` | `"/openbao/file"` | Where the node's database lives, inside the container |
| `node_id` | `"bao-1"` | This node's identity in the Raft cluster. Unique, stable |
| `retry_join` | two blocks | Addresses to ask for membership. The other two nodes, never itself. API port, not cluster port |
| `autopilot_reconcile_interval` | `"10s"` | How often autopilot reviews the voter set. Lab value; leave at default in production |
| `autopilot_update_interval` | `"2s"` | How often node state is refreshed. Lab value |

`path` must be `/openbao/file`. That directory exists in the image and is owned
by the user the server runs as (`uid=100(openbao) gid=1000(openbao)`), and an
empty named volume inherits the ownership of the directory it is mounted over.
A volume on a path the image does not create is made root-owned and the node
cannot write. Confirmed on a real boot:

```
/openbao/file            owner=openbao:openbao  mode=755
/openbao/file/vault.db   owner=openbao:openbao  mode=600
```

## Node config: the listener block

| Setting | Value here | What it does |
|---|---|---|
| `address` | `"0.0.0.0:8200"` | Where the API and UI bind. `0.0.0.0` is what makes the published port reachable |
| `cluster_address` | `"0.0.0.0:8201"` | Where node-to-node traffic binds |
| `tls_disable` | `true` | **Everything is plain text.** Stage 8 turns TLS on |

## Settings that are NOT here, and why

| Setting | Status | Notes |
|---|---|---|
| `disable_mlock` | **obsolete since OpenBao 2.0.0** | `true` is ignored; `false` refuses to start. See [02](02-compose-line-by-line.md#cap_add-ipc_lock-and-disable_mlock---the-pair-this-file-does-not-have) |
| `cap_add: IPC_LOCK` | no-op | Nothing in OpenBao asks for the capability. `VmLck: 0 kB` either way |
| `version:` in Compose | deprecated | Compose warns if present |
| `telemetry` block | later stage | Metrics |
| `audit` block | later stage | Audit devices |
| `seal` block | later stage | Auto-unseal. Stage 2 uses Shamir, which needs no config |
| A TLS listener | Stage 8 | Needs a CA, a certificate with correct SANs, and a key on three nodes |
| `max_lease_ttl` / `default_lease_ttl` | not needed yet | Defaults are fine until leases matter |

## Environment variables you will use from your own shell

Not in the files, but needed from Stage 3 onwards.

| Variable | Example | Notes |
|---|---|---|
| `BAO_ADDR` | `http://127.0.0.1:8200` | Which node your CLI talks to. Set it per shell |
| `BAO_TOKEN` | - | Your token. Prefer this to `-token=` on the command line, which lands in shell history |
| `BAO_NAMESPACE` | - | Only once you use namespaces |
| `BAO_SKIP_VERIFY` | `true` | Only relevant after Stage 8, and only with self-signed certificates |

## Quick command reference for this stage

| Command | What it does |
|---|---|
| `docker compose config` | Parse and print the merged file. Does not start anything |
| `docker compose config --images` | List the resolved image per service. Three lines means the anchor merged correctly |
| `docker compose config --services` | List service names |
| `.\scripts\validate.ps1` | Every check in this stage |
| `bash scripts/validate.sh` | The same, on macOS and Linux |

Nothing in this stage starts a container. Stage 3 runs `docker compose up -d`.
