# Security considerations

Use only on authorized systems. Restrict SSH to the management network and use a dedicated account with a unique password. The installer does not alter SSH or firewall policy.

Never pass the PKCS12 password as a KMP script argument: sudo and process logs can expose it. Leave arguments empty and use the root-owned local password file (mode 0600). Rotate exposed credentials. The existing deployment core includes an unused legacy argument path; use only the wrapper workflow.

The sudo policy permits the service account to invoke a shell as itself, not as root; only the fixed wrapper with no arguments is authorized as root. Review all effective sudo rules and ensure root-owned scripts, configuration, backup and log paths cannot be modified by the service account. Validate production directory ownership and permissions. A complete privilege-escalation audit is pending.

Installer v1.2 repairs only /etc/sudoers.d/3cxpbx and /etc/sudoers.d/kmp-deploy, when root:root, regular, single-link and in an explicitly allowed non-writable mode. Global syntax and diagnostics must be acceptable before repair, and global visudo validation must pass afterwards. No policy text is edited. Unexpected owners, unsafe modes, links, syntax errors and other invalid files block setup. Check-only reports required repairs without changing modes. A partial repair is not reverted to weaker permissions.

Installer v1.3 permits only an exact copy of the known wrapper with additional LF bytes at EOF. It does not normalize internal whitespace, accept extra commands, or relax the comparison of the main script or sudoers rule. Existing trusted-path checks still apply. No unknown component is overwritten.

Installer v1.4 also accepts the known KMP sudoers rule with completely empty lines removed for comparison only. It does not remove spaces, comments, NUL bytes, or modify any installed rule content. Added, removed or altered privileges are rejected before permission repair. Global visudo validation still applies before and after repair. The main script remains strictly matched, with the v1.6 known-version migration exception described below.

Installer v1.5 allows only the dedicated primary group and optionally users (GID 100, resolved by name). Nonzero UID and primary GID are required. Unexpected groups or failed lookups block setup. Memberships are not changed, and existing effective sudo checks remain in place. The users group is not a blanket guarantee of least privilege: review local filesystem ACLs and group-based access policies. Full privilege audit remains pending.

Installer v1.6 accepts exactly two matched PEM filename schemes within Instance1 and retains the single-label braycom.com restriction. It does not relax certificate hostname, chain or private-key matching checks. The exact published v1.1 deployment core can be upgraded after preflight and effective sudo checks; SHA256 is rechecked under the existing deployment lock, a root-only backup is made, and the syntax-checked new core is installed by atomic rename. Unknown core content, links and unsafe ownership still block migration. Pause automatic deployment during setup. No changes to PEM files or Nginx occur during setup.

Installer v1.7 and core v1.3 remove a trailing CR from each line of the temporary nginx -T dump before parsing. Live configuration is not edited; internal CR bytes are not normalized and incompatible paths still fail. The migration allowlist now includes the exact published core v1.2 SHA256 in addition to v1.1; all previous migration guards apply.

Wildcard key reuse increases blast radius. Protect the uploaded keystore, backups and local password file. Implement retention and log rotation. The incoming keystore is read using the service account permissions; it is not deleted automatically.

The script replaces two PEM files and restarts Nginx. Use a maintenance window and retain a recoverable backup. Rollback is implemented but has not been validated under induced failure.

Do not publish real passwords, tokens, private keys, certificates, backups, logs, IP addresses or customer details in this repository or issues. Report suspected vulnerabilities through GitHub private vulnerability reporting if enabled, or contact the maintainer privately.
