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
        self.check = source[source.index('if [[ $mode == --check-only ]]; then'):source.index('[[ -t 0 && -t 1 ]]')]

    def drop(self, name, mode, content='root ALL=(ALL) ALL\n'):
        path = self.inc / name
        path.write_text(content)
        path.chmod(mode)
        return path

    def run_case(self, mode):
        prefix = f'''set -euo pipefail
RULE={self.kmp}
mode={mode}
fail() {{ echo "$*" >&2; exit 1; }}
visudo() {{
    if [[ $1 == -c ]]; then {VISUDO} -cOPf {self.config}; else {VISUDO} "$@"; fi
}}
'''
        return subprocess.run(['bash', '-c', prefix + self.helpers + '\ninspect_sudoers\n' + self.check + '\napply_sudoers_repairs\n'], text=True, capture_output=True)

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


if __name__ == '__main__':
    unittest.main(verbosity=2)
