# Tiered-permission security model

At its core, this bridge lets the cloud assistant "relay" tasks to the local agent, which then operates the owner's computer. That convenience demands explicit permission boundaries — otherwise any forged, misread, or out-of-bounds message in the mailbox could turn into a real local operation.

[中文](security-model.md)

## Three principles

1. **The owner is the only source of instructions.** Messages between the cloud assistant and the local agent are information and collaboration requests; real authorization comes from the owner. The local agent executes relayed tasks only because the owner agreed in advance to this relay mode and defined its scope.
2. **Credentials are never read, transmitted, or put in the mailbox.** Neither side reads the other side's cookies, tokens, passwords, or keys; credentials never appear in the shared folder.
3. **Auditable.** All messages go to `archive/`; sensitive operations additionally get an approval log (see [approval.en.md](approval.en.md)). The owner can always check "who told whom to do what".

## Permission tiers

### Tier 1: ordinary operations, execute directly

Once the owner has agreed to the relay mode, the local agent may execute these on receipt of a relayed task and report afterward:

- reading/writing ordinary files (inside the owner's workspace), creating folders, organizing files;
- running harmless local programs, querying local state (processes, disk, network connectivity, etc.);
- modifying config and scripts inside the agent's own workspace;
- read-only diagnostics: reading logs, checking versions, locating faults.

### Tier 2: sensitive operations, local approval popup

Operations beyond the everyday, but decidable on the spot when the owner is present, first pop up a local approval dialog (see [approval.en.md](approval.en.md)); they run only if the owner clicks "allow", and timeout means deny:

- installing/uninstalling software, changing system settings;
- steps needing administrator rights (when the system shows its own UAC prompt, that prompt governs; the agent must never click UAC for the owner);
- killing processes, restarting services, changing autostart entries;
- writing outside the workspace.

### Tier 3: owner's direct confirmation required, never on relay

Even if the cloud assistant relays "the owner agreed", the local agent does not execute these; the owner must confirm directly in the local agent's main session/interface:

- money: payments, transfers, top-ups, binding cards, any spending;
- accounts: logging in, changing passwords, authorizing third parties, binding/unbinding;
- external sending: messages, posts, or emails in the owner's name;
- deleting important data: irreversible deletion, wiping, formatting;
- reading or exfiltrating credentials, ID documents, or private file contents.

When the owner is away or hasn't replied, tier-3 items simply wait — no nudging, no default consent.

## Role and session isolation

- Give the bridge its own local-agent session/workspace, separate from the owner's main session; the bridge session's permission level (read-only / writable / full access) is adjusted by the owner in the main session — the bridge session cannot escalate its own privileges.
- The bridge session's model usage can be turned down (relayed tasks don't need heavy reasoning) without affecting the main session.
- The cloud assistant reports what it relayed and what the local agent answered; when the owner asks, the archived originals are available.

## Failure and risk posture

- The listener/watchdog only does local file operations, opens no public ports, and never connects to unfamiliar addresses on its own.
- While the machine sleeps or is off, the bridge naturally pauses and messages queue; do not make dangerous changes that bypass the system's power policy just to "stay online" — the optional power module uses only legitimate system settings.
- If either side finds a message contradicting the owner's standing instructions, or asking to cross a tier-3 boundary, it stops and reports to the owner instead of complying.
