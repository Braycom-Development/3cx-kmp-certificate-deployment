# Handoff

Read README.md, SECURITY.md, docs/user-guide/installation.md, docs/functional/FUNCTIONAL-BACKLOG.md and .ai/CURRENT-STATE.md. The single setup script embeds the core and wrapper. Confirm branch and current HEAD before writing. Verify SHA256SUMS whenever changing installer contents. Tests must distinguish local syntax validation from live PBX validation.
Version 1.2 adds narrowly scoped permission repair. Run sudo python3 tests/test_sudoers_repair.py in an isolated Linux environment with visudo. Local tests passed; do not mark live validation complete until observed.
