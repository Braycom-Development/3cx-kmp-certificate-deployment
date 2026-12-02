"""Test the production component matcher without touching installed files."""
import pathlib
import subprocess
import tempfile
import unittest

SCRIPT = pathlib.Path(__file__).resolve().parents[1] / 'setup-kmp-3cx.sh'


class ComponentMatches(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        base = pathlib.Path(self.tmp.name)
        self.wrapper = base / 'wrapper'
        self.main = base / 'main'
        self.rule = base / 'sudoers'
        self.expected = base / 'expected'
        source = SCRIPT.read_text()
        self.helper = source[source.index('component_matches() {'):source.index('# Only repair known,')]
        self.original = source.split("<<'KMP_WRAPPER_EOF'\n", 1)[1].split('\nKMP_WRAPPER_EOF\n', 1)[0].encode() + b'\n'
        self.expected.write_bytes(self.original)

    def matches(self, data, path=None):
        path = path or self.wrapper
        path.write_bytes(data)
        result = subprocess.run(['bash', '-c', 'set -euo pipefail\nWRAP=$1\n' + self.helper + '\ncomponent_matches "$2" "$3"', '_', str(self.wrapper), str(path), str(self.expected)], capture_output=True)
        self.assertEqual(path.read_bytes(), data)
        return result.returncode == 0

    def test_exact(self):
        self.assertTrue(self.matches(self.original))

    def test_one_extra_newline(self):
        self.assertTrue(self.matches(self.original + b'\n'))

    def test_many_extra_newlines(self):
        self.assertTrue(self.matches(self.original + b'\n' * 8))

    def test_internal_blank_line(self):
        self.assertFalse(self.matches(self.original.replace(b'\n', b'\n\n', 1)))

    def test_extra_command(self):
        self.assertFalse(self.matches(self.original + b'echo unexpected\n'))

    def test_trailing_spaces(self):
        self.assertFalse(self.matches(self.original + b' \n'))

    def test_nul(self):
        self.assertFalse(self.matches(self.original + b'\x00\n'))

    def test_missing_final_lf(self):
        self.assertFalse(self.matches(self.original[:-1]))

    def test_main_strict(self):
        self.assertTrue(self.matches(self.original, self.main))
        self.assertFalse(self.matches(self.original + b'\n', self.main))

    def test_sudoers_strict(self):
        self.assertTrue(self.matches(self.original, self.rule))
        self.assertFalse(self.matches(self.original + b'\n', self.rule))


if __name__ == '__main__':
    unittest.main(verbosity=2)
