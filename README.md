# 3CX KMP Certificate Deployment

Automated deployment of SSL/TLS certificates from ManageEngine Key Manager Plus to 3CX PBX on Debian. Developed by Braycom.

## Quick start

Download and review `setup-kmp-3cx.sh`, verify its SHA256 against `SHA256SUMS`, then run:

```bash
sudo bash setup-kmp-3cx.sh --check-only
sudo bash setup-kmp-3cx.sh
```

The installer creates a dedicated SSH account, installs a deployment script and wrapper, configures restricted sudo access and prompts for the PKCS12 password locally. It does not replace certificates or restart Nginx during setup.

If preflight returns `PREFLIGHT_REPAIR_REQUIRED` (exit 2), it detected repairable permissions on the known sudoers files. Normal setup corrects them to 0440 after validating ownership, file type and syntax; check-only never changes them. Other sudoers errors still block installation. Identical installed scripts are retained. Since v1.3, the known wrapper may also contain additional blank lines (LF bytes only) at EOF; its content is preserved. Since v1.4, the known sudoers rule may also contain completely empty lines; every other byte must match the canonical rule. The current main script must match exactly; v1.7 can migrate only the exact published v1.1 or v1.2 core identified by SHA256, backing it up before atomic replacement. Unknown scripts are rejected. A read-only check may return PREFLIGHT_UPGRADE_REQUIRED (exit 2).

Since v1.5 the dedicated account may also belong to the standard Debian users group (GID 100, verified by name). Other supplemental groups and UID/GID zero are rejected; memberships are never changed by setup. Review effective sudo rules and local filesystem access.

This version is Braycom-specific: it accepts single-level hostnames under braycom.com and expects the keystore filename braycom-wildcard. Both domain_cert_<FQDN>.pem / domain_key_<FQDN>.pem and <FQDN>-crt.pem / <FQDN>-key.pem are supported under the existing Instance1 directory. The naming scheme must match for both files. Do not change those assumptions without reviewing the implementation. Vendor-managed domains remain outside scope. Since v1.7, LF, CRLF and mixed line endings in the effective Nginx configuration are accepted; only the temporary dump is normalized.

## Key Manager Plus configuration

Use Linux deployment, SSH port 22, user kmp-deploy, destination /opt/kmp-certs/, PKCS keystore enabled, store filename braycom-wildcard (without extension). Disable certificate-only export, restart service and script execution for the initial transfer.

On the PBX, run as root:

```bash
/usr/local/sbin/kmp-deploy-3cx.sh --check < /etc/kmp-3cx/keystore.pass
```

After CHECK_OK, enable Execute Script, set executable path to /usr/local/sbin/kmp-deploy-3cx-kmp.sh, leave script arguments empty, and keep Restart Service disabled. Deploy during a maintenance window. Check the audit result and /var/log/kmp-deploy-3cx.log for EXEC_COMPLETE. Associate the correct HTTPS port with the destination for synchronization checks.

## Behavior

The deployment core detects the existing certificate and key paths and TLS listeners, validates the incoming certificate and key, backs up the original files, replaces the PEM pair preserving ownership and permissions, tests Nginx configuration, restarts Nginx and verifies the certificate actually served over TLS. On failure after replacement, it attempts rollback.

No edits to Nginx or 3CX configuration are intended.

## Status

Manual end-to-end deployment of the core and wrapper was validated on one 3CX installation. The standalone installer has not yet been tested end-to-end on a fresh PBX. Scheduled renewal and automatic deployment, password continuity across renewal, and induced-failure rollback still require validation. See SECURITY.md before production use.

[Installation guide](docs/user-guide/installation.md) | [Security](SECURITY.md) | [Functional backlog](docs/functional/FUNCTIONAL-BACKLOG.md)

MIT license.
