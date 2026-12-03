# Stage 2 - The Compose file and the node configs, line by line

This stage writes the whole cluster definition: one Compose file and three node
configuration files. By the end you will have four files on disk, every line of
which you can explain, and a validation script that confirms they are correct.

**Nothing is started in this stage.** That is deliberate. Stage 3 does the
first boot, the initialisation and the unseal. Starting a cluster you cannot
read is how people end up with a working lab and no idea why it works.

## Tested against

| Component | Version |
|---|---|
| OpenBao image | `openbao/openbao:2.7.1` |
| Docker Engine | 29.9.2 |
| Docker Compose | v5.6.1 |
| Host | Windows 11 with WSL 2; also valid on macOS and Linux |

Compose v2 or later is required. The file uses YAML anchors and
`depends_on` with a `condition`, and the old standalone `docker-compose` v1
supports neither.

## Read in this order

| # | Document | What it covers |
|---|---|---|
| - | [Prerequisites](../prerequisites/README.md) | Docker install and verification. Do this first. |
| 01 | [Folder layout](01-folder-layout.md) | Where the four files go and why the layout matters |
| 02 | [The Compose file, line by line](02-compose-line-by-line.md) | The anchor, capabilities, healthcheck, ports, volumes |
| 03 | [The node config, line by line](03-node-config-line-by-line.md) | Storage, listener, advertised addresses |
| 04 | [Settings reference](04-settings-reference.md) | Every setting in one table, for looking things up later |
| 05 | [Lab steps](05-lab-steps.md) | Do it yourself, start to finish |
| 06 | [Troubleshooting](06-troubleshooting.md) | Every error message this stage can produce |
| 07 | [What changes later](07-what-changes-later.md) | The debt this stage carries, and which stage pays it |

Diagrams are in [diagrams/](diagrams/), and are referenced from the documents
that need them.

## The four questions this stage answers

Most people can copy a Compose file that works. Far fewer can answer these,
and all four come up the first time something breaks:

1. **Why does this lab have neither `cap_add: IPC_LOCK` nor `disable_mlock`,
   when nearly every example online has both?** Because OpenBao removed mlock
   in 2.0.0. One of the two values you will see for `disable_mlock` now stops
   the node from starting.
   See [02](02-compose-line-by-line.md#cap_add-ipc_lock-and-disable_mlock---the-pair-this-file-does-not-have).

2. **Why is the healthcheck told to treat a sealed node as healthy?** Because
   a freshly started cluster is sealed, and a healthcheck that calls that
   unhealthy would deadlock the startup order.
   See [02](02-compose-line-by-line.md#the-healthcheck).

3. **Why `/openbao/file` and not `/openbao/data`?** Because one of those paths
   exists in the image already and is owned by the user the server runs as, and
   the other is not. Get it wrong and the node will not start.
   See [03](03-node-config-line-by-line.md#path--openbaofile).

4. **Why does each node list the other two in `retry_join`, with no primary
   anywhere?** Because there is no primary. Whichever node is initialised
   first becomes the cluster.
   See [03](03-node-config-line-by-line.md#retry_join).

## What you end up with

```
your-working-directory/
  docker-compose.yml
  .env
  .gitignore
  config/
    bao-1.hcl
    bao-2.hcl
    bao-3.hcl
  scripts/
    validate.ps1
    validate.sh
```

Four files that define the cluster, two that configure your copy of it, and a
script that checks them.

Run the validation script and you should see this:

```
-----------------------------------------------------------
Stage 2 complete. All checks passed.
Nothing has been started. Stage 3 runs 'docker compose up -d'.
-----------------------------------------------------------
```

## The files

Everything you need is in [files/](files/). Copy that directory's contents into
a working directory of your own - do not work inside this repository, because
Stage 3 writes secrets and you do not want them anywhere near a checkout you
might push.

[Lab steps](05-lab-steps.md) walks through it command by command.
