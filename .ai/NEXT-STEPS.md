# Next steps

1. Retest v1.6 on the existing test PBX: check-only reports repair required; normal setup corrects known modes, preserves the wrapper with extra LF at EOF and the known sudoers rule with blank lines, accepts the dedicated account with optional users (GID 100), and succeeds if other checks pass; rerun check-only. Verify the known-core upgrade and unchanged TLS fingerprint; test alternate PEM names on a non-production or authorized PBX, then check both PKCS and live deployment. Keep vendor-managed domains monitoring-only. Then test on a fresh non-production 3CX.
2. Audit privileged code paths and effective sudo policy; remove legacy password argument path.
3. Validate scheduled renewal, password continuity, post-deployment and notifications.
4. Test rollback under controlled failure.
5. Implement backup/log retention, skip identical certificates, and generic domain support.
6. Release only after review; never include private deployment details.
