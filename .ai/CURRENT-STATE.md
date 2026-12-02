# Current state

Working branch: main (explicitly approved for initial publication).
Baseline before publication: 577476998be3eb4e11a94b862cd773df0482d377.
Installer version 1.3; embedded core 1.1, wrapper and sudoers rule unchanged. Exact installer SHA256 is recorded in SHA256SUMS.
Manual deployment core and wrapper succeeded on one PBX. Local syntax checks passed for installer and embedded scripts. Fresh installer, scheduled renewal, rollback fault injection and full security audit remain pending. Preflight on an existing PBX detected two known sudoers drop-ins with incorrect permissions. v1.2 adds guarded repair and retains read-only check-only mode. Eight isolated regression tests with real visudo passed locally. Live v1.2 retest identified repairable sudoers modes but stopped before applying changes because the existing wrapper had one extra blank line at EOF. v1.3 accepts only extra LF bytes after the exact known wrapper. Bash syntax and all 18 isolated regression tests passed locally. Live v1.3 retest and full CI remain pending. Baseline for this change: cd6aec0640db638038bd231816291cee256b82c8. No production changes were executed.
