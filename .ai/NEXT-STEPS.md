# Next steps

1. Test installer on a fresh non-production 3CX.
2. Audit privileged code paths and effective sudo policy; remove legacy password argument path.
3. Validate scheduled renewal, password continuity, post-deployment and notifications.
4. Test rollback under controlled failure.
5. Implement backup/log retention, skip identical certificates, and generic domain support.
6. Release only after review; never include private deployment details.
