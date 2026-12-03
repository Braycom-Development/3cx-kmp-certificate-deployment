# Changelog

## 1.7.0 — 2026-12-03
- Normalize CRLF on the private temporary Nginx configuration dump in installer v1.7 and core v1.3; accept LF and mixed endings without editing live configuration.
- Recognize exact published core v1.1 and v1.2 hashes for protected backup and migration.
- All 23 local certificate-format, migration and Nginx extraction tests passed; Bash syntax and embedded sudoers syntax passed. Wrapper and sudoers rule unchanged. Previous CI failed at sudoers repair tests; complete regression, CI investigation and live retest pending.

## 1.6.0 — 2026-12-03
- Installer v1.6 and core v1.2 support both known PEM naming schemes in Instance1. Keep the existing Braycom domain and PKCS filename restrictions.
- Upgrade only the exact published v1.1 core; check-only reports upgrade required. Lock, backup and atomic replacement preserve the existing wrapper, rules and credentials. No certificate replacement or restart during setup.
- Fifteen new isolated tests passed locally, including both resolver copies, mismatched pairs, domain/path restrictions, core migration, backup and lock contention. Bash syntax passed for installer and embedded scripts. Wrapper and rule are byte-for-byte unchanged. Previous regression suite rerun and live tests pending.

## 1.5.0 — 2026-12-02
- Allow the optional Debian users group (GID 100 and matching name) for the dedicated service account; reject other supplemental groups and UID/GID zero.
- Validate existing and newly created accounts before configuring credentials and again before installing files. Never change group membership.
- All 41 local tests passed: 18 component, 10 sudoers repair and 13 account validator tests (mocked NSS). Bash syntax passed; embedded scripts and policy unchanged. Live retest pending.

## 1.4.0 — 2026-12-02
- Accept completely empty lines in the existing known KMP sudoers rule without changing its content.
- Keep strict matching of all remaining rule bytes and reject added, removed or modified privileges.
- Combined regression reproduces manual setup: extra LF in wrapper, blank lines in sudoers and two incorrect file modes. Read-only preflight, repair and repeat preflight pass in isolated fixtures using real visudo.
- All 28 local regression tests pass; installer and embedded script Bash syntax pass. Embedded deployment core, wrapper and rule are unchanged. Live retest pending.

## 1.3.0 — 2026-12-02
- Retain the existing wrapper when the only difference is additional LF bytes at EOF.
- Keep exact matching for the main script and sudoers rule, including at the second check before installation.
- All 18 local regression tests passed (8 sudoers and 10 component matching); live retest pending.
- Embedded deployment core, wrapper and sudoers rule are byte-for-byte unchanged.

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
