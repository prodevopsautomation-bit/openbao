# Stage 2 diagrams

[Back to Stage 2](../README.md)

Four diagrams. Each is referenced from the document that needs it, and each
stands alone if you arrive here first.

Every diagram is drawn twice: once as plain text, which renders anywhere
including a terminal, and once as a Mermaid block, which renders as a picture on
GitHub and in Visual Studio Code with a Mermaid extension installed. The two say
the same thing - read whichever your viewer handles.

| # | Diagram | Answers |
|---|---|---|
| 01 | [Cluster topology](01-cluster-topology.md) | What do these four files describe? Why three nodes and not two? |
| 02 | [File layout](02-file-layout.md) | Which file becomes which path inside a container? Why does the storage path matter? |
| 03 | [Ports and addresses](03-ports-and-addresses.md) | Which of the six address settings is which, and who reads each? |
| 04 | [Bootstrap order](04-bootstrap-order.md) | How do three identical nodes become one cluster? |

## Suggested order

If you are reading the stage straight through, the diagrams appear naturally at
the point each is needed.

If you are here to answer one question:

- **"What am I building?"** - start with 01.
- **"Why will my node not start?"** - 02, the ownership section.
- **"Why has my cluster not formed?"** - 03, bind versus advertise.
- **"What order do I do things in?"** - 04.

## A note on the text diagrams

They use only ASCII characters - `+ - | < > v ^` - so they survive copying into
a terminal, an issue, a chat message or a plain-text editor without turning into
question marks. No box-drawing characters and no emoji anywhere in this
repository.
