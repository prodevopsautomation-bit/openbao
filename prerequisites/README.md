# Prerequisites

Everything in these labs runs in Docker on one machine. You do not need a
cloud account, a VM, or a Linux server. Work through this page once and it
covers every stage.

Allow about fifteen minutes, most of which is a download.

## What you need

| Requirement | Minimum | Why |
|---|---|---|
| Docker Engine | 20.10 | Runs the three nodes |
| Docker Compose | v2 | The lab uses YAML anchors and `depends_on` conditions, neither of which the old v1 `docker-compose` handles |
| Disk space | 2 GB free | The image is about 150 MB; each node keeps its own Raft data |
| Memory | 4 GB free | Three nodes, comfortably |
| A terminal | - | PowerShell on Windows, any shell on macOS or Linux |
| A text editor | - | Visual Studio Code is used in the videos; any editor works |

Tested against the versions in the table at the top of each stage's `README.md`.

## Install Docker

### Windows

Install Docker Desktop from docker.com. It needs WSL 2, which the installer
sets up for you. After installing:

1. Start Docker Desktop and wait until the whale icon in the system tray stops
   animating and the dashboard says **Running**. Commands fail with
   "the system cannot find the file specified" until it finishes starting.
2. Open a new PowerShell window. The installer adds Docker to `PATH`, and an
   already-open terminal will not have picked that up.

### macOS

Install Docker Desktop from docker.com. Choose the build that matches your
chip - Apple silicon or Intel. Start it and wait for **Running**.

### Linux

Install Docker Engine and the Compose plugin from your distribution's
repository or from docker.com. Then add yourself to the `docker` group so you
do not need `sudo` for every command:

```bash
sudo usermod -aG docker "$USER"
```

Log out and back in for that to take effect.

## Check the install

Run these four commands. All four must succeed before you start any stage.

```bash
docker version
```

```bash
docker compose version
```

```bash
docker run --rm hello-world
```

```bash
docker pull openbao/openbao:2.7.1
```

What you should see:

- `docker version` prints both a Client and a Server block. If the Server block
  is missing or it reports an error, the engine is not running yet.
- `docker compose version` prints `v2.x` or later. If the command is not found
  but `docker-compose` is, you have the old standalone v1 and the lab will not
  work; install the Compose plugin.
- `hello-world` prints a short message and exits. This proves the engine can
  pull an image and run a container.
- `docker pull` fetches the OpenBao image, which is the one the lab uses.
  Doing it now means the first `docker compose up` is fast rather than
  appearing to hang on a download.

## Optional, but worth having

**Visual Studio Code**, with these extensions:

| Extension | What it gives you |
|---|---|
| Docker | Browse containers, images and volumes; read logs without the CLI |
| HashiCorp HCL | Syntax highlighting for the `.hcl` node configs |
| YAML | Catches indentation mistakes in `docker-compose.yml` as you type |

The YAML extension earns its place. Compose files are whitespace-sensitive, and
an indentation error produces an error message that points at the wrong line.

**Git**, if you want to clone this repository rather than copy files by hand.

## Knowledge assumed

You do not need to know OpenBao or Vault. You should be comfortable with:

- Running commands in a terminal and reading the output
- What a container is, roughly: an isolated process with its own filesystem
- Editing a text file and saving it

Anything beyond that is explained where it comes up.

## What the labs do to your machine

So there are no surprises:

- Pull the `openbao/openbao` image, about 150 MB.
- Create a Docker network called `bao`.
- Create named Docker volumes for each node's data.
- Publish three ports on localhost: 8200, 8210 and 8220 by default. You can
  change these in `.env` if they clash with something you already run.

Nothing is installed outside Docker. To remove everything a stage created:

```bash
docker compose down -v
```

The `-v` also deletes the volumes, and with them the cluster's data and
everything you stored in it. Leave `-v` off to keep the data and start the same
cluster again later.

## Before you go further

Two things that are true of every stage:

- **TLS is off until Stage 8.** Until then, do not put the cluster on a network
  you do not control, and do not store anything in it you would mind seeing in
  plain text.
- **Stage 3 generates unseal keys and a root token.** They are the only way
  into the cluster, and nothing can recover them. Copy `gitignore.example` to
  `.gitignore` before you reach that point so you cannot commit them by
  accident.
