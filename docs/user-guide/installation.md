# Installation and verification

## Prerequisites
3CX on Debian with Nginx and SSH running, OpenSSL, sudo and standard Linux utilities. One regular certificate/key pair in /var/lib/3cxpbx/Bin/nginx/conf/Instance1/ named either domain_cert_<FQDN>.pem and domain_key_<FQDN>.pem or, since v1.6, <FQDN>-crt.pem and <FQDN>-key.pem. Mixed schemes are rejected. This version accepts one label under braycom.com. Root access and an approved maintenance window are required.

## Setup
Review the script, verify SHA256, run sudo bash setup-kmp-3cx.sh --check-only, then run sudo bash setup-kmp-3cx.sh. Set a unique SSH service password and enter the current KMP PKCS12 password twice. Existing passwords are preserved; conflicting scripts are not overwritten except the explicitly recognized v1.1 or v1.2 core. SETUP_OK indicates local setup, not certificate deployment.

## Repairable sudoers permissions
With v1.2, check-only returns PREFLIGHT_REPAIR_REQUIRED (exit 2) if the only remaining issue is a known repairable mode. Run normal setup to correct the mode to 0440 on the known root-owned files, then verify with visudo -c and repeat check-only. No content changes to existing rules. Other sudoers errors or different installed scripts block setup. The installer retains identical scripts rather than reinstalling them. Since v1.3, the known wrapper is also retained if it differs only by additional LF bytes at EOF. Since v1.4, completely empty lines in the known KMP sudoers rule are also accepted; rule content is preserved. All other content differences still block setup except the known-core upgrade. No service restart occurs during setup.

## Service account groups
Since v1.5, kmp-deploy must have a nonzero UID and nonzero primary GID named kmp-deploy. The optional users group is accepted only at GID 100 with the expected name. Any other supplemental group or failed identity lookup blocks installation. Existing memberships are preserved. Check id kmp-deploy and sudo -l -U kmp-deploy, and review group-based filesystem access. Do not grant additional privileges to bypass validation.

## Known-core upgrade (v1.7)
Pause scheduled deployment during setup. Check-only may return PREFLIGHT_UPGRADE_REQUIRED (exit 2) for the exact v1.1 or v1.2 core; normal setup performs the upgrade after validation. The backup is under /var/backups/kmp-3cx/core-v1.1.*/kmp-deploy-3cx.sh or core-v1.2.*/kmp-deploy-3cx.sh. Unknown scripts are not overwritten. Check the live TLS fingerprint before and after setup, rerun check-only, and use --check with the transferred keystore before enabling post-deployment. If rollback of the script is needed, an authorized administrator must restore the reviewed backup while deployment is paused. Do not replace vendor-managed certificates.

## Nginx configuration line endings
Installer v1.7 and core v1.3 accept LF, CRLF or mixed line endings from nginx -T. Only the private temporary dump is normalized. Do not run dos2unix or edit Nginx files to resolve this issue. Both known PEM filename schemes are supported; mismatched paths are still rejected.

## Deployment
Follow the parameters in README.md. Transfer without post-deployment actions first; confirm the keystore exists under /opt/kmp-certs/. Run the main script with --check and the local password on stdin. Only after CHECK_OK enable the wrapper with no arguments. A deployment restarts Nginx; obtain authorization before proceeding.

## Verification
Review /var/log/kmp-deploy-3cx.log, the KMP audit and systemctl status nginx. Compare the serial and SHA256 fingerprint served using openssl s_client with the new certificate in KMP, using the actual local TLS port and FQDN. Check the backup directory /var/backups/kmp-3cx/.

## Troubleshooting
SSH authentication: verify connectivity and login from the management server. Empty staging: verify transfer and permissions. sudo rejection: inspect sudo policy and confirm KMP invokes the wrapper without arguments. Never grant unrestricted root shell permissions. PKCS12 failure: verify local password and certificate chain. TLS failure: inspect Nginx listeners and deployment logs. Do not edit Nginx configuration to bypass validation. Stop and escalate if rollback fails.

## Automation
Enable renewal and per-destination auto-deployment plus post-deployment actions in KMP. Test the scheduled cycle, password continuity and notifications before leaving unattended. Manual renewal is not proof of automatic deployment.
