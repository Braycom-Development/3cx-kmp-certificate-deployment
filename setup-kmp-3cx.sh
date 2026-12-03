#!/bin/bash
# Braycom | setup-kmp-3cx.sh v1.7 | 2026-12-03
# Standalone installer for new 3CX Debian servers. No certificate installation
# or nginx restart at setup time. Embedded deployment core: v1.3.
# Usage: sudo bash setup-kmp-3cx.sh [--check-only]
set -euo pipefail
set +x
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
unset BASH_ENV ENV OPENSSL_CONF OPENSSL_MODULES
USER_NAME=kmp-deploy
BASE=/var/lib/3cxpbx/Bin/nginx/conf/Instance1
STAGE=/opt/kmp-certs
CONF=/etc/kmp-3cx
BACK=/var/backups/kmp-3cx
MAIN=/usr/local/sbin/kmp-deploy-3cx.sh
WRAP=/usr/local/sbin/kmp-deploy-3cx-kmp.sh
RULE=/etc/sudoers.d/kmp-deploy
LOG=/var/log/kmp-deploy-3cx.log
fail() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
info() { printf '\n== %s ==\n' "$*"; }
[[ $EUID == 0 ]] || fail 'Ejecutar como root (sudo bash setup-kmp-3cx.sh).'
[[ $# == 0 || ( $# == 1 && $1 == --check-only ) ]] || fail 'Uso: setup-kmp-3cx.sh [--check-only]'
mode=${1:-setup}
for cmd in nginx openssl sudo visudo runuser adduser passwd getent id stat install mktemp awk grep sort cmp head tail tr wc sed timeout flock systemctl sha256sum chmod chown mv cp rm dirname date cat; do
    command -v "$cmd" >/dev/null || fail "Falta dependencia: $cmd (instalarla por el procedimiento autorizado)."
done
[[ -x /etc/init.d/nginx && -r /etc/ssl/certs/ca-certificates.crt ]] || fail 'Falta init script de nginx o CA del sistema.'
[[ -d $BASE ]] || fail 'No existe el directorio de certificados 3CX.'
[[ -x /usr/bin/sh && -x /usr/bin/sudo && -x /bin/bash ]] || fail 'No se encuentran los ejecutables esperados.'
work=$(mktemp -d /var/tmp/kmp-setup.XXXXXXXX)
rule_added=0
complete=0
cleanup() {
    local rc=$?
    trap - EXIT
    set +e
    if (( rule_added && ! complete )); then
        rm -f -- "$RULE"
        printf 'Regla sudoers nueva retirada por error de instalacion.\n' >&2
    fi
    rm -rf -- "$work"
    if (( rc != 0 )); then printf 'Instalacion no completada. Revisar el estado y repetir; no se reinicio nginx.\n' >&2; fi
    exit "$rc"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
# Refuse symlinks and paths writable by users other than root.
root_dir() {
    local p=$1 m
    while [[ $p != / ]]; do
        [[ -d $p && ! -L $p && $(stat -c %u -- "$p") == 0 ]] || fail "Directorio no confiable: $p"
        m=$(stat -c %a -- "$p")
        (( (8#$m & 0022) == 0 )) || fail "Directorio modificable por grupo/otros: $p"
        p=$(dirname -- "$p")
    done
}
root_file() {
    local p=$1 m
    [[ -f $p && ! -L $p && $(stat -c %u -- "$p") == 0 && $(stat -c %h -- "$p") == 1 ]] || fail "Archivo no confiable: $p"
    m=$(stat -c %a -- "$p")
    (( (8#$m & 0022) == 0 )) || fail "Archivo modificable por grupo/otros: $p"
}
exists() { [[ -e $1 || -L $1 ]]; }

# The known wrapper may have extra LF bytes at EOF; the known sudoers rule
# may contain completely empty lines. All other bytes must match exactly.
component_matches() {
    local actual=$1 expected=$2 base size remaining
    if cmp -s -- "$actual" "$expected"; then return 0; fi
    if [[ $actual == "$RULE" ]]; then
        LC_ALL=C sed '/^$/d' -- "$actual" | cmp -s -- "$expected" -
        return $?
    fi
    [[ $actual == "$WRAP" ]] || return 1
    base=$(stat -c %s -- "$expected") || return 1
    size=$(stat -c %s -- "$actual") || return 1
    (( size > base )) || return 1
    cmp -s -- "$expected" <(head -c "$base" -- "$actual") || return 1
    remaining=$(tail -c "+$((base+1))" -- "$actual" | LC_ALL=C tr -d '\n' | wc -c) || return 1
    [[ $remaining -eq 0 ]]
}

# Allow the dedicated primary group and only Debian's optional users (GID 100).
# Never add or remove group memberships. Check numeric IDs as well as names.
validate_service_account() {
    local uid gid primary groups group entry name marker resolved members seen=0
    local -a gids
    uid=$(id -u "$USER_NAME") || return 1
    gid=$(id -g "$USER_NAME") || return 1
    primary=$(id -gn "$USER_NAME") || return 1
    [[ $uid =~ ^[1-9][0-9]*$ && $gid =~ ^[1-9][0-9]*$ && $primary == "$USER_NAME" ]] || return 1
    groups=$(id -G "$USER_NAME") || return 1
    [[ $groups =~ ^[0-9]+(\ [0-9]+)*$ ]] || return 1
    read -r -a gids <<< "$groups"
    for group in "${gids[@]}"; do
        if [[ $group == "$gid" ]]; then
            seen=1
        elif [[ $group == 100 ]]; then
            entry=$(getent group 100) || return 1
            [[ $entry != *$'\n'* ]] || return 1
            IFS=: read -r name marker resolved members <<< "$entry"
            [[ $name == users && $resolved == 100 ]] || return 1
        else
            return 1
        fi
    done
    (( seen == 1 ))
}

# Only repair known, root-owned, non-writable sudoers drop-ins. Never edit policy.
inspect_sudoers() {
    local f m report line matched
    repair_sudoers=()
    for f in /etc/sudoers.d/3cxpbx "$RULE"; do
        exists "$f" || continue
        root_file "$f"
        [[ $(stat -c %g -- "$f") == 0 ]] || fail "Grupo sudoers inesperado: $f"
        m=$(stat -c %a -- "$f")
        case "$m" in
            440) ;;
            400|444|600|640|644) repair_sudoers+=("$f") ;;
            *) fail "Modo sudoers no apto para autocorreccion: $f ($m)" ;;
        esac
    done
    if report=$(LC_ALL=C visudo -c 2>&1); then
        return 0
    fi
    printf '%s\n' "$report" >&2
    (( ${#repair_sudoers[@]} )) || fail 'Configuracion sudoers existente invalida.'
    # Accept only the specific permission diagnostics; reject every other error.
    while IFS= read -r line; do
        [[ $line == *': parsed OK' || -z $line ]] && continue
        matched=0
        for f in "${repair_sudoers[@]}"; do
            if [[ $line == "$f: bad permissions, should be mode 0440" ]]; then
                matched=1
                break
            fi
        done
        (( matched )) || fail 'Error sudoers no corregible automaticamente.'
    done <<< "$report"
    # Explicit -f checks syntax without imposing default owner/mode checks.
    LC_ALL=C visudo -cf /etc/sudoers >/dev/null || fail 'Error de sintaxis sudoers; no se modifican permisos.'
    for f in "${repair_sudoers[@]}"; do
        printf 'AVISO: permiso corregible a 0440: %s\n' "$f"
    done
}
apply_sudoers_repairs() {
    local f
    for f in "${repair_sudoers[@]}"; do
        root_file "$f"
        [[ $(stat -c %g -- "$f") == 0 ]] || fail "Grupo sudoers inesperado: $f"
        chmod 0440 -- "$f"
        printf 'Permisos corregidos a 0440: %s\n' "$f"
    done
    LC_ALL=C visudo -c >/dev/null || fail 'Configuracion sudoers invalida despues de corregir permisos.'
}

# Accept only the two known 3CX PEM naming schemes inside Instance1.
resolve_certificate_pair() {
    local cert_path=$1 key_path=$2 name expected_key
    case "$cert_path" in
        "$BASE/"domain_cert_*.pem)
            name=${cert_path#"$BASE/domain_cert_"}; name=${name%.pem}
            expected_key="$BASE/domain_key_$name.pem" ;;
        "$BASE/"*-crt.pem)
            name=${cert_path#"$BASE/"}; name=${name%-crt.pem}
            expected_key="$BASE/$name-key.pem" ;;
        *) return 1 ;;
    esac
    [[ $name =~ ^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?\.braycom\.com$ && $key_path == "$expected_key" ]] || return 1
    printf '%s\n' "$name"
}

discover_tls_endpoints() {
  awk '
    { sub(/#.*/, "") }
    { buf = buf " " $0 }
    {
      while (match(buf, /[;{}]/)) {
        directive = substr(buf, 1, RSTART-1)
        delimiter = substr(buf, RSTART, 1)
        buf = substr(buf, RSTART+1)
        if (delimiter != ";") continue
        sub(/^[[:space:]]+/, "", directive)
        n = split(directive, a, /[[:space:]]+/)
        if (a[1] != "listen") continue
        tls = 0; udp = 0
        for (i=3; i<=n; i++) {
          if (a[i] == "ssl") tls=1
          if (a[i] == "udp" || a[i] == "quic") udp=1
        }
        if (!tls || udp) continue
        bind = a[2]
        if (bind ~ /^[0-9]+$/) endpoint = "127.0.0.1:" bind
        else if (bind ~ /^([*]|0[.]0[.]0[.]0):[0-9]+$/) {
          sub(/^[^:]+:/, "", bind); endpoint = "127.0.0.1:" bind
        } else if (bind ~ /^\[::\]:[0-9]+$/) {
          sub(/^\[::\]:/, "", bind); endpoint = "[::1]:" bind
        } else if (bind ~ /^[0-9]+[.][0-9]+[.][0-9]+[.][0-9]+:[0-9]+$/ ||
                   bind ~ /^\[[0-9A-Fa-f:.]+\]:[0-9]+$/) endpoint = bind
        else continue
        port = endpoint; sub(/^.*:/, "", port)
        if (port+0 >= 1 && port+0 <= 65535) print endpoint
      }
    }
  ' "$1" | sort -u
}


info 'Verificacion no disruptiva de 3CX'
nginx -T > "$work/nginx.conf" 2> "$work/nginx.err" || fail 'nginx -T fallo; revisar configuracion existente.'
LC_ALL=C sed -i 's/\r$//' "$work/nginx.conf" || fail 'No se pudo normalizar la copia temporal de nginx.'
systemctl is-active --quiet nginx || fail 'Nginx no esta activo.'
if ! systemctl is-active --quiet ssh && ! systemctl is-active --quiet sshd; then
    fail 'SSH no esta activo. Revisar el servicio sin cambiar sus politicas de seguridad.'
fi
mapfile -t certs < <(awk '$1=="ssl_certificate" {gsub(/[";]/,"",$2); print $2}' "$work/nginx.conf" | sort -u)
mapfile -t keys < <(awk '$1=="ssl_certificate_key" {gsub(/[";]/,"",$2); print $2}' "$work/nginx.conf" | sort -u)
[[ ${#certs[@]} == 1 && ${#keys[@]} == 1 ]] || fail 'Se esperaba un unico par de certificado y clave en nginx.'
cert=${certs[0]}; key=${keys[0]}
fqdn=$(resolve_certificate_pair "$cert" "$key") || fail 'Certificado, clave o FQDN no compatible con los formatos 3CX admitidos.'
[[ -f $cert && -f $key && ! -L $cert && ! -L $key ]] || fail 'Los PEM deben ser archivos regulares, no enlaces.'
mapfile -t endpoints < <(discover_tls_endpoints "$work/nginx.conf")
(( ${#endpoints[@]} )) || fail 'No hay puertos TLS compatibles en nginx.'
oldfp=$(openssl x509 -in "$cert" -noout -fingerprint -sha256)
active=()
for ep in "${endpoints[@]}"; do
    if fp=$(timeout 8 openssl s_client -connect "$ep" -servername "$fqdn" </dev/null 2>/dev/null | openssl x509 -noout -fingerprint -sha256 2>/dev/null) && [[ $fp == "$oldfp" ]]; then
        active+=("$ep")
    fi
done
(( ${#active[@]} )) || fail 'Ningun endpoint TLS presenta el certificado actual en disco.'
printf 'FQDN: %s\nCertificado: %s\nClave: %s\nEndpoints TLS verificados: %s\n' "$fqdn" "$cert" "$key" "${active[*]}"
for d in /opt /etc /etc/sudoers.d /usr/local/sbin /var/backups /var/log; do root_dir "$d"; done
for d in "$CONF" "$BACK"; do if exists "$d"; then root_dir "$d"; fi; done
inspect_sudoers

cat > "$work/main.sh" <<'KMP_MAIN_EOF'
#!/bin/bash
# KMP 3CX deployment v1.3. Install root:root 0755; do not edit as kmp-deploy.
set -euo pipefail
set +x
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
unset BASH_ENV ENV OPENSSL_CONF OPENSSL_MODULES
SELF=/usr/local/sbin/kmp-deploy-3cx.sh
STAGE=/opt/kmp-certs/braycom-wildcard
BASE=/var/lib/3cxpbx/Bin/nginx/conf/Instance1
BACK=/var/backups/kmp-3cx
CA=/etc/ssl/certs/ca-certificates.crt
fail() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
if (( EUID != 0 )); then
  [[ $# == 3 && $1 == braycom-wildcard && ${2%/} == /opt/kmp-certs ]] || fail 'Unexpected KMP arguments'
  # KMP supplies its password in argv; never forward it in sudo or openssl argv.
  printf '%s\n' "$3" | sudo -n "$SELF" --apply
  exit
fi
[[ $# == 1 && ( $1 == --check || $1 == --apply ) ]] || fail 'Use --check or --apply'
mode=$1
if [[ -t 0 ]]; then IFS= read -rsp 'PKCS12 password: ' password; echo >&2; else IFS= read -r password; fi
install -d -m 700 -o root -g root "$BACK"
exec 9>"$BACK/.lock"
flock -n 9 || fail 'Another deployment is running'
work=$(mktemp -d "$BACK/.work.XXXXXXXX")
changed=0; backup=; cert=; key=; tmpcert=; tmpkey=
cleanup() {
  local rc=$?
  trap - EXIT
  set +e
  if (( changed )); then
    echo 'ERROR: restoring previous certificate and key' >&2
    if cp -a -- "$backup/cert.pem" "$cert" && cp -a -- "$backup/key.pem" "$key" && nginx -t && /etc/init.d/nginx restart; then
      echo 'Rollback completed' >&2
    else
      echo "CRITICAL: rollback failed; backup: $backup" >&2
    fi
    rc=1
  fi
  [[ -z $tmpcert ]] || rm -f -- "$tmpcert"
  [[ -z $tmpkey ]] || rm -f -- "$tmpkey"
  rm -rf -- "$work"
  exit "$rc"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
# Read the uploaded file with the unprivileged user's permissions, not root's.
timeout 15 runuser -u kmp-deploy -- head -c 1048577 -- "$STAGE" > "$work/input.p12"
[[ -s $work/input.p12 && $(stat -c %s "$work/input.p12") -le 1048576 ]] || fail 'Invalid keystore size'
nginx -T > "$work/nginx.conf" 2> "$work/nginx.err" || fail 'Existing nginx configuration is invalid'
LC_ALL=C sed -i 's/\r$//' "$work/nginx.conf" || fail 'No se pudo normalizar la copia temporal de nginx.'
mapfile -t certs < <(awk '$1=="ssl_certificate" {gsub(/[";]/,"",$2); print $2}' "$work/nginx.conf" | sort -u)
mapfile -t keys < <(awk '$1=="ssl_certificate_key" {gsub(/[";]/,"",$2); print $2}' "$work/nginx.conf" | sort -u)
[[ ${#certs[@]} == 1 && ${#keys[@]} == 1 ]] || fail 'Expected exactly one certificate/key pair in nginx'
# Accept only the two known 3CX PEM naming schemes inside Instance1.
resolve_certificate_pair() {
    local cert_path=$1 key_path=$2 name expected_key
    case "$cert_path" in
        "$BASE/"domain_cert_*.pem)
            name=${cert_path#"$BASE/domain_cert_"}; name=${name%.pem}
            expected_key="$BASE/domain_key_$name.pem" ;;
        "$BASE/"*-crt.pem)
            name=${cert_path#"$BASE/"}; name=${name%-crt.pem}
            expected_key="$BASE/$name-key.pem" ;;
        *) return 1 ;;
    esac
    [[ $name =~ ^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?\.braycom\.com$ && $key_path == "$expected_key" ]] || return 1
    printf '%s\n' "$name"
}
cert=${certs[0]}; key=${keys[0]}
fqdn=$(resolve_certificate_pair "$cert" "$key") || fail 'Certificado, clave o FQDN no compatible con los formatos 3CX admitidos.'
[[ -f $cert && -f $key && ! -L $cert && ! -L $key ]] || fail 'Expected regular production files'
# All sensitive temporary files are inside a root-only directory.
openssl pkcs12 -in "$work/input.p12" -clcerts -nokeys -passin fd:3 > "$work/leaf.raw" 3<<<"$password"
openssl pkcs12 -in "$work/input.p12" -cacerts -nokeys -passin fd:3 > "$work/chain.raw" 3<<<"$password"
openssl pkcs12 -in "$work/input.p12" -nocerts -nodes -passin fd:3 > "$work/key.raw" 3<<<"$password"
unset password
[[ $(grep -c '^-----BEGIN CERTIFICATE-----' "$work/leaf.raw") == 1 ]] || fail 'Expected exactly one leaf certificate'
[[ $(grep -Ec '^-----BEGIN (.* )?PRIVATE KEY-----' "$work/key.raw") == 1 ]] || fail 'Expected exactly one private key'
openssl x509 -in "$work/leaf.raw" -out "$work/leaf.pem"
openssl pkey -in "$work/key.raw" -out "$work/key.pem"
awk '/^-----BEGIN CERTIFICATE-----/{p=1} p{print} /^-----END CERTIFICATE-----/{p=0}' "$work/chain.raw" > "$work/chain.pem"
[[ -s $work/chain.pem ]] || fail 'No intermediate certificates in keystore'
openssl verify -CAfile "$CA" -untrusted "$work/chain.pem" -purpose sslserver -verify_hostname "$fqdn" "$work/leaf.pem"
openssl x509 -in "$work/leaf.pem" -checkend 604800 -noout || fail 'New certificate expires within seven days'
openssl x509 -in "$work/leaf.pem" -pubkey -noout > "$work/cert.pub"
openssl pkey -in "$work/key.pem" -pubout > "$work/key.pub"
cmp -s "$work/cert.pub" "$work/key.pub" || fail 'Private key does not match certificate'
cat "$work/leaf.pem" "$work/chain.pem" > "$work/fullchain.pem"
fingerprint() { openssl x509 -in "$1" -noout -fingerprint -sha256; }
oldfp=$(fingerprint "$cert"); newfp=$(fingerprint "$work/leaf.pem")
served_fp() {
  timeout 8 openssl s_client -connect "$1" -servername "$fqdn" </dev/null 2>/dev/null | openssl x509 -noout -fingerprint -sha256 2>/dev/null
}
# Discover explicit TLS listeners from the effective Nginx configuration.
# Wildcard bindings are probed via loopback; explicit numeric addresses are
# retained. Ignore plaintext HTTP, comments, and UDP/QUIC-only listeners.
discover_tls_endpoints() {
  awk '
    { sub(/#.*/, "") }
    { buf = buf " " $0 }
    {
      while (match(buf, /[;{}]/)) {
        directive = substr(buf, 1, RSTART-1)
        delimiter = substr(buf, RSTART, 1)
        buf = substr(buf, RSTART+1)
        if (delimiter != ";") continue
        sub(/^[[:space:]]+/, "", directive)
        n = split(directive, a, /[[:space:]]+/)
        if (a[1] != "listen") continue
        tls = 0; udp = 0
        for (i=3; i<=n; i++) {
          if (a[i] == "ssl") tls=1
          if (a[i] == "udp" || a[i] == "quic") udp=1
        }
        if (!tls || udp) continue
        bind = a[2]
        if (bind ~ /^[0-9]+$/) endpoint = "127.0.0.1:" bind
        else if (bind ~ /^([*]|0[.]0[.]0[.]0):[0-9]+$/) {
          sub(/^[^:]+:/, "", bind); endpoint = "127.0.0.1:" bind
        } else if (bind ~ /^\[::\]:[0-9]+$/) {
          sub(/^\[::\]:/, "", bind); endpoint = "[::1]:" bind
        } else if (bind ~ /^[0-9]+[.][0-9]+[.][0-9]+[.][0-9]+:[0-9]+$/ ||
                   bind ~ /^\[[0-9A-Fa-f:.]+\]:[0-9]+$/) endpoint = bind
        else continue
        port = endpoint; sub(/^.*:/, "", port)
        if (port+0 >= 1 && port+0 <= 65535) print endpoint
      }
    }
  ' "$1" | sort -u
}
mapfile -t endpoints < <(discover_tls_endpoints "$work/nginx.conf")
(( ${#endpoints[@]} )) || fail 'No supported listen ... ssl directives found in nginx configuration'
printf 'Discovered TLS endpoints: %s\n' "${endpoints[*]}"
active=()
for ep in "${endpoints[@]}"; do
  if fp=$(served_fp "$ep") && [[ $fp == "$oldfp" ]]; then
    active+=("$ep")
  else
    printf 'TLS endpoint did not present the current certificate: %s\n' "$ep" >&2
  fi
done
(( ${#active[@]} )) || fail 'Cannot verify current certificate on local TLS endpoints; check Nginx listen address and port'
printf 'Validated %s; TLS endpoints: %s\n' "$fqdn" "${active[*]}"
openssl x509 -in "$work/leaf.pem" -noout -subject -enddate
if [[ $mode == --check ]]; then echo 'CHECK_OK (no changes made to nginx)'; exit 0; fi
backup=$(mktemp -d "$BACK/backup-$(date -u +%Y%m%dT%H%M%SZ).XXXXXXXX")
cp -a -- "$cert" "$backup/cert.pem"
cp -a -- "$key" "$backup/key.pem"
tmpcert=$(mktemp "$BASE/.kmp-cert.XXXXXXXX")
tmpkey=$(mktemp "$BASE/.kmp-key.XXXXXXXX")
cat "$work/fullchain.pem" > "$tmpcert"
cat "$work/key.pem" > "$tmpkey"
chown --reference="$cert" "$tmpcert"; chmod --reference="$cert" "$tmpcert"
chown --reference="$key" "$tmpkey"; chmod --reference="$key" "$tmpkey"
changed=1
mv -fT -- "$tmpcert" "$cert"
mv -fT -- "$tmpkey" "$key"
nginx -t
/etc/init.d/nginx restart
for ep in "${active[@]}"; do
  ok=0
  for attempt in {1..8}; do
    if timeout 8 openssl s_client -connect "$ep" -servername "$fqdn" -verify_hostname "$fqdn" -verify_return_error -CAfile "$CA" </dev/null > "$work/served.pem" 2> "$work/tls.err" && fp=$(fingerprint "$work/served.pem") && [[ $fp == "$newfp" ]]; then ok=1; break; fi
    sleep 1
  done
  (( ok )) || fail "HTTPS verification failed on $ep"
done
changed=0
printf 'Installed and verified %s; backup: %s\n' "$fqdn" "$backup"
echo EXEC_COMPLETE
KMP_MAIN_EOF
cat > "$work/wrapper.sh" <<'KMP_WRAPPER_EOF'
#!/bin/bash
set -euo pipefail
umask 077

[[ $# -eq 0 ]] || exit 1

if [[ $EUID -ne 0 ]]; then
    exec /usr/bin/sudo -n -u root \
        /usr/local/sbin/kmp-deploy-3cx-kmp.sh
fi

/usr/local/sbin/kmp-deploy-3cx.sh --apply \
    < /etc/kmp-3cx/keystore.pass \
    2>&1 | tee -a /var/log/kmp-deploy-3cx.log
KMP_WRAPPER_EOF

cat > "$work/sudoers" <<'KMP_RULE_EOF'
Defaults:kmp-deploy runas_default=kmp-deploy
kmp-deploy ALL=(kmp-deploy) NOPASSWD: /usr/bin/sh
kmp-deploy ALL=(root) NOPASSWD: /usr/local/sbin/kmp-deploy-3cx-kmp.sh ""
KMP_RULE_EOF
bash -n "$work/main.sh"
bash -n "$work/wrapper.sh"
visudo -cf "$work/sudoers" >/dev/null || fail 'La regla sudoers propuesta no es valida.'
# Only exact published v1.1 and v1.2 cores are eligible for migration.
legacy_core_matches() {
    local digest
    digest=$(sha256sum < "$1") || return 1
    case "${digest%% *}" in
        ec630862ea66de8ed2ca669e7a98f9058cc3dde6b626b340c735d2f96347aa13) printf 'v1.1\n' ;;
        f309dffbb1fee8584c29c0300af17d8350e38a432655aee2719541097ad4ddbd) printf 'v1.2\n' ;;
        *) return 1 ;;
    esac
}
upgrade_legacy_core() (
    local expected=$1 backup_dir tmp lockfd previous
    root_dir "$BACK"
    root_dir "$(dirname -- "$MAIN")"
    if exists "$BACK/.lock"; then root_file "$BACK/.lock"; fi
    exec {lockfd}>>"$BACK/.lock" || fail 'No se pudo abrir el bloqueo de deployment.'
    flock -n "$lockfd" || fail 'Hay un deployment en curso; repetir setup mas tarde.'
    root_file "$MAIN"
    previous=$(legacy_core_matches "$MAIN") || fail 'El script anterior cambio; no se actualiza.'
    backup_dir=$(mktemp -d "$BACK/core-$previous.XXXXXXXX") || fail 'No se pudo crear backup del script.'
    cp -a -- "$MAIN" "$backup_dir/kmp-deploy-3cx.sh" || fail 'No se pudo respaldar el script.'
    cmp -s -- "$MAIN" "$backup_dir/kmp-deploy-3cx.sh" || fail 'Backup del script no coincide.'
    tmp=$(mktemp "$(dirname -- "$MAIN")/.kmp-core.XXXXXXXX") || fail 'No se pudo preparar el nuevo script.'
    trap 'rm -f -- "$tmp"' EXIT
    install -o root -g root -m 755 "$expected" "$tmp" || fail 'No se pudo preparar el nuevo script.'
    cmp -s -- "$expected" "$tmp" || fail 'El nuevo script no coincide.'
    bash -n "$tmp" || fail 'Sintaxis del nuevo script invalida.'
    mv -fT -- "$tmp" "$MAIN" || fail 'No se pudo actualizar el script.'
    printf 'Script actualizado a v1.3; backup: %s\n' "$backup_dir"
)

# An existing different install is not overwritten. Only the known core may migrate.
upgrade_main=0
for pair in "$MAIN:main.sh" "$WRAP:wrapper.sh" "$RULE:sudoers"; do
    dest=${pair%:*}; src=${pair##*:}
    if exists "$dest"; then
        root_file "$dest"
        if ! component_matches "$dest" "$work/$src"; then
            if [[ $dest == "$MAIN" ]] && legacy_core_matches "$dest" >/dev/null; then
                upgrade_main=1
                printf 'AVISO: script anterior reconocido; actualizacion disponible.\n'
            else
                fail "Existe una version diferente en $dest; no se sobrescribe."
            fi
        fi
    fi
done
if exists "$CONF/keystore.pass"; then
    root_file "$CONF/keystore.pass"
    [[ $(stat -c %a -- "$CONF/keystore.pass") == 600 && -s $CONF/keystore.pass ]] || fail 'El secreto existente debe tener modo 600 y no estar vacio.'
fi
if exists "$LOG"; then root_file "$LOG"; fi
if id "$USER_NAME" >/dev/null 2>&1; then
    validate_service_account || fail 'Usuario existente con grupos o UID inesperados; revisar privilegios antes de continuar.'
    if exists "$STAGE"; then
        [[ -d $STAGE && ! -L $STAGE && $(stat -c %u -- "$STAGE") == $(id -u "$USER_NAME") ]] || fail 'Directorio de recepcion existente con propietario o tipo inesperado.'
    fi
else
    if exists "$STAGE"; then fail 'Existe staging pero no existe kmp-deploy; revisar manualmente.'; fi
fi
if [[ $mode == --check-only ]]; then
    if (( ${#repair_sudoers[@]} )); then
        printf '\nPREFLIGHT_REPAIR_REQUIRED: ejecutar sin --check-only para corregir permisos; no se modifico sudoers.\n'
        exit 2
    fi
    if (( ${upgrade_main:-0} )); then
        printf '\nPREFLIGHT_UPGRADE_REQUIRED: ejecutar setup para actualizar el script conocido; no se modificaron archivos.\n'
        exit 2
    fi
    printf '\nPREFLIGHT_OK: no se instalaron archivos ni se reinicio nginx.\n'
    exit 0
fi
[[ -t 0 && -t 1 ]] || fail 'Ejecutar en terminal interactiva; se requieren contrasenas ocultas.'
info 'Validacion y correccion de permisos sudoers'
apply_sudoers_repairs
info 'Usuario de servicio SSH'
if ! id "$USER_NAME" >/dev/null 2>&1; then
    adduser --disabled-password --gecos '' "$USER_NAME"
fi
validate_service_account || fail 'Usuario creado con grupos o UID inesperados; revisar antes de configurar la contrasena.'
status=$(passwd -S "$USER_NAME" | awk '{print $2}')
if [[ $status != P ]]; then
    printf 'Definir una contrasena SSH unica para esta central (guardarla en el gestor autorizado).\n'
    passwd "$USER_NAME"
else
    printf 'Se conserva la contrasena SSH existente; no se rota.\n'
fi
[[ $(passwd -S "$USER_NAME" | awk '{print $2}') == P ]] || fail 'Usuario sin contrasena activa.'
validate_service_account || fail 'El usuario tiene grupos o UID inesperados; revisar.'
info 'Directorios y secreto local'
# Stage is writable only by the deployment account; never read/write its files as root here.
install -d -o "$USER_NAME" -g "$USER_NAME" -m 700 "$STAGE"
install -d -o root -g root -m 700 "$CONF" "$BACK"
if ! exists "$CONF/keystore.pass"; then
    IFS= read -rsp 'Contrasena PKCS12 vigente en KMP: ' secret; printf '\n'
    IFS= read -rsp 'Repetir contrasena PKCS12: ' confirmation; printf '\n'
    [[ -n $secret && $secret == "$confirmation" ]] || fail 'Contrasenas vacias o no coincidentes.'
    printf '%s\n' "$secret" > "$work/keystore.pass"
    unset secret confirmation
    install -o root -g root -m 600 "$work/keystore.pass" "$CONF/keystore.pass"
    rm -f "$work/keystore.pass"
else
    printf 'Se conserva el secreto PKCS12 existente.\n'
fi
if ! exists "$LOG"; then install -o root -g root -m 600 /dev/null "$LOG"; else chmod 600 "$LOG"; fi
chown root:root "$LOG"
info 'Instalacion de scripts'
for pair in "$MAIN:main.sh" "$WRAP:wrapper.sh"; do
    dest=${pair%:*}; src=${pair##*:}
    if exists "$dest"; then
        root_file "$dest"
        if [[ $dest == "$MAIN" ]] && (( upgrade_main )); then
            legacy_core_matches "$dest" >/dev/null || fail 'El script anterior cambio; no se actualiza.'
            continue
        fi
        component_matches "$dest" "$work/$src" || fail "Existe una version diferente en $dest; no se sobrescribe."
        chown root:root "$dest"; chmod 755 "$dest"
        printf 'Se conserva el script existente: %s\n' "$dest"
    else
        install -o root -g root -m 755 "$work/$src" "$dest"
    fi
done
info 'Sudo restringido y pruebas de permisos'
if ! exists "$RULE"; then
    rule_added=1
    install -o root -g root -m 440 "$work/sudoers" "$RULE"
else
    chown root:root "$RULE"; chmod 440 "$RULE"
fi
visudo -c >/dev/null || fail 'Sudoers no valido despues de instalar.'
actual=$(sudo -u "$USER_NAME" /usr/bin/sudo -n /usr/bin/sh -c 'id -un') || fail 'Fallo la simulacion de shell de KMP.'
[[ $actual == "$USER_NAME" ]] || fail 'La shell de KMP no se ejecuta como kmp-deploy.'
if sudo -u "$USER_NAME" /usr/bin/sudo -n -u root /usr/bin/sh -c 'id -un' >/dev/null 2>&1; then
    fail 'La cuenta tiene permisos de shell root; revisar reglas adicionales.'
fi
# Policy lookup only: does not execute the wrapper or restart nginx.
sudo -u "$USER_NAME" /usr/bin/sudo -n -l -u root "$WRAP" >/dev/null || fail 'El wrapper no esta autorizado por sudoers.'
runuser -u "$USER_NAME" -- test -w "$STAGE" || fail 'El usuario no puede escribir en staging.'
if (( upgrade_main )); then
    upgrade_legacy_core "$work/main.sh"
fi
info 'Configuracion local completada'
complete=1
printf 'SETUP_OK - No se reemplazaron certificados ni se reinicio nginx.\n'
printf 'FQDN: %s\nEndpoints HTTPS: %s\n' "$fqdn" "${active[*]}"
for ep in "${active[@]}"; do printf 'Puerto HTTPS detectado: %s\n' "${ep##*:}"; done
cat <<KMP_NEXT_EOF

Pendiente en Key Manager Plus (alta del servidor):
  SSL > Certificates > wildcard vigente > Deploy > Linux
  Server Name: $fqdn
  Port: 22
  User Name: $USER_NAME
  Credential Type: Password (la contrasena SSH de esta central)
  Path: $STAGE/
  Certificate: OFF; JKS / PKCS: ON; KeyStore Type: PKCS
  Store File Name: braycom-wildcard
  Execute Script: OFF para la primera transferencia
  Restart Service: OFF

Primero comprobar SSH desde KMP y transferir el keystore sin ejecutar scripts.
Luego ejecutar en esta central como root:
  $MAIN --check < $CONF/keystore.pass
Si devuelve CHECK_OK, editar el destino en KMP:
  Execute Script: ON
  Executable Path: $WRAP
  Script Arguments: VACIO (no enviar contrasenas)
  Restart Service: OFF
Ejecutar Deploy en ventana de mantenimiento. Verificar EXEC_COMPLETE y TLS.
  tail -50 $LOG
Configurar auto-deployment y post-deployment en el destino solo segun el
procedimiento de Operaciones. La renovacion automatica y el rollback ante
falla inducida siguen pendientes de validacion integral.

No se modificaron SSH, firewall, nginx.conf ni configuraciones de 3CX.
Restringir TCP/22 desde KMP mediante los controles de red existentes.
Revisar sudo -l -U $USER_NAME y confirmar que no haya reglas adicionales.
KMP_NEXT_EOF
