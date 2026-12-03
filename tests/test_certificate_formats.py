"""Exercise the exact shipped pair resolver and guarded upgrade on isolated files."""
import hashlib
import os
import pathlib
import stat
import subprocess
import tempfile
import unittest

SCRIPT = pathlib.Path(__file__).resolve().parents[1] / 'setup-kmp-3cx.sh'
SOURCE = SCRIPT.read_text()
BASE = '/var/lib/3cxpbx/Bin/nginx/conf/Instance1'
DOMAIN = 'pbx-example.braycom.com'
OLD_HASH = 'ec630862ea66de8ed2ca669e7a98f9058cc3dde6b626b340c735d2f96347aa13'


def embedded(tag):
    return SOURCE.split("<<'" + tag + "'\n", 1)[1].split('\n' + tag + '\n', 1)[0] + '\n'


def resolver(text):
    start = text.index('resolve_certificate_pair() {')
    return text[start:text.index('\n}', start) + 3]


CORE = embedded('KMP_MAIN_EOF')
RESOLVER = resolver(SOURCE)
NORMALIZE = next(line for line in CORE.splitlines() if line.startswith('LC_ALL=C sed -i'))
PREVIOUS_CORE = CORE.replace(NORMALIZE + '\n', '').replace('KMP 3CX deployment v1.3.', 'KMP 3CX deployment v1.2.')
OLD_CORE = PREVIOUS_CORE.replace('# Accept only the two known 3CX PEM naming schemes inside Instance1.\n' + RESOLVER, '', 1).replace('KMP 3CX deployment v1.2.', 'KMP 3CX deployment v1.1.').replace('fqdn=$(resolve_certificate_pair "$cert" "$key") || fail \'Certificado, clave o FQDN no compatible con los formatos 3CX admitidos.\'', r"""[[ $cert == "$BASE/"domain_cert_*.pem ]] || fail 'Unexpected certificate path'
fqdn=${cert#"$BASE/domain_cert_"}; fqdn=${fqdn%.pem}
[[ $fqdn =~ ^[A-Za-z0-9-]+\.braycom\.com$ && $key == "$BASE/domain_key_$fqdn.pem" ]] || fail 'Unexpected FQDN or key path'""")


class CertificateFormats(unittest.TestCase):
    def run_pair(self, cert, key):
        for helper in (RESOLVER, resolver(CORE)):
            yield subprocess.run(['bash', '-c', 'set -euo pipefail\nBASE=$1\n' + helper + '\nresolve_certificate_pair "$2" "$3"', '_', BASE, cert, key], capture_output=True, text=True)

    def valid(self, cert, key, domain=DOMAIN):
        for result in self.run_pair(cert, key):
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(result.stdout.strip(), domain)

    def invalid(self, cert, key):
        for result in self.run_pair(cert, key):
            self.assertNotEqual(result.returncode, 0)

    def test_original_format(self):
        self.valid(f'{BASE}/domain_cert_{DOMAIN}.pem', f'{BASE}/domain_key_{DOMAIN}.pem')

    def test_alternate_format(self):
        self.valid(f'{BASE}/{DOMAIN}-crt.pem', f'{BASE}/{DOMAIN}-key.pem')

    def test_wrong_key_or_mixed_scheme(self):
        self.invalid(f'{BASE}/{DOMAIN}-crt.pem', f'{BASE}/domain_key_{DOMAIN}.pem')
        self.invalid(f'{BASE}/{DOMAIN}-crt.pem', f'{BASE}/other.braycom.com-key.pem')

    def test_managed_3cx_domain_excluded(self):
        self.invalid(f'{BASE}/domain_cert_pbx.3cx.lat.pem', f'{BASE}/domain_key_pbx.3cx.lat.pem')

    def test_outside_base_or_traversal(self):
        for base in ('/tmp', BASE + '/../Instance1', BASE + '/child'):
            self.invalid(f'{base}/{DOMAIN}-crt.pem', f'{base}/{DOMAIN}-key.pem')
        self.invalid(f'{BASE}/{DOMAIN}-crt.pem', f'/tmp/{DOMAIN}-key.pem')

    def test_bad_dns_labels(self):
        for label in ('-pbx', 'pbx-', 'pbx_1', 'a'*64, '*.test', 'a.b'):
            d = label + '.braycom.com'
            self.invalid(f'{BASE}/{d}-crt.pem', f'{BASE}/{d}-key.pem')

    def test_resolvers_identical(self):
        self.assertEqual(RESOLVER, resolver(CORE))
        self.assertEqual(SOURCE.count('fqdn=$(resolve_certificate_pair'), 2)

    def test_legacy_fixture_matches_published_hash(self):
        self.assertEqual(hashlib.sha256(OLD_CORE.encode()).hexdigest(), OLD_HASH)

    def test_previous_fixture_matches_published_hash(self):
        self.assertEqual(hashlib.sha256(PREVIOUS_CORE.encode()).hexdigest(), 'f309dffbb1fee8584c29c0300af17d8350e38a432655aee2719541097ad4ddbd')

    def test_tls_and_metadata_checks_unchanged(self):
        for line in ('openssl verify -CAfile', 'chown --reference="$cert"', 'chown --reference="$key"', 'cp -a -- "$cert"', 'cp -a -- "$key"'):
            self.assertIn(line, CORE)


@unittest.skipUnless(os.geteuid() == 0, 'requires root for isolated ownership checks')
class Upgrade(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(dir='/root')
        self.addCleanup(self.tmp.cleanup)
        self.base = pathlib.Path(self.tmp.name)
        self.main = self.base / 'core.sh'
        self.back = self.base / 'backup'
        self.back.mkdir(mode=0o700)
        self.new = self.base / 'new.sh'
        self.main.write_text(OLD_CORE)
        self.main.chmod(0o755)
        self.new.write_text(CORE)
        self.helpers = SOURCE[SOURCE.index('root_dir() {'):SOURCE.index('# The known wrapper')] + SOURCE[SOURCE.index('legacy_core_matches() {'):SOURCE.index('# An existing different install')]

    def run_upgrade(self, command='upgrade_legacy_core "$3"'):
        return subprocess.run(['bash', '-c', 'set -euo pipefail\numask 077\nMAIN=$1\nBACK=$2\nfail() { echo "$*" >&2; exit 1; }\n' + self.helpers + '\n' + command, '_', str(self.main), str(self.back), str(self.new)], capture_output=True, text=True)

    def test_upgrade_backup_and_mode(self):
        result = self.run_upgrade()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.main.read_text(), CORE)
        self.assertEqual(stat.S_IMODE(self.main.stat().st_mode), 0o755)
        backups = list(self.back.glob('core-v1.1.*/kmp-deploy-3cx.sh'))
        self.assertEqual(len(backups), 1)
        self.assertEqual(backups[0].read_text(), OLD_CORE)
        self.assertEqual(stat.S_IMODE(backups[0].parent.stat().st_mode), 0o700)
        self.assertNotEqual(self.run_upgrade().returncode, 0)
        self.assertEqual(len(list(self.back.glob('core-v1.1.*'))), 1)

    def test_upgrade_v12(self):
        self.main.write_text(PREVIOUS_CORE)
        result = self.run_upgrade()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.main.read_text(), CORE)
        backups = list(self.back.glob('core-v1.2.*/kmp-deploy-3cx.sh'))
        self.assertEqual(len(backups), 1)
        self.assertEqual(backups[0].read_text(), PREVIOUS_CORE)

    def test_unknown_core_not_overwritten(self):
        self.main.write_text(OLD_CORE + '# local change\n')
        before = self.main.read_bytes()
        self.assertNotEqual(self.run_upgrade().returncode, 0)
        self.assertEqual(self.main.read_bytes(), before)
        self.assertFalse(list(self.back.glob('core-v1.1.*')))

    def test_lock_prevents_upgrade(self):
        import fcntl
        with (self.back / '.lock').open('w') as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            self.assertNotEqual(self.run_upgrade().returncode, 0)
        self.assertEqual(self.main.read_text(), OLD_CORE)
        self.assertFalse(list(self.back.glob('core-v1.1.*')))

    def test_bad_new_script_retains_old(self):
        self.new.write_text('if then\n')
        self.assertNotEqual(self.run_upgrade().returncode, 0)
        self.assertEqual(self.main.read_text(), OLD_CORE)
        self.assertFalse(list(self.base.glob('.kmp-core.*')))

    def test_symlink_rejected(self):
        self.main.unlink()
        self.main.symlink_to(self.new)
        self.assertNotEqual(self.run_upgrade().returncode, 0)
        self.assertTrue(self.main.is_symlink())

    def test_preflight_hash_only(self):
        self.assertEqual(self.run_upgrade('legacy_core_matches "$MAIN"').returncode, 0)
        self.assertEqual(self.main.read_text(), OLD_CORE)
        self.assertFalse(list(self.back.iterdir()))


if __name__ == '__main__':
    unittest.main(verbosity=2)
