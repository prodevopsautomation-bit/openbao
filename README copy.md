# OpenBao Labs

Companion files for the OpenBao video series. Every stage has a folder here
containing the written walkthrough, the diagrams, and the exact files used on
screen, so you can build the same thing on your own machine.

Nothing here is a summary of the video. These are the working files, with each
setting explained, so you can read them on their own and still know why every
line is there.

## How to use this repository

1. Start with [prerequisites](prerequisites/README.md). It takes about fifteen
   minutes and it is the same for every stage.
2. Open the folder for the stage you are watching.
3. Read that folder's `README.md` first. It tells you what the stage builds and
   in what order to read the rest.
4. Copy the contents of the stage's `files/` directory into your own working
   directory and follow `05-lab-steps.md`.

Every stage folder follows the same layout, so once you know your way around
one, you know your way around all of them.

```
stage-NN-name/
  README.md              what this stage builds, and the reading order
  01..07-*.md            the written walkthrough, in order
  diagrams/              topology, file layout, ports, sequence
  files/                 the exact files from the video, ready to copy
```

## Stages

| Stage | Subject | Folder | Status |
|---|---|---|---|
| 1 | Why three nodes | - | not yet published |
| 2 | The Compose file and the node configs, line by line | [stage-02-compose-file](stage-02-compose-file/README.md) | published |
| 3 | First boot: init, unseal, quorum | - | not yet published |
| 4 | Storing secrets | - | not yet published |
| 5 | Who can read what: policies | - | not yet published |
| 6 | Failure drills | - | not yet published |
| 7 | Auto-unseal, and what it costs | - | not yet published |
| 8 | TLS on all three nodes, and config as code | - | not yet published |
| 9 | Dynamic secrets | - | not yet published |

The table is updated as each stage's folder is added. A stage marked "not yet
published" has no folder here yet.

Stage 2 is published first deliberately: it is the stage people most often skip,
and the one whose files get copied without being read.

## A note on versions

Every stage folder records the exact software versions it was built and tested
against, in its `README.md`. OpenBao is moving quickly, and a setting that
behaves one way on the version in the video may behave differently on a much
newer release. If something does not match, check that table first.

See [CHANGELOG.md](CHANGELOG.md) for what has changed in these files since
publication, and [MANIFEST.md](MANIFEST.md) for every file in the repository,
what it is for, and the tool versions it depends on.

## Scope and warnings

These labs run OpenBao in Docker on a single machine, for learning. They are
not a production deployment. Two things in particular are deliberately wrong
for production until the stage that fixes them:

- Stage 2 starts with TLS switched off. Stage 8 turns it on. Until then every
  request between you and the cluster is in the clear.
- The unseal keys produced in Stage 3 are written to a local file so the lab is
  repeatable. In production those shares are distributed to separate key
  holders and never stored together.

Each stage's `07-what-changes-later.md` names the debt it is carrying and the
stage that pays it off.

## Licence


