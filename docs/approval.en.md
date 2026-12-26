# Local approval popup

Before executing a tier-2 sensitive operation (see [security-model.en.md](security-model.en.md)), the local agent pops up a local window on the owner's screen to ask. This layer exists so that even if the relay chain misreads or oversteps, there is still one confirmation by the owner before anything actually runs locally.

[中文](approval.md)

## Behavior spec

1. **Popup content**: a one-line description of the operation, the concrete command/target, the initiator (which message `id` relayed it), and two buttons, "allow once" and "deny". There is no "always allow" — every sensitive operation is approved individually.
2. **Timeout means deny**: if the owner does nothing within the limit (60–120 seconds suggested, configurable), the operation is denied and not executed, and the reply states "approval timed out, not executed".
3. **Default focus on deny**: when the popup appears, keyboard focus sits on "deny", so an accidental Enter cannot let it through.
4. **Audit log**: every popup writes one log line (time, operation, initiating message `id`, decision: allowed-once / denied / timeout), appended to a local log file; the log stays on the local machine only — never in the shared folder, never in the repository.
5. **Does not replace system prompts**: when administrator rights are needed, the system UAC prompt still appears for the owner to click; the approval popup cannot and must not bypass UAC.
6. **Owner away means wait**: after a timeout denial, do not re-pop repeatedly to nudge; leave the item in the reply for the owner to decide on return.

## Reference implementation

The approval answerer in `core/` is one implementation of this spec (local GUI popup + timeout + audit log). If you rewrite it in another language/framework, keep the six behaviors above unchanged.

## Acceptance test

1. Have the local agent perform a harmless action that requires approval (e.g. create a test file in the workspace, declared as needing approval);
2. confirm the popup appears and clearly states the operation and its source;
3. click "allow once", confirm the action ran and the log has an `allowed-once` entry;
4. trigger it again, click nothing, wait for the timeout, confirm the action did not run and the log says `timeout`;
5. clean up the test file; keep the log.
