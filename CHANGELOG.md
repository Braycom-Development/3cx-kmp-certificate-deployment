# Changelog

## 1.2.0 — 2026-12-02
- Detect and safely repair known sudoers drop-in permissions to 0440 during normal setup; retain read-only preflight with exit 2 for repairable conditions.
- Reject unexpected sudoers errors and unsafe files; preserve rule content and identical scripts.
- Eight isolated regression tests using real visudo passed locally; live PBX retest pending.
- Embedded deployment core and wrapper remain unchanged.

## 1.1.0 — 2026-12-02
- Standalone installer v1.1, embedding deployment core v1.1 and wrapper.
- Removed organization-specific notification email from setup output.
- Dynamic TLS listener detection; certificate/key validation, backup, restart, verification and rollback.
- No configuration edits or service restart at setup time.
- Manual deployment core validated on one PBX; fresh setup and automated renewal pending.
