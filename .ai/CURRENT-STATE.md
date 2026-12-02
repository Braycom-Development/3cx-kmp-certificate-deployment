# Current state

Working branch: main (explicitly approved for initial publication).
Baseline before publication: 577476998be3eb4e11a94b862cd773df0482d377.
Installer version 1.2; embedded core 1.1 unchanged. Exact installer SHA256 is recorded in SHA256SUMS.
Manual deployment core and wrapper succeeded on one PBX. Local syntax checks passed for installer and embedded scripts. Fresh installer, scheduled renewal, rollback fault injection and full security audit remain pending. Preflight on an existing PBX detected two known sudoers drop-ins with incorrect permissions. v1.2 adds guarded repair and retains read-only check-only mode. Eight isolated regression tests with real visudo passed locally. Live retest and full CI remain pending. Baseline for this change: 8ee71e73e66e541fa280bf9a135825db8383ae99. No production changes were executed.
