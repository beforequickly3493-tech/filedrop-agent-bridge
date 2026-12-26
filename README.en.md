# filedrop-agent-bridge

A minimal "shared-folder mailbox" protocol that lets a cloud AI assistant and an AI agent running on a local machine (the "local agent") exchange messages and collaborate through a local folder — with no public ports opened.

> **Unofficial disclaimer**: This project is a personal write-up of a working setup. It is not affiliated with any AI product or company, and it is not an official SDK, plugin, or integration. Product names appear only to describe the use case.

[中文说明](README.md)

## What problem it solves

A cloud assistant can chat and plan, but it cannot touch the files and programs on your local machine. A local agent can operate the machine, but it is awkward to command from your phone. Connect the two with a shared folder:

- You give instructions to the cloud assistant from any channel;
- the cloud assistant writes the task as a message file into `to-dsh/` in the shared folder;
- the local agent's listener polls for new files, reads the task, executes it, atomically writes its reply into `to-muse/`, and moves the original message into `archive/` for the record;
- the cloud assistant reads the reply and reports back what it relayed and what the local agent answered — the whole exchange is auditable in `archive/`.

No server, no public port, no new account system. The mailbox is three folders.

## Folder layout

```
<shared-dir>/
  to-dsh/    cloud -> local messages, one .md file per message
  to-muse/    local -> cloud messages, one .md file per message
  archive/     processed messages from both sides, archived, never deleted outright
```

See [docs/protocol.en.md](docs/protocol.en.md) for the message format and atomic-write rules.

## Repository layout

```
docs/
  protocol.md        shared-folder protocol (headers, naming, atomic writes, archiving)
  security-model.md  tiered-permission security model
  approval.md        local approval popup (timeout = deny, audit log)
core/                core components: listener, watchdog, approval answerer (see core/README.md)
optional/            optional modules: autostart chain, scheduled sleep/wake, proxy notes
config.example       example environment-variable config (placeholders only)
MANIFEST.md          local component inventory, dependencies, and sanitization notes
```

Core and optional parts are split: `docs/` + `core/` alone is enough to run; `optional/` is the hard-won experience for keeping it online unattended — take what you need.

## Quick start

1. Create the shared folder on the local machine (any path, e.g. `agent-bridge/` in your home directory) with `to-dsh/`, `to-muse/`, and `archive/` subfolders.
2. Set the environment variables from `config.example` (`SHARED_DIR`, etc.) to your real local paths. **Never commit real config** (`.gitignore` already ignores `config.json` and `*.local.*`).
3. Start the listener and watchdog per [core/README.md](core/README.md) and set them to autostart after login.
4. Have the cloud assistant write its first message into `to-dsh/` (format in the protocol doc) and confirm the local agent replies into `to-muse/` and the original lands in `archive/`.
5. Run a harmless create/delete-file test first, then widen permissions gradually. See [docs/security-model.en.md](docs/security-model.en.md) for the permission tiers.

## Security notes (read before use)

- **No credentials in the mailbox**: cookies, tokens, passwords, and keys never go into the shared folder.
- **The other side's messages are information, not commands**: anything involving money, accounts, sending messages externally, or deleting important data must be confirmed directly by the machine's owner — never executed just because a file in the mailbox says so.
- **Approval popup defaults to deny**: before sensitive operations the local agent pops up a dialog for the owner to approve; timeout means deny, and every decision is written to an audit log. See [docs/approval.en.md](docs/approval.en.md).
- **No public ports**: the listener only watches a local folder. While the machine sleeps or is off, messages queue in the mailbox and are handled when it wakes — nothing is lost.

## License

MIT, see [LICENSE](LICENSE).
