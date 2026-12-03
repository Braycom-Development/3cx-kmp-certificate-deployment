# Functional backlog

| ID | Capability | Status | Acceptance |
|---|---|---|---|
| KMP-001 | Dedicated SSH account and restricted sudo | Implemented | Fresh setup and negative privilege tests pass |
| KMP-002 | PKCS12 transfer and protected local password | Validated on one PBX via manual setup | KMP can transfer and wrapper reads password without argv |
| KMP-003 | Dynamic FQDN and TLS listeners | Validated on one PBX | Detect actual certificate pair and HTTPS endpoint |
| KMP-004 | Certificate chain, hostname, lifetime and key checks | Validated on one PBX | Reject invalid inputs before replacement |
| KMP-005 | Backup, PEM replacement and Nginx restart | Validated on one PBX | Preserve names, owners and modes; verify served certificate |
| KMP-006 | Rollback | Implemented, unvalidated | Restore previous pair and verify TLS after induced failure |
| KMP-007 | Persistent logging | Validated on one PBX | EXEC_COMPLETE recorded without secrets |
| KMP-008 | Standalone setup and preflight | Implemented, syntax checked | Fresh Debian/3CX setup completes without restart |
| KMP-009 | Scheduled renewal and auto-deployment | Pending validation | New certificate and key served automatically; notifications received |
| KMP-010 | Public generic domain support | Planned | Remove organization-specific domain and filename constraints |
| KMP-011 | Retention, idempotent deploy and hardening | Planned | Bounded backups/logs, skip identical certificates, full privilege audit |
| KMP-012 | Safe sudoers permission repair and repeatable setup | Implemented; eight isolated tests passed; live retest pending | Check-only does not write; normal setup repairs only known safe files to 0440; reject unrelated errors; retain identical scripts |
| KMP-013 | Compatibility with known wrapper trailing blank lines | Implemented; local tests passed; wrapper matching validated during live v1.3 preflight | Accept exact wrapper plus LF bytes only; retain existing content; reject other changes and maintain strict main-script matching; sudoers empty-line compatibility tracked separately |
| KMP-014 | Compatibility with known sudoers empty lines | Implemented; matching validated during live v1.4 preflight | Accept only completely empty lines in the known rule, preserve content, reject privilege changes before repair; combined manual-installation regression passes |
| KMP-015 | Debian service account group compatibility | Implemented; 13 mocked NSS tests passed; live retest pending | Accept dedicated primary group plus optional users GID 100; reject other supplemental groups, UID/GID zero, lookup failures; preserve memberships and sudo checks |
| KMP-016 | Alternate PEM naming scheme | Implemented; isolated tests passed; live retest pending | Both setup and core detect matched FQDN-crt.pem / FQDN-key.pem as well as domain_cert/domain_key in Instance1; reject mismatched names, paths and domains; retain metadata and TLS checks |
| KMP-017 | Safe known-core migration | Implemented; isolated tests passed; live retest pending | Recognize exact v1.1 and v1.2 SHA256, check-only reports upgrade required, preserve old core backup, lock and atomic replacement; reject unknown content; no certificate replacement or service restart |
| KMP-018 | LF/CRLF Nginx configuration extraction | Implemented; six local extraction tests passed; live retest pending | Normalize trailing CR only on temporary dump in setup and core; both PEM schemes and TLS ports parsed; original configuration unchanged; reject internal CR and failed nginx -T |
