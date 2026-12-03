"""Exercise the shipped nginx capture, normalization and parsing together."""
import pathlib
import subprocess
import tempfile
import unittest

SOURCE = (pathlib.Path(__file__).resolve().parents[1] / 'setup-kmp-3cx.sh').read_text()
CORE = SOURCE.split("<<'KMP_MAIN_EOF'\n", 1)[1].split('\nKMP_MAIN_EOF\n', 1)[0]
SETUP = SOURCE.split("<<'KMP_MAIN_EOF'\n", 1)[0]
BASE = '/var/lib/3cxpbx/Bin/nginx/conf/Instance1'
DOMAIN = 'pbx-example.braycom.com'


def extract_function(text, name):
    start = text.index(name + '() {')
    return text[start:text.index('\n}', start) + 3]


class NginxLineEndings(unittest.TestCase):
    def run_fixture(self, style, endings, bad=False, nginx_failure=False):
        cert, key = ((f'{DOMAIN}-crt.pem', f'{DOMAIN}-key.pem') if style == 'suffix'
                     else (f'domain_cert_{DOMAIN}.pem', f'domain_key_{DOMAIN}.pem'))
        if bad:
            key = key.replace('.pem', '\r.pem')
        lines = ['server {', '    listen 5005 ssl http2;', '    listen [::]:5005 ssl http2;',
                 '    listen 5000;', f'    server_name {DOMAIN};',
                 f'    ssl_certificate {BASE}/{cert};',
                 f'    ssl_certificate_key "{BASE}/{key}";', '}']
        raw = ''.join(line + endings[i % len(endings)] for i, line in enumerate(lines)).encode()
        for script in (SETUP, CORE):
            with self.subTest(style=style, endings=endings, component='core' if script == CORE else 'setup'):
                with tempfile.TemporaryDirectory() as directory:
                    work = pathlib.Path(directory)
                    original = work / 'fixture.conf'
                    original.write_bytes(raw)
                    start = script.index('nginx -T > "$work/nginx.conf"')
                    capture = script[start:script.index('\n', script.index('LC_ALL=C sed -i', start))]
                    start = script.index('mapfile -t certs')
                    end = script.index('\n', script.index('fqdn=$(resolve_certificate_pair', start))
                    parse = script[start:end]
                    # The core declares its resolver inside this block; setup declares it earlier.
                    prefix = '' if 'resolve_certificate_pair() {' in parse else extract_function(script, 'resolve_certificate_pair')
                    program = '\n'.join(['set -euo pipefail', 'BASE=$1; work=$2; fixture=$3; rc=$4',
                        'fail() { echo "$*" >&2; exit 1; }',
                        'nginx() { cat "$fixture"; return "$rc"; }', prefix,
                        extract_function(script, 'discover_tls_endpoints'), capture, parse,
                        'printf "%s\\n" "$fqdn" "$cert" "$key"',
                        'discover_tls_endpoints "$work/nginx.conf"'])
                    result = subprocess.run(['bash', '-c', program, '_', BASE, directory, str(original), '1' if nginx_failure else '0'], capture_output=True, text=True)
                    self.assertEqual(original.read_bytes(), raw)
                    if bad or nginx_failure:
                        self.assertNotEqual(result.returncode, 0)
                    else:
                        self.assertEqual(result.returncode, 0, result.stderr)
                        self.assertEqual(result.stdout.splitlines(), [DOMAIN, f'{BASE}/{cert}', f'{BASE}/{key}', '127.0.0.1:5005', '[::1]:5005'])
                        self.assertNotIn(b'\r', (work / 'nginx.conf').read_bytes())

    def test_suffix_crlf(self):
        self.run_fixture('suffix', ['\r\n'])

    def test_prefix_crlf(self):
        self.run_fixture('prefix', ['\r\n'])

    def test_lf(self):
        for style in ('suffix', 'prefix'):
            self.run_fixture(style, ['\n'])

    def test_mixed(self):
        self.run_fixture('suffix', ['\n', '\r\n'])

    def test_internal_cr_rejected(self):
        self.run_fixture('suffix', ['\r\n'], bad=True)

    def test_nginx_failure_rejected(self):
        self.run_fixture('suffix', ['\r\n'], nginx_failure=True)


if __name__ == '__main__':
    unittest.main(verbosity=2)
