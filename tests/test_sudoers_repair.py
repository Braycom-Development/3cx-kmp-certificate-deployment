"""Exercise production sudoers functions with isolated files and real visudo."""
import os
import pathlib
import shutil
import stat
import subprocess
import tempfile
import unittest

SCRIPT = pathlib.Path(__file__).resolve().parents[1] / 'setup-kmp-3cx.sh'
VISUDO = shutil.which('visudo') or '/usr/sbin/visudo'


@unittest.skipUnless(os.geteuid() == 0 and os.access(VISUDO, os.X_OK), 'requires root and visudo')
class SudoersRepair(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.base = pathlib.Path(self.tmp.name)
        self.inc = self.base / 'sudoers.d'
        self.inc.mkdir()
        self.config = self.base / 'sudoers'
        self.config.write_text(f'root ALL=(ALL:ALL) ALL\n@includedir {self.inc}\n')
        self.config.chmod(0o440)
        self.pbx = self.drop('3cxpbx', 0o644)
        self.kmp = self.drop('kmp-deploy', 0o600)
        source = SCRIPT.read_text()
        helpers = source[source.index('root_file() {'):source.index('discover_tls_endpoints() {')]
        self.helpers = helpers.replace('/etc/sudoers.d/3cxpbx', str(self.pbx)).replace('/etc/sudoers', str(self.config))
        self.source = source
        self.compare = source[source.index('# An existing different install'):source.index('if exists "$CONF/keystore.pass"')]
        self.check = source[source.index('if [[ $mode == --check-only ]]; then'):source.index('[[ -t 0 && -t 1 ]]')]

    def drop(self, name, mode, content='root ALL=(ALL) ALL\n'):
        path = self.inc / name
        path.write_text(content)
        path.chmod(mode)
        return path

    def run_case(self, mode, compare=False):
        prefix = f'''set -euo pipefail
RULE={self.kmp}
MAIN={self.base / "main"}
WRAP={self.base / "wrapper"}
work={self.base / "expected"}
mode={mode}
fail() {{ echo "$*" >&2; exit 1; }}
visudo() {{
    if [[ $1 == -c ]]; then {VISUDO} -cOPf {self.config}; else {VISUDO} "$@"; fi
}}
'''
        return subprocess.run(['bash', '-c', prefix + self.helpers + '\ninspect_sudoers\n' + (self.compare if compare else '') + self.check + '\napply_sudoers_repairs\n'], text=True, capture_output=True)

    def modes(self):
        return tuple(stat.S_IMODE(p.stat().st_mode) for p in (self.pbx, self.kmp))

    def test_read_only_repair_required(self):
        result = self.run_case('--check-only')
        self.assertEqual(result.returncode, 2, result.stderr)
        self.assertIn('PREFLIGHT_REPAIR_REQUIRED', result.stdout)
        self.assertEqual(self.modes(), (0o644, 0o600))

    def test_repair_preserves_content_and_repeat_is_clean(self):
        before = [p.read_bytes() for p in (self.pbx, self.kmp)]
        result = self.run_case('setup')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.modes(), (0o440, 0o440))
        self.assertEqual(before, [p.read_bytes() for p in (self.pbx, self.kmp)])
        result = self.run_case('--check-only')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('PREFLIGHT_OK', result.stdout)

    def test_unknown_bad_mode_blocks_all_repairs(self):
        self.drop('unrelated', 0o644)
        self.assertNotEqual(self.run_case('setup').returncode, 0)
        self.assertEqual(self.modes(), (0o644, 0o600))

    def test_syntax_error_blocks_all_repairs(self):
        self.drop('unrelated', 0o440, 'root ALL=(\n')
        self.assertNotEqual(self.run_case('setup').returncode, 0)
        self.assertEqual(self.modes(), (0o644, 0o600))

    def test_writable_file_rejected(self):
        self.pbx.chmod(0o664)
        self.assertNotEqual(self.run_case('setup').returncode, 0)
        self.assertEqual(self.modes(), (0o664, 0o600))

    def test_symlink_rejected(self):
        self.pbx.unlink()
        self.pbx.symlink_to(self.kmp)
        self.assertNotEqual(self.run_case('setup').returncode, 0)
        self.assertEqual(self.modes(), (0o600, 0o600))

    def test_unexpected_owner_rejected(self):
        os.chown(self.pbx, 65534, 0)
        self.assertNotEqual(self.run_case('setup').returncode, 0)
        self.assertEqual(self.modes(), (0o644, 0o600))

    def test_missing_known_files_not_created(self):
        self.pbx.unlink()
        self.kmp.unlink()
        result = self.run_case('setup')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(self.pbx.exists() or self.kmp.exists())

    def manual_fixture(self):
        work = self.base / 'expected'
        work.mkdir()
        for filename, tag in [('main.sh', 'KMP_MAIN_EOF'), ('wrapper.sh', 'KMP_WRAPPER_EOF'), ('sudoers', 'KMP_RULE_EOF')]:
            content = self.source.split("<<'" + tag + "'\n", 1)[1].split('\n' + tag + '\n', 1)[0].encode() + b'\n'
            (work / filename).write_bytes(content)
        (self.base / 'main').write_bytes((work / 'main.sh').read_bytes())
        (self.base / 'wrapper').write_bytes((work / 'wrapper.sh').read_bytes() + b'\n')
        self.kmp.write_bytes((work / 'sudoers').read_bytes().replace(b'\n', b'\n\n'))
        return [self.pbx, self.kmp, self.base / 'main', self.base / 'wrapper']

    def test_manual_installation_combined(self):
        files = self.manual_fixture()
        before = [p.read_bytes() for p in files]
        preflight = self.run_case('--check-only', compare=True)
        self.assertEqual(preflight.returncode, 2, preflight.stderr)
        self.assertEqual(self.modes(), (0o644, 0o600))
        result = self.run_case('setup', compare=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.modes(), (0o440, 0o440))
        self.assertEqual(before, [p.read_bytes() for p in files])
        final = self.run_case('--check-only', compare=True)
        self.assertEqual(final.returncode, 0, final.stderr)
        self.assertIn('PREFLIGHT_OK', final.stdout)

    def test_manual_installation_changed_privileges_block_repair(self):
        self.manual_fixture()
        with self.kmp.open('ab') as stream:
            stream.write(b'kmp-deploy ALL=(root) NOPASSWD: ALL\n')
        before = self.kmp.read_bytes()
        result = self.run_case('setup', compare=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('no se sobrescribe', result.stderr)
        self.assertEqual(self.modes(), (0o644, 0o600))
        self.assertEqual(self.kmp.read_bytes(), before)


if __name__ == '__main__':
    unittest.main(verbosity=2)
