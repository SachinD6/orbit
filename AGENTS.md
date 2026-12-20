# AGENTS.md

Read `CONTRIBUTING.md` before the first edit. It carries the command list, repo map, and ship pipeline. This file carries only the rules that must hold on every run.

## Hard invariants

- Existing vaults stay readable. Format or schema changes ship with a migration and a test vector.
- `main` takes pull requests only. Done means `flutter analyze` clean, tests green, PR checks green.
- Widget keys and semantics labels are contracts. Change them only with their tests.
- Destructive actions confirm first. Waiting actions show busy state and ignore double taps.
- New strings land in English, Spanish, and Hindi in the same PR, followed by `flutter gen-l10n`.
- No secrets in git. No analytics or hosted backend without an ADR. Android backup stays off.

## Pointers (read when the branch fires)

- Visual, spacing, or motion work: read `docs/DESIGN_SYSTEM.md`, then `docs/UX_RESEARCH.md`.
- Release, version bump, or signing: read `docs/RELEASE.md` and follow its checklist in order.
- Storage format, crypto, or schema: read `docs/DATA_FORMAT.md` and the matching ADR in `docs/adr/`.
- Security posture or threat questions: read `SECURITY.md` and `THREAT_MODEL.md`.
- Anything about Telegram limits or terms risk: read `docs/adr/ADR-005-telegram-terms-risk.md`.
