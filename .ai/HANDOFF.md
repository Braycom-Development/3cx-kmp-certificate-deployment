# Handoff

Read README.md, SECURITY.md, docs/user-guide/installation.md, docs/functional/FUNCTIONAL-BACKLOG.md and .ai/CURRENT-STATE.md. The single setup script embeds the core and wrapper. Confirm branch and current HEAD before writing. Verify SHA256SUMS whenever changing installer contents. Tests must distinguish local syntax validation from live PBX validation.
Version 1.2 adds narrowly scoped permission repair. Run sudo python3 tests/test_sudoers_repair.py in an isolated Linux environment with visudo. Local tests passed; do not mark live validation complete until observed.
Version 1.3 allows only additional LF bytes at EOF of the known wrapper. Run python3 tests/test_component_matches.py; all 10 new tests and 8 sudoers tests passed locally. Use a commit-pinned download and checksum for the next live retest.
Version 1.4 accepts completely empty lines in the known KMP sudoers rule, preserving all installed content. Run sudo python3 -m unittest discover -s tests -v in an isolated environment with visudo. All 28 tests passed locally, including combined preflight and permission repair; live retest pending. Download by commit and verify matching SHA256SUMS.
