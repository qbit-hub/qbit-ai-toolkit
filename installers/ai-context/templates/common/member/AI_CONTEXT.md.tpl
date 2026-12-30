## Zero-touch lifecycle

Before substantive work, the agent runs the repository launcher and reads `.ai-bridge/context-runtime.md`. Windows uses `.ai/context/context.ps1 start`. Linux/macOS uses `bash .ai/context/context.sh start`. The launcher clones or safely refreshes the team's chosen context store into the ignored `.ai/context/cache/project-context` cache.

This tool runs independently of other toolkit installations and agent integrations. Optional Context links point to related records. Keep this repository's continuity separate when consulting them.

After a substantive validated milestone that changes durable continuity state, the agent creates `.ai-bridge/context-checkpoint.json` and runs the matching platform checkpoint launcher: `.ai/context/context.ps1 checkpoint` on Windows or `bash .ai/context/context.sh checkpoint` on Linux/macOS. Checkpoints are milestone-driven, not per-message.

The canonical context source is `{{CONTEXT_REMOTE}}` on branch `{{CONTEXT_BRANCH}}`.

## Authority and safety

AI context is coordination evidence, never implementation authority. Current source, tests, schemas/migrations, explicit contracts, and committed canonical decisions outrank stored context according to claim type. Preserve pre-existing uncommitted work, never store secrets or raw chat transcripts in context, and do not use destructive Git recovery to resolve context failures.
