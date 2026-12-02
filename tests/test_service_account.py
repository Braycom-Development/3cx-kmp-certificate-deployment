"""Test the production account validator with isolated mocked NSS responses."""
import os
import pathlib
import subprocess
import unittest

SCRIPT = pathlib.Path(__file__).resolve().parents[1] / 'setup-kmp-3cx.sh'


class ServiceAccount(unittest.TestCase):
    def setUp(self):
        source = SCRIPT.read_text()
        self.helper = source[source.index('validate_service_account() {'):source.index('# Only repair known,')]
        self.source = source

    def valid(self, **changes):
        env = dict(os.environ, TEST_UID='1000', TEST_GID='1000', TEST_PRIMARY='kmp-deploy', TEST_GROUPS='1000', TEST_ENTRY='users:x:100:', TEST_FAIL='')
        env.update(changes)
        prefix = '''set -euo pipefail
USER_NAME=kmp-deploy
id() {
    [[ $1 != "$TEST_FAIL" ]] || return 1
    case "$1" in
        -u) printf '%s\\n' "$TEST_UID";;
        -g) printf '%s\\n' "$TEST_GID";;
        -gn) printf '%s\\n' "$TEST_PRIMARY";;
        -G) printf '%s\\n' "$TEST_GROUPS";;
        *) return 1;;
    esac
}
getent() {
    [[ $TEST_FAIL != getent && $* == 'group 100' ]] || return 1
    printf '%s\\n' "$TEST_ENTRY"
}
'''
        result = subprocess.run(['bash', '-c', prefix + self.helper + '\nvalidate_service_account'], env=env, capture_output=True)
        return result.returncode == 0

    def test_primary_only(self):
        self.assertTrue(self.valid())

    def test_debian_users(self):
        self.assertTrue(self.valid(TEST_GROUPS='1000 100'))

    def test_group_order(self):
        self.assertTrue(self.valid(TEST_GROUPS='100 1000'))

    def test_root_uid(self):
        self.assertFalse(self.valid(TEST_UID='0'))

    def test_root_gid(self):
        self.assertFalse(self.valid(TEST_GID='0', TEST_GROUPS='0 100'))

    def test_wrong_primary(self):
        self.assertFalse(self.valid(TEST_PRIMARY='users'))

    def test_extra_groups(self):
        for group in ('0', '27', '999', '101'):
            with self.subTest(group=group):
                self.assertFalse(self.valid(TEST_GROUPS='1000 100 ' + group))

    def test_gid100_wrong_name(self):
        self.assertFalse(self.valid(TEST_GROUPS='1000 100', TEST_ENTRY='custom:x:100:'))

    def test_gid100_wrong_id(self):
        self.assertFalse(self.valid(TEST_GROUPS='1000 100', TEST_ENTRY='users:x:101:'))

    def test_missing_primary_membership(self):
        self.assertFalse(self.valid(TEST_GROUPS='100'))

    def test_invalid_id_output(self):
        for key, value in [('TEST_UID',''), ('TEST_GID','bad'), ('TEST_GROUPS','1000 *'), ('TEST_GROUPS','1000\n100')]:
            with self.subTest(key=key, value=value):
                self.assertFalse(self.valid(**{key:value}))

    def test_failed_lookup(self):
        for command in ('-u', '-g', '-gn', '-G', 'getent'):
            with self.subTest(command=command):
                self.assertFalse(self.valid(TEST_GROUPS='1000 100', TEST_FAIL=command))

    def test_validator_used_at_all_checkpoints(self):
        self.assertEqual(self.source.count('validate_service_account || fail'), 3)
        self.assertLess(self.source.index('validate_service_account || fail'), self.source.index('if [[ $mode == --check-only ]]; then'))
        self.assertLess(self.source.index('adduser --disabled-password'), self.source.index('Usuario creado con grupos'))
        self.assertLess(self.source.index('Usuario creado con grupos'), self.source.index('status=$(passwd -S'))


if __name__ == '__main__':
    unittest.main(verbosity=2)
