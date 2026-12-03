#!/usr/bin/env bash
set -uo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
export NO_NETWORK=1
export TBI_TEST=1

PASS=0
FAIL=0

pass() { PASS=$((PASS + 1)); printf 'PASS: %s\n' "$1"; }
fail() { FAIL=$((FAIL + 1)); printf 'FAIL: %s\n' "$1" >&2; }

assert_eq() {
  if [[ "$1" == "$2" ]]; then pass "$3"; else fail "$3 (expected '$1', got '$2')"; fi
}
assert_contains() {
  if [[ "$1" == *"$2"* ]]; then pass "$3"; else fail "$3 ('$2' not found)"; fi
}
assert_not_contains() {
  if [[ "$1" != *"$2"* ]]; then pass "$3"; else fail "$3 ('$2' found)"; fi
}
assert_ok() {
  local msg=$1
  shift
  if "$@"; then pass "$msg"; else fail "$msg (condition false)"; fi
}
assert_fails() {
  local msg=$1
  shift
  if ( "$@" ) >/dev/null 2>&1; then fail "$msg (command succeeded)"; else pass "$msg"; fi
}
run_script() {
  NO_NETWORK=1 bash "$ROOT/thunderbird_installer.sh" "$@"
}

# shellcheck source=../thunderbird_installer.sh
source "$ROOT/thunderbird_installer.sh" >/dev/null 2>&1

out=$(bash -c 'source "$1"' _ "$ROOT/thunderbird_installer.sh" 2>&1)
assert_eq "" "$out" "sourcing produces no output"

assert_eq "1.1.0" "${VERSION:-}" "VERSION is 1.1.0"
out=$(run_script --version); assert_eq "1.1.0" "$out" "--version prints version"
run_script -h >/dev/null; assert_eq "0" "$?" "-h exits 0 offline"
run_script >/dev/null 2>&1; assert_eq "1" "$?" "no args exits 1"
run_script --bogus >/dev/null 2>&1; assert_eq "1" "$?" "unknown arg exits 1"

out=$(run_script --help)
for flag in -h --version --thunderbird --esr --beta --release --uninstall --backup-profile --lang --dry-run --no-verify --check; do
  assert_contains "$out" "$flag" "usage lists $flag"
done

assert_eq "https://product-details.mozilla.org/1.0" "${PRODUCT_DETAILS_URL:-}" "PRODUCT_DETAILS_URL default"
assert_eq "https://download.mozilla.org" "${DOWNLOAD_REDIRECT:-}" "DOWNLOAD_REDIRECT default"
assert_eq "https://download-installer.cdn.mozilla.net/pub/thunderbird/releases" "${DOWNLOAD_BASE_URL:-}" "DOWNLOAD_BASE_URL default"
assert_fails "die exits non-zero" die "boom"

VERSIONS_JSON=$(cat "$ROOT/tests/fixtures/thunderbird_versions.json")
assert_eq "161.0" "$(channel_version thunderbird)" "stable version from JSON"
assert_eq "153.8.0esr" "$(channel_version thunderbird-esr)" "esr version from JSON"
assert_eq "162.0b3" "$(channel_version thunderbird-beta)" "beta version from JSON"
assert_eq "" "$(json_string "$VERSIONS_JSON" THUNDERBIRD_ESR_NEXT)" "empty JSON value"
assert_eq "" "$(json_string "$VERSIONS_JSON" MISSING_KEY)" "missing JSON key"
assert_fails "unknown channel dies" channel_version nightly
assert_fails "stable rejects esr suffix" valid_version thunderbird 153.8.0esr
assert_fails "esr rejects plain" valid_version thunderbird-esr 153.8.0
assert_fails "beta rejects plain" valid_version thunderbird-beta 162.0
valid_version thunderbird 161.0; assert_eq "0" "$?" "stable accepts plain"
valid_version thunderbird-esr 153.8.0esr; assert_eq "0" "$?" "esr accepts esr"
valid_version thunderbird-beta 162.0b3; assert_eq "0" "$?" "beta accepts b-number"
VERSIONS_JSON='{"THUNDERBIRD_ESR": ""}'
assert_fails "empty channel version aborts" require_version thunderbird-esr
VERSIONS_JSON=$(cat "$ROOT/tests/fixtures/thunderbird_versions.json")
assert_eq "153.8.0esr" "$(require_version thunderbird-esr)" "require_version returns esr"
assert_fails "need_net dies offline" need_net
VERSIONS_JSON=""
assert_fails "load_versions offline without fixture dies" load_versions
assert_fails "require_version offline without fixture dies" require_version thunderbird
VERSIONS_JSON=$(VERSIONS_FILE="$ROOT/tests/fixtures/thunderbird_versions.json" bash -c 'source "$1"; load_versions; printf "%s" "$VERSIONS_JSON"' _ "$ROOT/thunderbird_installer.sh")
assert_contains "$VERSIONS_JSON" "162.0b3" "load_versions reads VERSIONS_FILE"

EMPTY_FIXTURE=$(mktemp); WS_FIXTURE=$(mktemp); printf ' \n\t\n' >"$WS_FIXTURE"
assert_fails "load_versions aborts on empty VERSIONS_FILE" env VERSIONS_FILE="$EMPTY_FIXTURE" bash -c 'source "$1"; load_versions' _ "$ROOT/thunderbird_installer.sh"
assert_fails "load_versions aborts on whitespace-only VERSIONS_FILE" env VERSIONS_FILE="$WS_FIXTURE" bash -c 'source "$1"; load_versions' _ "$ROOT/thunderbird_installer.sh"
rm -f "$EMPTY_FIXTURE" "$WS_FIXTURE"
EMPTY_DIR=$(mktemp -d); : >"$EMPTY_DIR/thunderbird_versions.json"
assert_fails "load_versions aborts on empty fetch response" env NO_NETWORK=0 PRODUCT_DETAILS_URL="file://$EMPTY_DIR" bash -c 'source "$1"; load_versions' _ "$ROOT/thunderbird_installer.sh"
rm -rf "$EMPTY_DIR"

RELEASES_JSON=$(cat "$ROOT/tests/fixtures/thunderbird.json")
assert_eq "161.0 160.0 159.0 45.8.0" "$(versions_from_json "$RELEASES_JSON" thunderbird | tr '\n' ' ' | sed 's/ $//')" "stable list, newest first"
assert_eq "153.8.0esr 128.11.1esr 115.16.0esr" "$(versions_from_json "$RELEASES_JSON" thunderbird-esr | tr '\n' ' ' | sed 's/ $//')" "esr list"
assert_eq "162.0b3 162.0b2" "$(versions_from_json "$RELEASES_JSON" thunderbird-beta | tr '\n' ' ' | sed 's/ $//')" "beta list"
assert_eq "thunderbird-esr" "$(infer_channel 153.8.0esr)" "infer esr"
assert_eq "thunderbird-beta" "$(infer_channel 162.0b3)" "infer beta"
assert_eq "thunderbird" "$(infer_channel 161.0)" "infer stable"
assert_fails "infer rejects junk" infer_channel ../../etc
assert_eq "en-US" "$(locale_by_index 1)" "locale index 1"
assert_eq "sq" "$(locale_by_index 2)" "locale index 2"
assert_fails "locale index out of range" locale_by_index 0
assert_eq "en-US" "$(LANG_CODE=''; choose_locale </dev/null)" "non-tty defaults to en-US"
assert_fails "locale rejects si" valid_locale si
assert_eq "nb-NO" "$(LANG_CODE=nb-NO choose_locale)" "--lang wins"
assert_eq "128.11.1esr" "$(version_by_index thunderbird-esr 2)" "version index 2 of esr"
assert_fails "version index out of range" version_by_index thunderbird-esr 99

assert_eq "54" "${#LANG_CODES[@]}" "54 locale codes"
for gone in bn-BD si ta-LK; do assert_fails "locale rejects $gone" valid_locale "$gone"; done
valid_locale nb-NO; assert_eq "0" "$?" "valid_locale accepts nb-NO"
assert_fails "locale rejects junk" valid_locale ../x
assert_fails "locale index above range" locale_by_index 55
assert_eq "tr" "$(locale_by_index 50)" "locale index 50"
assert_eq "cy" "$(locale_by_index 54)" "locale index 54 (last)"
assert_eq "ca" "$(locale_by_index 010)" "locale index 010 is the 10th code, not octal"
assert_eq "br" "$(locale_by_index 08)" "locale index 08 is the 8th code"
assert_eq "bg" "$(locale_by_index 09)" "locale index 09 is the 9th code"
assert_fails "locale index 00 out of range" locale_by_index 00
assert_eq "115.16.0esr" "$(version_by_index thunderbird-esr 03)" "version index 03 is the 3rd"
assert_eq "45.8.0" "$(version_by_index thunderbird 004)" "version index 004 is the 4th"
assert_fails "infer rejects empty" infer_channel ""
assert_fails "infer rejects latest-nightly" infer_channel latest-nightly
assert_fails "infer rejects 1.0b" infer_channel 1.0b
assert_fails "choose_version non-tty dies" choose_version thunderbird-esr </dev/null
assert_fails "version index 0" version_by_index thunderbird-esr 0
assert_fails "version index junk" version_by_index thunderbird-esr x
big='{"releases": {'
for i in $(seq 1 60); do big+="\"thunderbird-$((100 + i)).0\": {}, "; done
big+='"thunderbird-latest": {}}}'
assert_eq "50" "$(versions_from_json "$big" thunderbird | wc -l | tr -d ' ')" "version list capped at 50"
assert_eq "160.0" "$(versions_from_json "$big" thunderbird | head -n1)" "capped list starts at newest"

RELEASES_JSON=""
assert_fails "load_releases offline without fixture dies" load_releases
RELEASES_JSON=$(RELEASES_FILE="$ROOT/tests/fixtures/thunderbird.json" bash -c 'source "$1"; load_releases; printf "%s" "$RELEASES_JSON"' _ "$ROOT/thunderbird_installer.sh")
assert_contains "$RELEASES_JSON" "thunderbird-162.0b3" "load_releases reads RELEASES_FILE"
EMPTY_FIXTURE=$(mktemp)
assert_fails "load_releases aborts on empty RELEASES_FILE" env RELEASES_FILE="$EMPTY_FIXTURE" bash -c 'source "$1"; load_releases' _ "$ROOT/thunderbird_installer.sh"
rm -f "$EMPTY_FIXTURE"
EMPTY_DIR=$(mktemp -d); : >"$EMPTY_DIR/thunderbird.json"
assert_fails "load_releases aborts on empty fetch response" env NO_NETWORK=0 PRODUCT_DETAILS_URL="file://$EMPTY_DIR" bash -c 'source "$1"; load_releases' _ "$ROOT/thunderbird_installer.sh"
rm -rf "$EMPTY_DIR"

SUMS_XZ=$(cat <<'EOS'
aaaa1111  linux-x86_64/en-US/thunderbird-161.0.tar.xz
bbbb2222  linux-x86_64/nb-NO/thunderbird-161.0.tar.xz
cccc3333  linux-x86_64/en-US/thunderbird-161.0.1.tar.xz
dddd4444  linux-i686/fr/thunderbird-161.0.tar.xz
EOS
)
SUMS_BZ2=$(cat <<'EOS'
eeee5555  linux-x86_64/en-US/thunderbird-128.11.1esr.tar.bz2
ffff6666  linux-x86_64/nb-NO/thunderbird-128.11.1esr.tar.bz2
EOS
)
assert_eq "https://download.mozilla.org/?product=thunderbird-latest&os=linux64&lang=en-US" "$(latest_url thunderbird en-US)" "stable product URL"
assert_eq "https://download.mozilla.org/?product=thunderbird-esr-latest&os=linux64&lang=nb-NO" "$(latest_url thunderbird-esr nb-NO)" "esr product URL"
assert_eq "https://download.mozilla.org/?product=thunderbird-beta-latest&os=linux64&lang=en-US" "$(latest_url thunderbird-beta en-US)" "beta product URL"
assert_eq "https://download-installer.cdn.mozilla.net/pub/thunderbird/releases/153.8.0esr/linux-x86_64/en-US" "$(archive_dir 153.8.0esr en-US)" "archive dir"
assert_eq "linux-x86_64/en-US/thunderbird-128.11.1esr.tar.bz2" "$(sums_path "$SUMS_BZ2" 128.11.1esr en-US)" "bz2 filename from sums"
assert_eq "linux-x86_64/nb-NO/thunderbird-128.11.1esr.tar.bz2" "$(sums_path "$SUMS_BZ2" 128.11.1esr nb-NO)" "bz2 second locale"
assert_eq "linux-x86_64/en-US/thunderbird-161.0.tar.xz" "$(sums_path "$SUMS_XZ" 161.0 en-US)" "xz filename from sums"
assert_eq "linux-x86_64/nb-NO/thunderbird-161.0.tar.xz" "$(sums_path "$SUMS_XZ" 161.0 nb-NO)" "xz second locale"
assert_fails "missing locale in sums fails" sums_path "$SUMS_XZ" 161.0 fr
assert_eq "" "$(sums_path "$SUMS_XZ" 161.0 fr)" "missing locale prints nothing"
assert_fails "missing version in sums fails" sums_path "$SUMS_XZ" 160.0 en-US
assert_fails "version prefix does not match" sums_path "$SUMS_XZ" 161 en-US
assert_fails "dot in version is literal" sums_path "$SUMS_XZ" 161x0 en-US
assert_fails "empty sums fails" sums_path "" 161.0 en-US
assert_eq "https://download-installer.cdn.mozilla.net/pub/thunderbird/releases/161.0/linux-x86_64/nb-NO/thunderbird-161.0.tar.xz" "$(archive_url 161.0 nb-NO linux-x86_64/nb-NO/thunderbird-161.0.tar.xz)" "archive url uses basename"
ARCH=x86_64 require_x86_64; assert_eq "0" "$?" "x86_64 accepted"
ARCH=aarch64 assert_fails "aarch64 refused" require_x86_64
ARCH=i686 assert_fails "i686 refused" require_x86_64
assert_contains "$(ARCH=aarch64 bash -c 'source "$1"; require_x86_64' _ "$ROOT/thunderbird_installer.sh" 2>&1)" "x86_64" "arch refusal names x86_64"
assert_fails "ARCH=x86_64 cannot bypass a real aarch64 machine without TBI_TEST" env TBI_TEST=0 ARCH=x86_64 bash -c 'source "$1"; uname() { printf "aarch64\n"; }; require_x86_64' _ "$ROOT/thunderbird_installer.sh"
assert_fails "ARCH=x86_64 ignored when TBI_TEST is unset" env -u TBI_TEST ARCH=x86_64 bash -c 'source "$1"; uname() { printf "aarch64\n"; }; require_x86_64' _ "$ROOT/thunderbird_installer.sh"
assert_ok "ARCH override honoured under TBI_TEST=1" env TBI_TEST=1 ARCH=x86_64 bash -c 'source "$1"; uname() { printf "aarch64\n"; }; require_x86_64' _ "$ROOT/thunderbird_installer.sh"
assert_fails "real aarch64 refused without any override" env -u ARCH TBI_TEST=0 bash -c 'source "$1"; uname() { printf "aarch64\n"; }; require_x86_64' _ "$ROOT/thunderbird_installer.sh"
assert_ok "real x86_64 accepted without any override" env -u ARCH TBI_TEST=0 bash -c 'source "$1"; uname() { printf "x86_64\n"; }; require_x86_64' _ "$ROOT/thunderbird_installer.sh"

AGENTS_BEFORE=$(pgrep -a gpg-agent | sort)
TMP=$(mktemp -d)
KEYHOME=$(mktemp -d); chmod 700 "$KEYHOME"
GNUPGHOME=$KEYHOME gpg --batch --pinentry-mode loopback --passphrase '' --quick-gen-key 'Thunderbird Test <test@example.invalid>' ed25519 sign 0 >/dev/null 2>&1
GNUPGHOME=$KEYHOME gpg --armor --export >"$TMP/testkey.asc" 2>/dev/null
TEST_FPR=$(GNUPGHOME=$KEYHOME gpg --with-colons --list-keys 2>/dev/null | awk -F: '/^fpr:/ { print $10; exit }')
REL=linux-x86_64/en-US/thunderbird-161.0.tar.xz
mkdir -p "$TMP/$(dirname "$REL")"; printf 'payload\n' >"$TMP/$REL"
(cd "$TMP" && sha512sum "$REL" >SHA512SUMS)
GNUPGHOME=$KEYHOME gpg --batch --detach-sign -o "$TMP/SHA512SUMS.asc" "$TMP/SHA512SUMS" 2>/dev/null
# shellcheck disable=SC2034 # read by the sourced installer (fetch_key)
KEY_FILE="$TMP/testkey.asc"
WORK=$(mktemp -d)

assert_eq "$TEST_FPR" "$(key_fingerprint "$TMP/testkey.asc")" "key_fingerprint reads primary fpr"
assert_eq "14F26682D0916CDD81E37B6D61B7B526D98F0353" "$VERIFY_KEY_FPR" "VERIFY_KEY_FPR default is Mozilla's key"
assert_fails "verify_key_pin rejects test key under Mozilla pin" verify_key_pin "$TMP/testkey.asc"
VERIFY_KEY_FPR=$TEST_FPR
(verify_key_pin "$TMP/testkey.asc") >/dev/null 2>&1; assert_eq "0" "$?" "verify_key_pin accepts pinned key"
VERIFY_KEY_FPR=deadbeef assert_fails "verify_key_pin rejects other fingerprint" verify_key_pin "$TMP/testkey.asc"
assert_contains "$(VERIFY_KEY_FPR=deadbeef bash -c 'source "$1"; verify_key_pin "$2"' _ "$ROOT/thunderbird_installer.sh" "$TMP/testkey.asc" 2>&1)" "key fingerprint" "pin failure names the step"
assert_contains "$(VERIFY_KEY_FPR=deadbeef bash -c 'source "$1"; verify_key_pin "$2"' _ "$ROOT/thunderbird_installer.sh" "$TMP/testkey.asc" 2>&1)" "deadbeef" "pin failure names expected fingerprint"
assert_contains "$(VERIFY_KEY_FPR=deadbeef bash -c 'source "$1"; verify_key_pin "$2"' _ "$ROOT/thunderbird_installer.sh" "$TMP/testkey.asc" 2>&1)" "$TEST_FPR" "pin failure names actual fingerprint"
printf 'not a key\n' >"$TMP/junk.asc"
assert_fails "verify_key_pin rejects non-key file" verify_key_pin "$TMP/junk.asc"

(fetch_key "$WORK/fetched.asc") >/dev/null 2>&1; assert_eq "0" "$?" "fetch_key copies KEY_FILE"
assert_eq "$(cat "$TMP/testkey.asc")" "$(cat "$WORK/fetched.asc")" "fetch_key content matches"
assert_fails "fetch_key offline without KEY_FILE dies" env -u KEY_FILE NO_NETWORK=1 bash -c 'source "$1"; fetch_key "$2"' _ "$ROOT/thunderbird_installer.sh" "$WORK/x.asc"
EMPTY_KEY=$(mktemp)
assert_fails "fetch_key rejects empty KEY_FILE" env KEY_FILE="$EMPTY_KEY" bash -c 'source "$1"; fetch_key "$2"' _ "$ROOT/thunderbird_installer.sh" "$WORK/y.asc"
rm -f "$EMPTY_KEY"

(verify_checksum "$TMP" "$TMP/SHA512SUMS" "$REL") >/dev/null 2>&1; assert_eq "0" "$?" "verify_checksum passes on good file"
assert_fails "verify_checksum rejects path absent from sums" verify_checksum "$TMP" "$TMP/SHA512SUMS" linux-x86_64/en-US/other.tar.xz
printf 'tampered\n' >"$TMP/$REL"
assert_fails "verify_checksum rejects mutated file" verify_checksum "$TMP" "$TMP/SHA512SUMS" "$REL"
assert_contains "$( (verify_checksum "$TMP" "$TMP/SHA512SUMS" "$REL") 2>&1)" "checksum" "checksum failure names the step"
printf 'payload\n' >"$TMP/$REL"

OUTER_HOME=/nonexistent-gnupghome
(GNUPGHOME=$OUTER_HOME verify_signature "$WORK/gh1" "$TMP/testkey.asc" "$TMP/SHA512SUMS" "$TMP/SHA512SUMS.asc") >/dev/null 2>&1; assert_eq "0" "$?" "verify_signature passes on good signature"
GNUPGHOME=$OUTER_HOME VERIFY_KEY_FPR=$TEST_FPR bash -c 'source "$1"; verify_signature "$2" "$3" "$4" "$5" >/dev/null 2>&1; printf "%s" "$GNUPGHOME"' _ "$ROOT/thunderbird_installer.sh" "$WORK/gh2" "$TMP/testkey.asc" "$TMP/SHA512SUMS" "$TMP/SHA512SUMS.asc" >"$WORK/gh_after"
assert_eq "$OUTER_HOME" "$(cat "$WORK/gh_after")" "verify_signature restores GNUPGHOME"
env -u GNUPGHOME VERIFY_KEY_FPR="$TEST_FPR" bash -c 'source "$1"; verify_signature "$2" "$3" "$4" "$5" >/dev/null 2>&1; printf "%s" "${GNUPGHOME-unset}"' _ "$ROOT/thunderbird_installer.sh" "$WORK/gh3" "$TMP/testkey.asc" "$TMP/SHA512SUMS" "$TMP/SHA512SUMS.asc" >"$WORK/gh_after"
assert_eq "unset" "$(cat "$WORK/gh_after")" "verify_signature does not leak GNUPGHOME"
cp "$TMP/SHA512SUMS" "$TMP/SHA512SUMS.good"
printf '0000  evil\n' >>"$TMP/SHA512SUMS"
assert_fails "verify_signature rejects mutated sums" verify_signature "$WORK/gh4" "$TMP/testkey.asc" "$TMP/SHA512SUMS" "$TMP/SHA512SUMS.asc"
assert_contains "$( (verify_signature "$WORK/gh4" "$TMP/testkey.asc" "$TMP/SHA512SUMS" "$TMP/SHA512SUMS.asc") 2>&1)" "signature" "signature failure names the step"
(NO_VERIFY=1 verify_release "$TMP" "$REL") >/dev/null 2>&1; assert_eq "0" "$?" "NO_VERIFY skips signature (sums line still matches)"
assert_fails "verify_release rejects mutated sums signature" verify_release "$TMP" "$REL"
mv "$TMP/SHA512SUMS.good" "$TMP/SHA512SUMS"
assert_fails "verify_signature rejects missing asc" verify_signature "$WORK/gh5" "$TMP/testkey.asc" "$TMP/SHA512SUMS" "$TMP/missing.asc"

(verify_release "$TMP" "$REL") >/dev/null 2>&1; assert_eq "0" "$?" "verify_release passes with valid key, sig and checksum"
assert_ok "verify_release stores key in dir" test -s "$TMP/mozilla-releases.asc"
assert_fails "verify_release rejects wrong pin" env KEY_FILE="$TMP/testkey.asc" VERIFY_KEY_FPR=deadbeef bash -c 'source "$1"; verify_release "$2" "$3"' _ "$ROOT/thunderbird_installer.sh" "$TMP" "$REL"
assert_contains "$(env KEY_FILE="$TMP/testkey.asc" VERIFY_KEY_FPR=deadbeef bash -c 'source "$1"; verify_release "$2" "$3"' _ "$ROOT/thunderbird_installer.sh" "$TMP" "$REL" 2>&1)" "key fingerprint mismatch" "verify_release wrong pin fails at pin step"
assert_contains "$( (NO_VERIFY=1 verify_release "$TMP" "$REL") 2>&1)" "NO_VERIFY" "NO_VERIFY prints a warning"
printf 'tampered\n' >"$TMP/$REL"
assert_fails "verify_release rejects mutated file" verify_release "$TMP" "$REL"
assert_fails "NO_VERIFY still checks checksum" env NO_VERIFY=1 bash -c 'source "$1"; verify_release "$2" "$3"' _ "$ROOT/thunderbird_installer.sh" "$TMP" "$REL"
printf 'payload\n' >"$TMP/$REL"
assert_fails "missing gpg dies" env GPG=/nonexistent/gpg bash -c 'source "$1"; verify_release "$2" "$3"' _ "$ROOT/thunderbird_installer.sh" "$TMP" "$REL"
assert_contains "$( (GPG=/nonexistent/gpg verify_release "$TMP" "$REL") 2>&1)" "gpg" "missing gpg error names gpg"

curl() { return 22; }
assert_fails "fetch_sums fails when curl fails" fetch_sums "$WORK/dl" 161.0 en-US
unset -f curl
assert_contains "$(NO_NETWORK=0 bash -c 'source "$1"; curl() { return 22; }; fetch_sums "$2" 161.0 en-US' _ "$ROOT/thunderbird_installer.sh" "$WORK/dl2" 2>&1)" "161.0" "fetch_sums error names the version"
assert_contains "$(NO_NETWORK=0 bash -c 'source "$1"; curl() { return 22; }; fetch_sums "$2" 161.0 en-US' _ "$ROOT/thunderbird_installer.sh" "$WORK/dl2" 2>&1)" "SHA512SUMS" "fetch_sums error names the file"
assert_fails "fetch_sums offline dies" fetch_sums "$WORK/dl3" 161.0 en-US
mkdir -p "$WORK/mirror/161.0"
cp "$TMP/SHA512SUMS" "$TMP/SHA512SUMS.asc" "$WORK/mirror/161.0/"
NO_NETWORK=0 DOWNLOAD_BASE_URL="file://$WORK/mirror" bash -c 'source "$1"; http_status() { printf 200; }; fetch_sums "$2" 161.0 en-US' _ "$ROOT/thunderbird_installer.sh" "$WORK/dl4" >/dev/null 2>&1
assert_ok "fetch_sums downloads both files" test -s "$WORK/dl4/SHA512SUMS" -a -s "$WORK/dl4/SHA512SUMS.asc"
FS_URLS=$(NO_NETWORK=0 bash -c 'source "$1"; http_status() { printf "%s\n" "$1" >&2; printf 200; }; curl() { local o="" p="" a; for a in "$@"; do [[ $p == -o ]] && o=$a; [[ $a == http* ]] && printf "%s\n" "$a"; p=$a; done; : >"$o"; }; fetch_sums "$2" 161.0 en-US' _ "$ROOT/thunderbird_installer.sh" "$WORK/dl5")
assert_contains "$FS_URLS" "https://download-installer.cdn.mozilla.net/pub/thunderbird/releases/161.0/SHA512SUMS" "fetch_sums requests the release-root SHA512SUMS"
assert_contains "$FS_URLS" "https://download-installer.cdn.mozilla.net/pub/thunderbird/releases/161.0/SHA512SUMS.asc" "fetch_sums requests the release-root SHA512SUMS.asc"
assert_not_contains "$FS_URLS" "linux-x86_64" "fetch_sums URLs have no platform/locale directory"
out=$(NO_NETWORK=0 bash -c 'source "$1"; http_status() { printf 404; }; curl() { printf "curl called\n"; }; fetch_sums "$2" 31.3.0esr en-US' _ "$ROOT/thunderbird_installer.sh" "$WORK/dl6" 2>&1); assert_eq "1" "$?" "fetch_sums dies when SHA512SUMS is unavailable"
assert_contains "$out" "no verification metadata for 31.3.0esr" "unavailable sums names the version"
assert_not_contains "$out" "curl called" "unavailable sums downloads nothing"
for st in 503 000 429; do
  out=$(NO_NETWORK=0 SUMS_ST=$st bash -c 'source "$1"; http_status() { printf "%s" "$SUMS_ST"; }; curl() { printf "curl called\n"; }; fetch_sums "$2" 161.0 en-US' _ "$ROOT/thunderbird_installer.sh" "$WORK/dl6" 2>&1); assert_eq "1" "$?" "fetch_sums dies on sums HTTP $st"
  assert_contains "$out" "cannot fetch SHA512SUMS for 161.0: HTTP $st; try again" "fetch_sums HTTP $st error names the status"
  assert_not_contains "$out" "no verification metadata" "fetch_sums HTTP $st is not missing metadata"
  assert_not_contains "$out" "curl called" "fetch_sums HTTP $st downloads nothing"
done
out=$(NO_NETWORK=0 bash -c 'source "$1"; http_status() { :; }; sums_available 161.0' _ "$ROOT/thunderbird_installer.sh" 2>&1); assert_eq "1" "$?" "sums_available dies on empty status"
assert_contains "$out" "HTTP none; try again" "empty sums status is reported as retryable"
out=$(NO_NETWORK=0 bash -c 'source "$1"; http_status() { printf 200; }; curl() { return 22; }; fetch_sums "$2" 161.0 en-US' _ "$ROOT/thunderbird_installer.sh" "$WORK/dl7" 2>&1); assert_eq "1" "$?" "fetch_sums dies when the download fails"
assert_contains "$out" "failed to download SHA512SUMS for version 161.0" "download failure names the file and version"
SA_URL=$(NO_NETWORK=0 bash -c 'source "$1"; http_status() { printf "%s" "$1" >&2; printf 200; }; sums_available 153.8.0esr' _ "$ROOT/thunderbird_installer.sh" 2>&1)
assert_eq "https://download-installer.cdn.mozilla.net/pub/thunderbird/releases/153.8.0esr/SHA512SUMS" "$SA_URL" "sums_available HEADs the release-root SHA512SUMS"

BHOME=$(mktemp -d); chmod 700 "$BHOME"
GNUPGHOME=$BHOME gpg --batch --pinentry-mode loopback --passphrase '' --quick-gen-key 'Attacker <evil@example.invalid>' ed25519 sign 0 >/dev/null 2>&1
GNUPGHOME=$BHOME gpg --armor --export >"$TMP/attacker_pub.asc" 2>/dev/null
GNUPGHOME=$BHOME gpg --armor --export-secret-keys >"$TMP/attacker_sec.asc" 2>/dev/null
GNUPGHOME=$BHOME gpg --batch --detach-sign -o "$TMP/SHA512SUMS.evil.asc" "$TMP/SHA512SUMS" 2>/dev/null
cat "$TMP/testkey.asc" "$TMP/attacker_sec.asc" >"$TMP/mixed_sec.asc"
cat "$TMP/testkey.asc" "$TMP/attacker_pub.asc" >"$TMP/two_pub.asc"
assert_fails "attacker signature alone is rejected" verify_signature "$WORK/gx0" "$TMP/attacker_pub.asc" "$TMP/SHA512SUMS" "$TMP/SHA512SUMS.evil.asc"
assert_fails "pin rejects pinned pub plus attacker secret key" verify_key_pin "$TMP/mixed_sec.asc"
assert_contains "$( (verify_key_pin "$TMP/mixed_sec.asc") 2>&1)" "key fingerprint" "pub+sec rejection names the step"
assert_fails "pin rejects two public keys" verify_key_pin "$TMP/two_pub.asc"
assert_contains "$( (verify_key_pin "$TMP/two_pub.asc") 2>&1)" "2 primary keys" "two-pub rejection counts the keys"
assert_fails "unpinned signer rejected with pub+sec file" verify_signature "$WORK/gx1" "$TMP/mixed_sec.asc" "$TMP/SHA512SUMS" "$TMP/SHA512SUMS.evil.asc"
assert_contains "$( (verify_signature "$WORK/gx2b" "$TMP/two_pub.asc" "$TMP/SHA512SUMS" "$TMP/SHA512SUMS.evil.asc") 2>&1)" "expected $VERIFY_KEY_FPR" "unpinned signer failure names the pin"
assert_fails "unpinned signer rejected with two-pub file" verify_signature "$WORK/gx2" "$TMP/two_pub.asc" "$TMP/SHA512SUMS" "$TMP/SHA512SUMS.evil.asc"
(verify_signature "$WORK/gx3" "$TMP/two_pub.asc" "$TMP/SHA512SUMS" "$TMP/SHA512SUMS.asc") >/dev/null 2>&1; assert_eq "0" "$?" "pinned signer still verifies when extra public key is present"
cp "$TMP/SHA512SUMS.asc" "$TMP/SHA512SUMS.asc.good"
cp "$TMP/SHA512SUMS.evil.asc" "$TMP/SHA512SUMS.asc"
assert_fails "verify_release rejects attacker-signed sums with pub+sec KEY_FILE" env KEY_FILE="$TMP/mixed_sec.asc" VERIFY_KEY_FPR="$TEST_FPR" bash -c 'source "$1"; verify_release "$2" "$3"' _ "$ROOT/thunderbird_installer.sh" "$TMP" "$REL"
assert_fails "verify_release rejects attacker-signed sums with two-pub KEY_FILE" env KEY_FILE="$TMP/two_pub.asc" VERIFY_KEY_FPR="$TEST_FPR" bash -c 'source "$1"; verify_release "$2" "$3"' _ "$ROOT/thunderbird_installer.sh" "$TMP" "$REL"
assert_fails "verify_release rejects attacker-signed sums with attacker-only KEY_FILE" env KEY_FILE="$TMP/attacker_pub.asc" VERIFY_KEY_FPR="$TEST_FPR" bash -c 'source "$1"; verify_release "$2" "$3"' _ "$ROOT/thunderbird_installer.sh" "$TMP" "$REL"
mv "$TMP/SHA512SUMS.asc.good" "$TMP/SHA512SUMS.asc"
for _h in "$KEYHOME" "$BHOME" "$WORK"/gh* "$WORK"/gx*; do
  [[ -d $_h ]] && GNUPGHOME=$_h gpgconf --kill all >/dev/null 2>&1
done
unset _h
AGENTS_NEW=$(comm -13 <(printf '%s\n' "$AGENTS_BEFORE") <(pgrep -a gpg-agent | sort))
assert_eq "" "$AGENTS_NEW" "test block leaves no gpg-agent behind"
unset KEY_FILE
rm -rf "$TMP" "$KEYHOME" "$BHOME" "$WORK"

T6=$(mktemp -d)
T=$T6
OLD_PATH=$PATH
mkdir -p "$T/shimbin"
printf '#!/bin/sh\necho hit >>"%s/menus-shim-log"\n' "$T" >"$T/shimbin/update-menus"; chmod +x "$T/shimbin/update-menus"
PATH="$T/shimbin:$PATH"
assert_eq "$T/shimbin/update-menus" "$(command -v update-menus)" "update-menus resolves to the test shim, not the host tool"
mkdir -p "$T/opt/thunderbird" "$T/new"; echo old > "$T/opt/thunderbird/marker"; echo new > "$T/new/marker"
SUDO=()
swap_install "$T/new" "$T/opt/thunderbird"
assert_eq "new" "$(cat "$T/opt/thunderbird/marker")" "swap installs new tree"
assert_eq "old" "$(cat "$T/opt/thunderbird.previous/marker")" "previous kept during swap"
finalize_install "$T/opt/thunderbird"
assert_fails "previous removed on finalize" test -e "$T/opt/thunderbird.previous"
assert_fails "failed swap restores previous" swap_install "$T/missing" "$T/opt/thunderbird"
assert_eq "new" "$(cat "$T/opt/thunderbird/marker")" "restored tree intact"
assert_fails "restore leaves no previous behind" test -e "$T/opt/thunderbird.previous"
mkdir -p "$T/opt/fresh-src"; echo f > "$T/opt/fresh-src/marker"
swap_install "$T/opt/fresh-src" "$T/opt/fresh"
assert_eq "f" "$(cat "$T/opt/fresh/marker")" "swap works when no target exists"
assert_fails "no previous when target was absent" test -e "$T/opt/fresh.previous"
mkdir -p "$T/opt/stale.previous" "$T/opt/stale" "$T/stale-new"; echo s > "$T/opt/stale.previous/leftover"; echo n > "$T/stale-new/marker"
swap_install "$T/stale-new" "$T/opt/stale"
assert_fails "stale previous is replaced, not nested" test -e "$T/opt/stale.previous/stale"
assert_eq "n" "$(cat "$T/opt/stale/marker")" "swap over stale previous installs new tree"

mkdir -p "$T/opt/orphan.previous" "$T/orphan-new"; echo lastgood >"$T/opt/orphan.previous/marker"; echo n >"$T/orphan-new/marker"
swap_install "$T/orphan-new" "$T/opt/orphan"
assert_eq "n" "$(cat "$T/opt/orphan/marker")" "swap with orphan previous installs new tree"
assert_eq "lastgood" "$(cat "$T/opt/orphan.previous/marker")" "orphan previous is recovered and kept as previous"
assert_fails "failed swap with orphan previous restores the last good tree" swap_install "$T/missing" "$T/opt/orphan"
assert_eq "n" "$(cat "$T/opt/orphan/marker")" "orphan recovery: target intact after failed swap"
rm -rf "$T/opt/orphan.previous" "$T/opt/orphan"
mkdir -p "$T/opt/orphan2.previous" "$T/orphan2-new"; echo lastgood >"$T/opt/orphan2.previous/marker"
assert_fails "swap with orphan previous and missing source fails" swap_install "$T/missing" "$T/opt/orphan2"
assert_eq "lastgood" "$(cat "$T/opt/orphan2/marker")" "orphan previous survives a failed swap as the target"
assert_fails "orphan previous consumed by recovery" test -e "$T/opt/orphan2.previous"

# a failed move that leaves a partial target must not nest the restored tree
mkdir -p "$T/opt/part" "$T/part-new"; echo old >"$T/opt/part/marker"; echo new >"$T/part-new/marker"
(
  as_root() {
    if [[ $1 == mv && $4 == "$T/part-new" ]]; then
      mkdir -p "$5"; echo half >"$5/partial"; return 1
    fi
    "$@"
  }
  swap_install "$T/part-new" "$T/opt/part"
) >/dev/null 2>&1; assert_eq "1" "$?" "swap with failing staged move aborts"
assert_eq "old" "$(cat "$T/opt/part/marker")" "partial target removed and old tree restored"
assert_fails "partial file removed" test -e "$T/opt/part/partial"
assert_fails "restored tree is not nested" test -e "$T/opt/part/part.previous"
assert_fails "no previous left after partial-move failure" test -e "$T/opt/part.previous"
(
  as_root() {
    if [[ $1 == mv && $4 == "$T/part-new" ]]; then
      mkdir -p "$5"; echo half >"$5/partial"; return 1
    fi
    "$@"
  }
  swap_install "$T/part-new" "$T/opt/part-first"
) >/dev/null 2>&1
assert_fails "first-install partial target is removed" test -e "$T/opt/part-first"

as_root_log=$(SUDO=(echo); as_root mv a b)
assert_eq "mv a b" "$as_root_log" "as_root runs the command through SUDO"
assert_eq "ok" "$(SUDO=(); as_root printf ok)" "as_root works with empty SUDO"
assert_eq "+ mv a\ b c" "$(DRY_RUN=1 run mv 'a b' c)" "run prints quoted command under DRY_RUN"
assert_eq "ran" "$(DRY_RUN=0 run printf ran)" "run executes without DRY_RUN"
DRY_RUN=1 run touch "$T/dry-should-not-exist" >/dev/null
assert_fails "run does nothing under DRY_RUN" test -e "$T/dry-should-not-exist"
assert_eq "+ sudo mv a b" "$(DRY_RUN=1; SUDO=(sudo); run_root mv a b)" "run_root prefixes SUDO"

mkdir -p "$T/res"; printf 'Icon=thunderbird\nExec=thunderbird %%u\nExec=/opt/thunderbird/thunderbird -compose\n' > "$T/res/thunderbird.desktop"
printf 'Icon=thunderbird\nExec=thunderbird-esr %%u\nExec=/opt/thunderbird/thunderbird -compose\n' > "$T/res/thunderbird-esr.desktop"
THUNDERBIRD_INSTALL_DIR="$T/opt"; SCRIPT_DIR="$T" APPLICATIONS_DIR="$T/apps"; SUDO=(); install_desktop thunderbird
assert_contains "$(cat "$T/apps/thunderbird.desktop")" "Icon=$T/opt/thunderbird/chrome/icons/default/default128.png" "desktop icon rewritten"
assert_contains "$(cat "$T/apps/thunderbird.desktop")" "Exec=thunderbird %u" "desktop launcher line kept"
install_desktop thunderbird-esr
assert_contains "$(cat "$T/apps/thunderbird-esr.desktop")" "Icon=$T/opt/thunderbird-esr/chrome/icons/default/default128.png" "esr desktop icon uses esr dir"
assert_contains "$(cat "$T/apps/thunderbird-esr.desktop")" "Exec=$T/opt/thunderbird-esr/thunderbird -compose" "compose action points at channel dir"
assert_not_contains "$(cat "$T/apps/thunderbird-esr.desktop")" "/opt/thunderbird/thunderbird" "no hardcoded /opt/thunderbird left"
rm -rf "$T/apps"
assert_fails "install_desktop dies with no local file and no network" env NO_NETWORK=1 APPLICATIONS_DIR="$T/apps2" bash -c 'source "$1"; SCRIPT_DIR="$2"; SUDO=(); install_desktop thunderbird' _ "$ROOT/thunderbird_installer.sh" "$T/noscript"
assert_fails "install_desktop dies when fallback fetch fails" env NO_NETWORK=0 APPLICATIONS_DIR="$T/apps2" bash -c 'source "$1"; SCRIPT_DIR="$2"; SUDO=(); curl() { return 22; }; install_desktop thunderbird' _ "$ROOT/thunderbird_installer.sh" "$T/noscript"
assert_fails "failed desktop fallback writes nothing" test -e "$T/apps2/thunderbird.desktop"
(NO_NETWORK=0 APPLICATIONS_DIR="$T/apps3" THUNDERBIRD_INSTALL_DIR="$T/opt" bash -c 'source "$1"; SCRIPT_DIR="$2"; SUDO=(); curl() { printf "Icon=thunderbird\nExec=remote\n"; }; install_desktop thunderbird' _ "$ROOT/thunderbird_installer.sh" "$T/noscript") >/dev/null 2>&1
assert_contains "$(cat "$T/apps3/thunderbird.desktop" 2>/dev/null)" "Exec=remote" "install_desktop falls back to remote copy"
assert_contains "$(cat "$T/apps3/thunderbird.desktop" 2>/dev/null)" "Icon=$T/opt/thunderbird/chrome" "fallback copy gets icon rewritten"
SCRIPT_DIR="$T" APPLICATIONS_DIR="$T/apps4"
(update-menus() { : >"$T/menus-ran"; }; install_desktop thunderbird) >/dev/null 2>&1
assert_ok "update-menus runs when available" test -e "$T/menus-ran"
mkdir -p "$T/pathbin"; for _b in tee mkdir cat; do ln -s "$(command -v $_b)" "$T/pathbin/$_b"; done; unset _b
# shellcheck disable=SC2123 # intentional: restrict PATH inside this subshell only
(PATH="$T/pathbin"; APPLICATIONS_DIR="$T/apps5"; install_desktop thunderbird) >/dev/null 2>&1
assert_ok "update-menus shim (not the host tool) was used by earlier runs" test -s "$T/menus-shim-log"
assert_ok "install_desktop succeeds without update-menus" test -s "$T/apps5/thunderbird.desktop"

assert_eq "1" "$(
  curl() { printf '%s' "$*" >"$T/curl-args"; printf 'https://download-installer.cdn.mozilla.net/pub/thunderbird/releases/128.11.1esr/linux-x86_64/nb-NO/thunderbird-128.11.1esr.tar.bz2'; }
  NO_NETWORK=0; resolve_latest thunderbird-esr nb-NO; [[ $RESOLVED_VERSION == 128.11.1esr && $RESOLVED_RELPATH == linux-x86_64/nb-NO/thunderbird-128.11.1esr.tar.bz2 ]] && echo 1
)" "resolve_latest parses version and relpath"
assert_contains "$(cat "$T/curl-args")" "-sIL" "resolve_latest follows redirects with HEAD"
assert_contains "$(cat "$T/curl-args")" "product=thunderbird-esr-latest&os=linux64&lang=nb-NO" "resolve_latest uses the latest product URL"
assert_fails "resolve_latest dies offline" resolve_latest thunderbird en-US
assert_fails "resolve_latest dies on unexpected URL" bash -c 'source "$1"; NO_NETWORK=0; curl() { printf "https://example.com/oops"; }; resolve_latest thunderbird en-US' _ "$ROOT/thunderbird_installer.sh"
assert_fails "resolve_latest dies on empty URL" bash -c 'source "$1"; NO_NETWORK=0; curl() { :; }; resolve_latest thunderbird en-US' _ "$ROOT/thunderbird_installer.sh"
assert_fails "resolve_latest dies on locale mismatch" bash -c 'source "$1"; NO_NETWORK=0; curl() { printf "https://h/pub/thunderbird/releases/161.0/linux-x86_64/fr/thunderbird-161.0.tar.xz"; }; resolve_latest thunderbird en-US' _ "$ROOT/thunderbird_installer.sh"
assert_fails "resolve_latest dies on channel/version mismatch" bash -c 'source "$1"; NO_NETWORK=0; curl() { printf "https://h/pub/thunderbird/releases/161.0/linux-x86_64/en-US/thunderbird-161.0.tar.xz"; }; resolve_latest thunderbird-esr en-US' _ "$ROOT/thunderbird_installer.sh"
assert_fails "resolve_latest dies on foreign file name" bash -c 'source "$1"; NO_NETWORK=0; curl() { printf "https://h/pub/thunderbird/releases/161.0/linux-x86_64/en-US/evil.sh"; }; resolve_latest thunderbird en-US' _ "$ROOT/thunderbird_installer.sh"
assert_eq "200" "$(curl() { printf 200; }; NO_NETWORK=0; http_status https://x)" "http_status returns curl status"
assert_fails "http_status dies offline" http_status https://x

printf 'ID=debian\n' >"$T/os-debian"; printf 'ID=ubuntu\nID_LIKE=debian\n' >"$T/os-ubuntu"
printf 'ID="linuxmint"\nID_LIKE="ubuntu debian"\n' >"$T/os-mint"; printf 'ID=pop\nID_LIKE="ubuntu debian"\n' >"$T/os-pop"
printf 'ID=devuan\n' >"$T/os-devuan"; printf 'ID=pureos\n' >"$T/os-pureos"
printf 'ID=mychild\nID_LIKE="something ubuntu"\n' >"$T/os-child"
printf 'ID=fedora\nID_LIKE="rhel"\n' >"$T/os-fedora"; printf 'ID=arch\n' >"$T/os-arch"
for d in debian ubuntu mint pop devuan pureos child; do
  assert_eq "Debian" "$(OS_RELEASE_FILE="$T/os-$d" distro_group)" "distro_group: $d is Debian"
done
for d in fedora arch; do
  assert_eq "" "$(OS_RELEASE_FILE="$T/os-$d" distro_group)" "distro_group: $d is unsupported"
done
assert_eq "" "$(OS_RELEASE_FILE="$T/does-not-exist" distro_group)" "distro_group: missing file is unsupported"

assert_fails "install_prereqs dies on unsupported distro with missing tools" env OS_RELEASE_FILE="$T/os-fedora" bash -c 'source "$1"; have_cmd() { return 1; }; install_prereqs thunderbird linux-x86_64/en-US/thunderbird-161.0.tar.xz' _ "$ROOT/thunderbird_installer.sh"
out=$(OS_RELEASE_FILE="$T/os-fedora" bash -c 'source "$1"; have_cmd() { [[ $1 != xz ]]; }; install_prereqs thunderbird linux-x86_64/en-US/thunderbird-161.0.tar.xz' _ "$ROOT/thunderbird_installer.sh" 2>&1); assert_eq "1" "$?" "non-Debian: missing xz aborts"
assert_contains "$out" "missing prerequisites: xz" "non-Debian error names the missing tool"
out=$(OS_RELEASE_FILE="$T/os-fedora" bash -c 'source "$1"; SUDO=(false); have_cmd() { return 0; }; pkg_installed() { return 1; }; install_prereqs thunderbird linux-x86_64/en-US/thunderbird-161.0.tar.xz' _ "$ROOT/thunderbird_installer.sh" 2>&1); assert_eq "0" "$?" "non-Debian: nothing missing proceeds"
assert_eq "" "$out" "non-Debian with nothing missing prints nothing and runs no apt"
out=$(OS_RELEASE_FILE="$T/os-arch" bash -c 'source "$1"; NO_VERIFY=1; have_cmd() { [[ $1 != gpg ]]; }; install_prereqs thunderbird linux-x86_64/en-US/thunderbird-128.0esr.tar.bz2' _ "$ROOT/thunderbird_installer.sh" 2>&1); assert_eq "0" "$?" "non-Debian: gpg not needed under NO_VERIFY"
out=$(OS_RELEASE_FILE="$T/os-fedora" bash -c 'source "$1"; have_cmd() { [[ $1 != bzip2 ]]; }; install_prereqs thunderbird linux-x86_64/en-US/thunderbird-128.0esr.tar.bz2' _ "$ROOT/thunderbird_installer.sh" 2>&1); assert_eq "1" "$?" "non-Debian: missing bzip2 aborts for .bz2"
out=$(OS_RELEASE_FILE="$T/os-fedora" DRY_RUN=1 bash -c 'source "$1"; have_cmd() { return 1; }; install_prereqs thunderbird linux-x86_64/en-US/thunderbird-161.0.tar.xz' _ "$ROOT/thunderbird_installer.sh" 2>&1); assert_eq "0" "$?" "non-Debian dry run does not die on missing tools"
assert_contains "$out" "missing prerequisites" "non-Debian dry run warns about missing tools"
out=$(OS_RELEASE_FILE="$T/os-debian" DRY_RUN=1 SUDO=(sudo) bash -c 'source "$1"; SUDO=(sudo); pkg_installed() { return 1; }; install_prereqs thunderbird linux-x86_64/en-US/thunderbird-128.0esr.tar.bz2' _ "$ROOT/thunderbird_installer.sh")
assert_eq "+ sudo apt-get install -y menu debianutils gnupg bzip2" "$out" "install_prereqs plans apt incl. bzip2 and no xz-utils for .bz2"
out=$(OS_RELEASE_FILE="$T/os-debian" DRY_RUN=1 bash -c 'source "$1"; SUDO=(sudo); pkg_installed() { return 1; }; install_prereqs thunderbird linux-x86_64/en-US/thunderbird-161.0.tar.xz' _ "$ROOT/thunderbird_installer.sh")
assert_eq "+ sudo apt-get install -y menu debianutils gnupg xz-utils" "$out" "install_prereqs adds xz-utils and omits bzip2 for .xz"
out=$(OS_RELEASE_FILE="$T/os-debian" DRY_RUN=1 bash -c 'source "$1"; SUDO=(sudo); pkg_installed() { [[ $1 != gnupg ]]; }; install_prereqs thunderbird linux-x86_64/en-US/thunderbird-161.0.tar.xz' _ "$ROOT/thunderbird_installer.sh")
assert_eq "+ sudo apt-get install -y gnupg" "$out" "install_prereqs installs only missing packages"
out=$(OS_RELEASE_FILE="$T/os-debian" DRY_RUN=1 bash -c 'source "$1"; SUDO=(sudo); pkg_installed() { [[ $1 != xz-utils ]]; }; install_prereqs thunderbird linux-x86_64/en-US/thunderbird-161.0.tar.xz' _ "$ROOT/thunderbird_installer.sh")
assert_eq "+ sudo apt-get install -y xz-utils" "$out" "install_prereqs installs xz-utils when only it is missing"
out=$(OS_RELEASE_FILE="$T/os-debian" DRY_RUN=1 bash -c 'source "$1"; SUDO=(sudo); pkg_installed() { [[ $1 != xz-utils ]]; }; install_prereqs thunderbird linux-x86_64/en-US/thunderbird-128.0esr.tar.bz2' _ "$ROOT/thunderbird_installer.sh")
assert_eq "" "$out" "install_prereqs does not need xz-utils for .bz2"
out=$(OS_RELEASE_FILE="$T/os-debian" DRY_RUN=1 bash -c 'source "$1"; SUDO=(sudo); pkg_installed() { [[ $1 != bzip2 ]]; }; install_prereqs thunderbird linux-x86_64/en-US/thunderbird-161.0.tar.xz' _ "$ROOT/thunderbird_installer.sh")
assert_eq "" "$out" "install_prereqs does not need bzip2 for .xz"
out=$(OS_RELEASE_FILE="$T/os-debian" DRY_RUN=1 bash -c 'source "$1"; SUDO=(sudo); pkg_installed() { return 0; }; install_prereqs thunderbird linux-x86_64/en-US/thunderbird-161.0.tar.xz' _ "$ROOT/thunderbird_installer.sh")
assert_eq "" "$out" "install_prereqs does nothing when all present"
assert_fails "install_prereqs dies when apt fails" env OS_RELEASE_FILE="$T/os-debian" bash -c 'source "$1"; SUDO=(false); pkg_installed() { return 1; }; install_prereqs thunderbird linux-x86_64/en-US/thunderbird-161.0.tar.xz' _ "$ROOT/thunderbird_installer.sh"

# install_channel end to end against a fake mirror and temp dirs
TB_ARCH=linux-x86_64/en-US/thunderbird-161.0.tar.xz
mkdir -p "$T/mirror/tb/thunderbird/chrome/icons/default" "$T/mirror/$(dirname "$TB_ARCH")"
printf '#!/bin/sh\necho thunderbird\n' >"$T/mirror/tb/thunderbird/thunderbird"; chmod +x "$T/mirror/tb/thunderbird/thunderbird"
printf '[App]\nName=Thunderbird\n' >"$T/mirror/tb/thunderbird/application.ini"
tar -C "$T/mirror/tb" -cJf "$T/mirror/$TB_ARCH" thunderbird
(cd "$T/mirror" && sha512sum "$TB_ARCH" >SHA512SUMS); : >"$T/mirror/SHA512SUMS.asc"
mkdir -p "$T/mirror-noini/thunderbird"; cp "$T/mirror/tb/thunderbird/thunderbird" "$T/mirror-noini/thunderbird/"
mkdir -p "$T/mirror-noexec/thunderbird"; printf 'x' >"$T/mirror-noexec/thunderbird/thunderbird"; cp "$T/mirror/tb/thunderbird/application.ini" "$T/mirror-noexec/thunderbird/"

ic_env() {
  rm -rf "$T/ic"; mkdir -p "$T/ic/tmp" "$T/ic/inst" "$T/ic/bin" "$T/ic/apps"
  : >"$T/ic/log"
}
ic_call() {
  # runs install_channel in a subshell with all externals stubbed; $ICSRC is the archive served for the download
  (
    export TMPDIR="$T/ic/tmp" THUNDERBIRD_INSTALL_DIR="$T/ic/inst" BIN_DIR="$T/ic/bin" APPLICATIONS_DIR="$T/ic/apps"
    export NO_NETWORK=${ICNET:-0} NO_VERIFY=${ICNV:-1} SCRIPT_DIR="$ROOT" ARCH=${ARCH:-x86_64}
    SUDO=(sudo_stub)
    sudo_stub() {
      printf 'sudo %s\n' "$*" >>"$T/ic/log"
      [[ $1 == chown ]] && { [[ ${ICFAIL:-} == chown ]] && return 1; return 0; }
      [[ $1 == ln && ${ICFAIL:-} == ln ]] && return 1
      "$@"
    }
    if [[ ${ICFAIL:-} == desktop ]]; then
      install_desktop() { printf 'partial\n' >"$APPLICATIONS_DIR/$1.desktop"; return 1; }
    fi
    curl() {
      local out='' prev='' a
      for a in "$@"; do [[ $prev == -o ]] && out=$a; prev=$a; done
      printf 'curl %s\n' "$*" >>"$T/ic/log"
      [[ -n $out ]] || return 22
      case $out in
        */SHA512SUMS) cp "${ICSUMS:-$T/mirror/SHA512SUMS}" "$out" ;;
        */SHA512SUMS.asc) cp "${ICASC:-/dev/null}" "$out" ;;
        *) cp "${ICSRC:-$T/mirror/$TB_ARCH}" "$out" ;;
      esac
    }
    http_status() {
      printf 'http_status %s\n' "$1" >>"$T/ic/log"
      case $1 in
        */SHA512SUMS) printf '%s' "${ICSUMSSTATUS:-200}" ;;
        *.tar.xz) printf '%s' "${ICXZ:-${ICSTATUS:-200}}" ;;
        *.tar.bz2) printf '%s' "${ICBZ2:-${ICSTATUS:-200}}" ;;
        *) printf '%s' "${ICSTATUS:-200}" ;;
      esac
    }
    if [[ -z ${ICREALSUMS:-} ]]; then
      fetch_sums() { printf 'fetch_sums %s %s\n' "$2" "$3" >>"$T/ic/log"; cp "${ICSUMS:-$T/mirror/SHA512SUMS}" "$1/SHA512SUMS"; cp "${ICASC:-/dev/null}" "$1/SHA512SUMS.asc"; }
    fi
    if [[ -n ${ICTRACEVERIFY:-} ]]; then
      verify_release() { printf 'verify_release %s\n' "$2" >>"$T/ic/log"; }
    fi
    resolve_latest() { printf 'resolve_latest %s %s\n' "$1" "$2" >>"$T/ic/log"; RESOLVED_VERSION=161.0; RESOLVED_RELPATH=$TB_ARCH; }
    install_prereqs() { printf 'install_prereqs %s %s\n' "$1" "$2" >>"$T/ic/log"; }
    install_channel "$@"
  )
}

ic_env
ic_call thunderbird 161.0 en-US >"$T/ic/out" 2>&1; assert_eq "0" "$?" "install_channel succeeds on a good release"
assert_ok "binary installed under THUNDERBIRD_INSTALL_DIR/channel" test -x "$T/ic/inst/thunderbird/thunderbird" -a -f "$T/ic/inst/thunderbird/application.ini"
assert_eq "$T/ic/inst/thunderbird/thunderbird" "$(readlink "$T/ic/bin/thunderbird")" "symlink points at installed binary"
assert_contains "$(cat "$T/ic/apps/thunderbird.desktop")" "Icon=$T/ic/inst/thunderbird/chrome/icons/default/default128.png" "desktop installed with icon path"
assert_fails "no previous left after success" test -e "$T/ic/inst/thunderbird.previous"
assert_eq "0" "$(find "$T/ic/tmp" -mindepth 1 | wc -l | tr -d ' ')" "staging removed after success"
assert_contains "$(cat "$T/ic/log")" "install_prereqs thunderbird linux-x86_64/en-US/thunderbird-161.0.tar.xz" "prereqs receive the resolved extension"
assert_contains "$(cat "$T/ic/log")" "https://download-installer.cdn.mozilla.net/pub/thunderbird/releases/161.0/linux-x86_64/en-US/thunderbird-161.0.tar.xz" "archive fetched from mirror base URL"
assert_contains "$(cat "$T/ic/log")" "--proto =https" "download restricted to https"
assert_contains "$(cat "$T/ic/log")" "http_status https://download-installer.cdn.mozilla.net" "HEAD check performed"
assert_not_contains "$(cat "$T/ic/log")" "resolve_latest" "explicit version does not resolve latest"
assert_eq "Installed Thunderbird 161.0 (en-US) to $T/ic/inst/thunderbird" "$(grep '^Installed' "$T/ic/out")" "final message names the explicit version, locale and target"

echo old >"$T/ic/inst/thunderbird/marker"
ic_call thunderbird 161.0 en-US >/dev/null 2>&1; assert_eq "0" "$?" "install_channel upgrades over an existing install"
assert_fails "upgrade replaced old tree" test -e "$T/ic/inst/thunderbird/marker"
assert_fails "upgrade finalizes previous" test -e "$T/ic/inst/thunderbird.previous"

ic_env
ic_call thunderbird latest en-US >/dev/null 2>&1; assert_eq "0" "$?" "install_channel latest succeeds"
assert_contains "$(cat "$T/ic/log")" "resolve_latest thunderbird en-US" "latest resolves the redirect"
assert_contains "$(cat "$T/ic/log")" "fetch_sums 161.0 en-US" "latest fetches sums for the resolved version"
ic_env
OUT=$(ic_call thunderbird latest en-US 2>&1)
assert_contains "$OUT" "Installed Thunderbird 161.0" "latest final message uses the redirect-resolved version, not 'latest'"
assert_not_contains "$OUT" "Installed Thunderbird latest" "final message never says 'latest'"

# no-verification-metadata path (release without SHA512SUMS, e.g. 31.3.0esr)
TB_BZ=linux-x86_64/en-US/thunderbird-31.3.0esr.tar.bz2
tar -C "$T/mirror/tb" -cjf "$T/old.tar.bz2" thunderbird
ic_env
OUT=$(ICNV=0 ICREALSUMS=1 ICSUMSSTATUS=404 ic_call thunderbird-esr 31.3.0esr en-US 2>&1); assert_eq "1" "$?" "explicit version without SHA512SUMS aborts without --no-verify"
assert_contains "$OUT" "no verification metadata for 31.3.0esr" "no-sums abort names the version"
assert_not_contains "$(cat "$T/ic/log")" "curl -fL" "no-sums abort downloads no archive"
assert_eq "0" "$(find "$T/ic/inst" "$T/ic/bin" "$T/ic/apps" -mindepth 1 | wc -l | tr -d ' ')" "no-sums abort installs nothing"
assert_eq "0" "$(find "$T/ic/tmp" -mindepth 1 | wc -l | tr -d ' ')" "no-sums abort leaves no staging"
ic_env
OUT=$(ICTRACEVERIFY=1 ICSRC="$T/old.tar.bz2" ICREALSUMS=1 ICSUMSSTATUS=404 ICXZ=404 ICBZ2=200 ic_call thunderbird-esr 31.3.0esr en-US 2>&1); assert_eq "0" "$?" "--no-verify installs a release without SHA512SUMS"
assert_contains "$(cat "$T/ic/log")" "http_status https://download-installer.cdn.mozilla.net/pub/thunderbird/releases/31.3.0esr/linux-x86_64/en-US/thunderbird-31.3.0esr.tar.xz" "no-sums path probes .tar.xz first"
assert_contains "$(cat "$T/ic/log")" "curl -fL --proto =https -o $T/ic/tmp/" "no-sums path downloads the archive"
assert_contains "$(grep '^curl -fL' "$T/ic/log")" "/31.3.0esr/linux-x86_64/en-US/thunderbird-31.3.0esr.tar.bz2" "no-sums path falls back to .tar.bz2"
assert_contains "$(cat "$T/ic/log")" "install_prereqs thunderbird-esr $TB_BZ" "no-sums path passes the probed .bz2 to prereqs"
assert_not_contains "$(cat "$T/ic/log")" "verify_release" "no-sums path does not call verify_release"
assert_not_contains "$(cat "$T/ic/log")" "/SHA512SUMS.asc" "no-sums path fetches no signature"
assert_contains "$OUT" "WITHOUT any signature or checksum verification" "no-sums path warns loudly"
assert_ok "no-sums path installs the binary" test -x "$T/ic/inst/thunderbird-esr/thunderbird"
assert_contains "$OUT" "Installed Thunderbird 31.3.0esr (en-US) to $T/ic/inst/thunderbird-esr" "no-sums final message names the version"
ic_env
OUT=$(ICREALSUMS=1 ICSUMSSTATUS=404 ICXZ=404 ICBZ2=404 ic_call thunderbird-esr 31.3.0esr en-US 2>&1); assert_eq "1" "$?" "no-sums path with no archive aborts"
assert_contains "$OUT" "31.3.0esr" "no-archive abort names the version"
assert_eq "0" "$(find "$T/ic/inst" -mindepth 1 | wc -l | tr -d ' ')" "no-archive abort installs nothing"
ic_env
OUT=$(ICNV=0 ICREALSUMS=1 ICSUMSSTATUS=404 ic_call thunderbird-esr latest en-US 2>&1); assert_eq "1" "$?" "latest without SHA512SUMS aborts without --no-verify"
assert_contains "$OUT" "no verification metadata for 161.0" "latest no-sums abort names the resolved version"
ic_env
OUT=$(ICTRACEVERIFY=1 ICREALSUMS=1 ICSUMSSTATUS=404 ic_call thunderbird latest en-US 2>&1); assert_eq "0" "$?" "latest without SHA512SUMS installs under --no-verify"
assert_contains "$(grep '^curl -fL' "$T/ic/log")" "/161.0/linux-x86_64/en-US/thunderbird-161.0.tar.xz" "latest no-sums uses the redirect relpath"
assert_not_contains "$(cat "$T/ic/log")" "verify_release" "latest no-sums does not call verify_release"
ic_env
OUT=$(ICTRACEVERIFY=1 ICREALSUMS=1 ic_call thunderbird 161.0 en-US 2>&1); assert_eq "0" "$?" "sums present + --no-verify still installs"
assert_contains "$(cat "$T/ic/log")" "verify_release $TB_ARCH" "sums present + --no-verify still calls verify_release (checksum enforced)"
# only 404 means "no sums": any other SHA512SUMS status aborts, even under --no-verify
for st in 503 000 429; do
  for ver in 161.0 latest; do
    for nv in 1 0; do
      ic_env
      OUT=$(ICNV=$nv ICTRACEVERIFY=1 ICREALSUMS=1 ICSUMSSTATUS=$st ic_call thunderbird "$ver" en-US 2>&1); assert_eq "1" "$?" "sums HTTP $st aborts ($ver, NO_VERIFY=$nv)"
      assert_contains "$OUT" "cannot fetch SHA512SUMS for 161.0: HTTP $st; try again" "sums HTTP $st error names the status ($ver, NO_VERIFY=$nv)"
      assert_not_contains "$OUT" "no verification metadata" "sums HTTP $st is not treated as missing metadata ($ver, NO_VERIFY=$nv)"
      assert_not_contains "$OUT" "WITHOUT any signature" "sums HTTP $st never skips verification ($ver, NO_VERIFY=$nv)"
      assert_not_contains "$(cat "$T/ic/log")" "curl -fL" "sums HTTP $st downloads no archive ($ver, NO_VERIFY=$nv)"
      assert_eq "0" "$(find "$T/ic/inst" "$T/ic/bin" "$T/ic/apps" -mindepth 1 | wc -l | tr -d ' ')" "sums HTTP $st installs nothing ($ver, NO_VERIFY=$nv)"
      assert_eq "0" "$(find "$T/ic/tmp" -mindepth 1 | wc -l | tr -d ' ')" "sums HTTP $st leaves no staging ($ver, NO_VERIFY=$nv)"
    done
  done
done

# signature verification ON end to end (test key pinned via VERIFY_KEY_FPR)
ICKEYHOME=$(mktemp -d); chmod 700 "$ICKEYHOME"
GNUPGHOME=$ICKEYHOME gpg --batch --pinentry-mode loopback --passphrase '' --quick-gen-key 'IC Test <ic@example.invalid>' ed25519 sign 0 >/dev/null 2>&1
GNUPGHOME=$ICKEYHOME gpg --armor --export >"$T/ic-key.asc" 2>/dev/null
IC_FPR=$(GNUPGHOME=$ICKEYHOME gpg --with-colons --list-keys 2>/dev/null | awk -F: '/^fpr:/ { print $10; exit }')
GNUPGHOME=$ICKEYHOME gpg --batch --detach-sign -o "$T/mirror/SHA512SUMS.sig" "$T/mirror/SHA512SUMS" 2>/dev/null
ic_env
OUT=$(KEY_FILE="$T/ic-key.asc" VERIFY_KEY_FPR=$IC_FPR ICNV=0 ICASC="$T/mirror/SHA512SUMS.sig" ic_call thunderbird 161.0 en-US 2>&1); assert_eq "0" "$?" "verified install succeeds with a pinned key and valid signature"
assert_not_contains "$OUT" "NO_VERIFY" "verified install prints no skip warning"
assert_ok "verified install installs the binary" test -x "$T/ic/inst/thunderbird/thunderbird"
ic_env
OUT=$(KEY_FILE="$T/ic-key.asc" VERIFY_KEY_FPR=$IC_FPR ICNV=0 ic_call thunderbird 161.0 en-US 2>&1); assert_eq "1" "$?" "verified install aborts on a bad signature"
assert_contains "$OUT" "signature verification failed" "bad-signature abort names the step"
assert_fails "bad-signature abort installs nothing" test -e "$T/ic/inst/thunderbird"
GNUPGHOME=$ICKEYHOME gpgconf --kill all >/dev/null 2>&1
rm -rf "$ICKEYHOME"; unset ICKEYHOME IC_FPR

ic_env; mkdir -p "$T/ic/inst/thunderbird"; echo keep >"$T/ic/inst/thunderbird/marker"
printf '0000  %s\n' "$TB_ARCH" >"$T/bad-sums"
ICSUMS="$T/bad-sums" ic_call thunderbird 161.0 en-US >/dev/null 2>&1; assert_eq "1" "$?" "checksum mismatch aborts install"
assert_eq "keep" "$(cat "$T/ic/inst/thunderbird/marker")" "existing install untouched on checksum failure"
assert_eq "0" "$(find "$T/ic/tmp" -mindepth 1 | wc -l | tr -d ' ')" "staging removed after failure"
assert_fails "no symlink after failed verify" test -e "$T/ic/bin/thunderbird"

ic_env
ICSTATUS=404 ic_call thunderbird 161.0 en-US >"$T/ic/out" 2>&1; assert_eq "1" "$?" "HEAD 404 aborts install"
assert_contains "$(cat "$T/ic/out")" "404" "HEAD failure reports the status"
assert_not_contains "$(cat "$T/ic/log")" "curl -fL" "no download after failed HEAD"

for bad in noini noexec; do
  ic_env; mkdir -p "$T/ic/inst/thunderbird"; echo keep >"$T/ic/inst/thunderbird/marker"
  tar -C "$T/mirror-$bad" -cJf "$T/bad-$bad.tar.xz" thunderbird
  (cd "$T" && mkdir -p "badsums-$bad/$(dirname "$TB_ARCH")" && cp "bad-$bad.tar.xz" "badsums-$bad/$TB_ARCH" && cd "badsums-$bad" && sha512sum "$TB_ARCH" >SHA512SUMS)
  ICSRC="$T/bad-$bad.tar.xz" ICSUMS="$T/badsums-$bad/SHA512SUMS" ic_call thunderbird 161.0 en-US >"$T/ic/out" 2>&1; assert_eq "1" "$?" "install_channel rejects archive ($bad)"
  assert_eq "keep" "$(cat "$T/ic/inst/thunderbird/marker")" "existing install untouched ($bad)"
  assert_eq "0" "$(find "$T/ic/tmp" -mindepth 1 | wc -l | tr -d ' ')" "staging removed ($bad)"
done

for failstep in chown ln desktop; do
  ic_env
  ICFAIL=$failstep ic_call thunderbird 161.0 en-US >"$T/ic/out" 2>&1; assert_eq "1" "$?" "first install: $failstep failure aborts"
  assert_fails "first install ($failstep): no target left" test -e "$T/ic/inst/thunderbird"
  assert_fails "first install ($failstep): no previous left" test -e "$T/ic/inst/thunderbird.previous"
  assert_fails "first install ($failstep): no symlink left" test -L "$T/ic/bin/thunderbird"
  assert_fails "first install ($failstep): no desktop file left" test -e "$T/ic/apps/thunderbird.desktop"
  assert_eq "0" "$(find "$T/ic/tmp" -mindepth 1 | wc -l | tr -d ' ')" "first install ($failstep): staging removed"
  assert_contains "$(cat "$T/ic/out")" "restored" "first install ($failstep): error says state was restored"

  ic_env; mkdir -p "$T/ic/inst/thunderbird" "$T/ic/oldlink"; echo keep >"$T/ic/inst/thunderbird/marker"
  ln -s "$T/ic/oldlink" "$T/ic/bin/thunderbird"; printf 'olddesktop\n' >"$T/ic/apps/thunderbird.desktop"
  ICFAIL=$failstep ic_call thunderbird 161.0 en-US >"$T/ic/out" 2>&1; assert_eq "1" "$?" "upgrade: $failstep failure aborts"
  assert_eq "keep" "$(cat "$T/ic/inst/thunderbird/marker")" "upgrade ($failstep): old tree restored"
  assert_fails "upgrade ($failstep): new tree gone" test -e "$T/ic/inst/thunderbird/application.ini"
  assert_fails "upgrade ($failstep): no previous residue" test -e "$T/ic/inst/thunderbird.previous"
  assert_eq "$T/ic/oldlink" "$(readlink "$T/ic/bin/thunderbird")" "upgrade ($failstep): old symlink restored"
  assert_eq "olddesktop" "$(cat "$T/ic/apps/thunderbird.desktop")" "upgrade ($failstep): old desktop file restored"
  assert_contains "$(cat "$T/ic/log")" "sudo cp -a --no-preserve=ownership -- $T/ic/tmp/" "upgrade ($failstep): restore does not keep the invoking user's ownership"
  assert_not_contains "$(grep '^sudo cp' "$T/ic/log")" "sudo cp -a -- " "upgrade ($failstep): no ownership-preserving restore"
  assert_eq "0" "$(find "$T/ic/tmp" -mindepth 1 | wc -l | tr -d ' ')" "upgrade ($failstep): staging removed"
done
ic_env; mkdir -p "$T/ic/inst/thunderbird"; echo keep >"$T/ic/inst/thunderbird/marker"
# shellcheck disable=SC2209 # ICFAIL is a per-call environment variable read by ic_call
ICFAIL=ln ic_call thunderbird 161.0 en-US >"$T/ic/out" 2>&1
assert_contains "$(cat "$T/ic/out")" "linking" "rollback error names the failed step (symlink)"
ic_env
# shellcheck disable=SC2209 # ICFAIL is a per-call environment variable read by ic_call
ICFAIL=chown ic_call thunderbird 161.0 en-US >"$T/ic/out" 2>&1
assert_contains "$(cat "$T/ic/out")" "ownership" "rollback error names the failed step (chown)"
ic_env
# shellcheck disable=SC2209 # ICFAIL is a per-call environment variable read by ic_call
ICFAIL=desktop ic_call thunderbird 161.0 en-US >"$T/ic/out" 2>&1
assert_contains "$(cat "$T/ic/out")" "desktop file" "rollback error names the failed step (desktop)"
ic_env; mkdir -p "$T/ic/inst/thunderbird"; echo keep >"$T/ic/inst/thunderbird/marker"
ic_call thunderbird 161.0 en-US >/dev/null 2>&1; assert_eq "0" "$?" "upgrade after rollback tests still succeeds"
assert_fails "success leaves no previous residue" test -e "$T/ic/inst/thunderbird.previous"
assert_ok "success installs new tree" test -x "$T/ic/inst/thunderbird/thunderbird"

ic_env; mkdir -p "$T/ic/inst/thunderbird.previous"; echo lastgood >"$T/ic/inst/thunderbird.previous/marker"
# shellcheck disable=SC2209 # ICFAIL is a per-call environment variable read by ic_call
ICFAIL=ln ic_call thunderbird 161.0 en-US >"$T/ic/out" 2>&1; assert_eq "1" "$?" "orphan previous: post-swap failure aborts"
assert_eq "lastgood" "$(cat "$T/ic/inst/thunderbird/marker" 2>/dev/null)" "orphan previous: last good tree is back in place"
assert_fails "orphan previous: no new tree left" test -e "$T/ic/inst/thunderbird/application.ini"
assert_fails "orphan previous: no previous residue" test -e "$T/ic/inst/thunderbird.previous"

ic_env
ARCH=aarch64 ic_call thunderbird 161.0 en-US >/dev/null 2>&1; assert_eq "1" "$?" "install_channel refuses non-x86_64"
assert_eq "0" "$(find "$T/ic/tmp" -mindepth 1 | wc -l | tr -d ' ')" "arch refusal creates no staging"
ic_call thunderbird ../../x en-US >/dev/null 2>&1; assert_eq "1" "$?" "install_channel rejects a bad version"
ic_call thunderbird 161.0 ../x >/dev/null 2>&1; assert_eq "1" "$?" "install_channel rejects a bad locale"
ic_call nightly 161.0 en-US >/dev/null 2>&1; assert_eq "1" "$?" "install_channel rejects an unknown channel"
assert_eq "0" "$(find "$T/ic/inst" "$T/ic/bin" "$T/ic/apps" -mindepth 1 | wc -l | tr -d ' ')" "rejected input writes nothing"

ic_env
OUT=$(DRY_RUN=1 ic_call thunderbird 161.0 en-US 2>&1); assert_eq "0" "$?" "dry-run install_channel exits 0"
assert_contains "$OUT" "curl -fL --proto =https" "dry-run prints the curl download"
assert_contains "$OUT" "mv -T -- $T/ic/tmp/" "dry-run prints the mv swap from staging"
assert_contains "$OUT" "SHA512SUMS" "dry-run prints the planned SHA512SUMS download"
assert_contains "$OUT" "thunderbird-161.0.tar.xz" "dry-run prints the archive for an explicit version"
assert_not_contains "$(cat "$T/ic/log")" "fetch_sums" "dry-run explicit version fetches no sums"
assert_not_contains "$(cat "$T/ic/log")" "http_status" "dry-run makes no HEAD request"
assert_contains "$OUT" "/unpacked/thunderbird $T/ic/inst/thunderbird" "dry-run swap targets the channel dir"
assert_contains "$OUT" "ln -sfn $T/ic/inst/thunderbird/thunderbird $T/ic/bin/thunderbird" "dry-run prints the symlink"
assert_contains "$OUT" "tar -xf" "dry-run prints the extraction"
assert_fails "dry-run creates no target directory" test -e "$T/ic/inst/thunderbird"
assert_fails "dry-run creates no symlink" test -e "$T/ic/bin/thunderbird"
assert_fails "dry-run installs no desktop file" test -e "$T/ic/apps/thunderbird.desktop"
assert_not_contains "$(cat "$T/ic/log")" "curl " "dry-run never downloads the archive"
assert_not_contains "$(cat "$T/ic/log")" "sudo " "dry-run runs nothing privileged"
assert_eq "0" "$(find "$T/ic/tmp" -mindepth 1 | wc -l | tr -d ' ')" "dry-run leaves no staging"
ic_env
OUT=$(ICNET=1 DRY_RUN=1 ic_call thunderbird 161.0 en-US 2>&1); assert_eq "0" "$?" "dry-run explicit version works with NO_NETWORK=1"
assert_not_contains "$(cat "$T/ic/log")" "fetch_sums" "offline dry-run fetches no sums"
assert_eq "0" "$(find "$T/ic/tmp" -mindepth 1 | wc -l | tr -d ' ')" "offline dry-run creates no staging"
ic_env
OUT=$(ICNET=1 VERSIONS_FILE="$ROOT/tests/fixtures/thunderbird_versions.json" DRY_RUN=1 ic_call thunderbird latest en-US 2>&1); assert_eq "0" "$?" "dry-run latest exits 0 offline"
assert_contains "$OUT" "thunderbird-161.0.tar.xz" "dry-run latest names the archive from the JSON version"
assert_contains "$OUT" "product=thunderbird-latest&os=linux64&lang=en-US" "dry-run latest prints the latest URL"
assert_not_contains "$(cat "$T/ic/log")" "resolve_latest" "dry-run latest does not resolve the redirect"
assert_not_contains "$(cat "$T/ic/log")" "http_status" "dry-run latest makes no HEAD request"
assert_not_contains "$(cat "$T/ic/log")" "fetch_sums" "dry-run latest fetches no sums"
assert_fails "dry-run latest creates no target" test -e "$T/ic/inst/thunderbird"

PATH=$OLD_PATH
unset OLD_PATH
rm -rf "$T6"
unset T T6

T7=$(mktemp -d)
OLD7=("$THUNDERBIRD_INSTALL_DIR" "$BIN_DIR" "$APPLICATIONS_DIR")
OLD7_SUDO=("${SUDO[@]+"${SUDO[@]}"}")
for c in thunderbird thunderbird-esr thunderbird-beta; do
  valid_channel "$c"; assert_eq "0" "$?" "valid_channel accepts $c"
done
for c in "" ../victim ../../etc thunderbird/ Thunderbird thunderbird-nightly "thunderbird "; do
  valid_channel "$c"; assert_eq "1" "$?" "valid_channel rejects '$c'"
done

mkdir -p "$T7/opt/thunderbird" "$T7/opt/thunderbird.previous" "$T7/bin" "$T7/apps" "$T7/victim"
touch "$T7/bin/thunderbird" "$T7/apps/thunderbird.desktop" "$T7/opt/thunderbird/f" "$T7/victim/keep"
mkdir -p "$T7/opt/thunderbird-esr"
{
  THUNDERBIRD_INSTALL_DIR="$T7/opt" BIN_DIR="$T7/bin" APPLICATIONS_DIR="$T7/apps"; SUDO=(true)
  OUT=$(uninstall_channel ../victim 2>&1); assert_eq "1" "$?" "hostile channel exits 1"
  assert_not_contains "$OUT" "removed" "hostile channel removes nothing"
  assert_fails "hostile channel rejected" uninstall_channel ../victim
  assert_fails "empty channel rejected" uninstall_channel ""
  SUDO=()
  OUT=$(DRY_RUN=1 uninstall_channel thunderbird 2>&1); assert_eq "0" "$?" "dry-run uninstall exits 0"
  assert_contains "$OUT" "rm -rf -- $T7/opt/thunderbird" "dry-run prints the planned rm"
  assert_eq "yes" "$([[ -d $T7/opt/thunderbird && -e $T7/bin/thunderbird ]] && echo yes)" "dry-run removes nothing"
  OUT=$(uninstall_channel thunderbird 2>&1); assert_eq "0" "$?" "uninstall exits 0"
  assert_contains "$OUT" "removed $T7/bin/thunderbird" "reports removed symlink"
  assert_contains "$OUT" "removed $T7/opt/thunderbird.previous" "reports removed .previous"
  OUT=$(uninstall_channel thunderbird 2>&1); assert_eq "0" "$?" "second uninstall still exits 0"
  assert_contains "$OUT" "not installed $T7/opt/thunderbird" "reports missing path"
}
assert_fails "install dir removed" test -d "$T7/opt/thunderbird"
assert_fails "previous tree removed" test -d "$T7/opt/thunderbird.previous"
assert_fails "symlink removed" test -e "$T7/bin/thunderbird"
assert_fails "desktop removed" test -e "$T7/apps/thunderbird.desktop"
assert_eq "yes" "$([[ -d $T7/victim && -e $T7/victim/keep ]] && echo yes)" "victim directory untouched"
assert_eq "yes" "$([[ -d $T7/opt/thunderbird-esr ]] && echo yes)" "other channel untouched"

mkdir -p "$T7/bin" "$T7/apps" "$T7/opt/thunderbird-beta"; touch "$T7/bin/thunderbird-beta"
{
  THUNDERBIRD_INSTALL_DIR="$T7/opt" BIN_DIR="$T7/bin" APPLICATIONS_DIR="$T7/apps"; SUDO=(false)
  assert_fails "failed removal of an existing path fails" uninstall_channel thunderbird-beta
}
ln -s "$T7/nowhere" "$T7/bin/thunderbird-esr"
{
  THUNDERBIRD_INSTALL_DIR="$T7/opt" BIN_DIR="$T7/bin" APPLICATIONS_DIR="$T7/apps"; SUDO=()
  uninstall_channel thunderbird-esr >/dev/null 2>&1; assert_eq "0" "$?" "dangling symlink is removed"
}
assert_fails "dangling symlink gone" test -L "$T7/bin/thunderbird-esr"
THUNDERBIRD_INSTALL_DIR=${OLD7[0]} BIN_DIR=${OLD7[1]} APPLICATIONS_DIR=${OLD7[2]}
SUDO=("${OLD7_SUDO[@]+"${OLD7_SUDO[@]}"}")
rm -rf "$T7"
unset T7 OLD7 OLD7_SUDO

T8=$(mktemp -d)
OLD8_HOME=$HOME
mkdir -p "$T8/home/.thunderbird/abc.default" "$T8/absprofile"
echo 'user_pref("a", 1);' >"$T8/home/.thunderbird/abc.default/prefs.js"
echo x >"$T8/absprofile/prefs.js"
printf '[Profile0]\nName=default\nIsRelative=1\nPath=abc.default\nDefault=1\n' >"$T8/home/.thunderbird/profiles.ini"
printf '[Install123]\nDefault=abc.default\nLocked=1\n' >"$T8/home/.thunderbird/installs.ini"
printf '[General]\nVersion=2\n\n[Profile0]\nName=rel\nIsRelative=1\nPath=abc.default\n\n[Profile1]\nName=abs\nIsRelative=0\nPath=%s\n' "$T8/absprofile" >"$T8/abs.ini"
cp "$T8/abs.ini" "$T8/two.ini"

{
  date() { echo 2026-12-03_1200; }
  assert_eq "abc.default-2026-12-03_1200.tar.gz" "$(backup_name /x/y/abc.default)" "backup_name format"
  unset -f date
}
assert_contains "$(backup_name /x/abc.default)" "abc.default-" "backup_name uses real date"

PROFILE_PATH=''; PROFILE_ID=''
read_profile "$T8/home/.thunderbird/profiles.ini" </dev/null
assert_eq "$T8/home/.thunderbird/abc.default" "$PROFILE_PATH" "single relative profile resolved without prompt"
assert_eq "abc.default" "$PROFILE_ID" "single profile id"
PROFILE_PATH=''; PROFILE_ID=''
read_profile "$T8/abs.ini" < <(printf '1\n') 2>/dev/null
assert_eq "$T8/absprofile" "$PROFILE_PATH" "absolute profile path preserved"
assert_eq "absprofile" "$PROFILE_ID" "absolute profile id set"
PROFILE_PATH=''
read_profile "$T8/abs.ini" < <(printf '0\n') 2>/dev/null
assert_eq "$T8/abc.default" "$PROFILE_PATH" "relative profile resolves against ini dir"
assert_eq "1" "$(printf '9\n' | read_profile "$T8/two.ini" 2>/dev/null; echo $?)" "invalid profile selection fails"
assert_eq "1" "$(printf 'x\n' | read_profile "$T8/two.ini" 2>/dev/null; echo $?)" "non-numeric selection fails"
assert_eq "1" "$(read_profile "$T8/two.ini" 2>/dev/null </dev/null; echo $?)" "empty selection fails"
assert_eq "1" "$(read_profile "$T8/missing.ini" 2>/dev/null; echo $?)" "missing ini fails"

HOME=$T8/home
OUT=$(DRY_RUN=1 backup_profile "$T8/dest" 2>&1); assert_eq "0" "$?" "dry-run backup exits 0"
assert_contains "$OUT" "tar" "dry-run prints the planned tar"
assert_fails "dry-run creates no destination" test -e "$T8/dest"
assert_fails "dry-run copies nothing into the profile" test -e "$T8/home/.thunderbird/abc.default/installs.ini"

backup_profile "$T8/dest" >/dev/null 2>&1; assert_eq "0" "$?" "backup_profile exits 0"
archive=$(ls "$T8/dest"/abc.default-*.tar.gz)
assert_eq "yes" "$(tar -tzf "$archive" | grep -qx 'abc.default/prefs.js' && echo yes)" "archive member is relative"
assert_eq "" "$(tar -tzf "$archive" | grep -F "$T8" || true)" "archive holds no absolute paths"
assert_eq "yes" "$(tar -tzf "$archive" | grep -qx 'abc.default/installs.ini' && echo yes)" "archive holds installs.ini"
assert_eq "yes" "$(tar -tzf "$archive" | grep -qx 'abc.default/profiles.ini' && echo yes)" "archive holds profiles.ini"
assert_eq "yes" "$(test -f "$PROFILE_PATH/installs.ini" && echo yes)" "installs.ini kept under its real name"
assert_fails "no .bak copies" test -e "$PROFILE_PATH/installs.ini.bak"
assert_eq "$(basename "$PROFILE_PATH")" "$(backup_name "$PROFILE_PATH" | sed 's/-[0-9].*//')" "backup name uses profile id"
assert_eq "1" "$(ls -A "$T8/dest" | wc -l | tr -d ' ')" "no temp files left behind"

HOME=$T8/nohome
assert_fails "missing profiles.ini fails" backup_profile "$T8/dest2"
HOME=$T8/home
{
  tar() { return 2; }
  assert_fails "tar failure is fatal" backup_profile "$T8/dest3"
  unset -f tar
}
assert_eq "0" "$(ls -A "$T8/dest3" 2>/dev/null | wc -l | tr -d ' ')" "failed tar leaves no archive or temp file"
HOME=$OLD8_HOME
rm -rf "$T8"
unset T8 OLD8_HOME archive

# --- Task 9: parse_args and main dispatch ---
OLD9_DRY=$DRY_RUN OLD9_NV=$NO_VERIFY
parse_args -u -e; assert_eq "thunderbird-esr" "$CHANNEL" "-u -e targets esr"
assert_eq "uninstall" "$ACTION" "-u -e action is uninstall"
parse_args -e -u; assert_eq "thunderbird-esr" "$CHANNEL" "-e -u targets esr"
assert_eq "uninstall" "$ACTION" "-e -u action is uninstall"
parse_args -l; assert_eq "install" "$ACTION" "-l installs"
assert_eq "thunderbird" "$CHANNEL" "-l channel"
assert_eq "" "$REQUESTED_VERSION" "-l without version leaves it empty"
parse_args -l 161.0; assert_eq "161.0" "$REQUESTED_VERSION" "-l takes a version"
parse_args --thunderbird 161.0 --lang de; assert_eq "de" "$LANG_CODE" "--lang is recorded"
parse_args -e 153.8.0esr; assert_eq "thunderbird-esr" "$CHANNEL" "-e takes an esr version"
parse_args -b 162.0b3; assert_eq "thunderbird-beta" "$CHANNEL" "-b takes a beta version"
parse_args --beta; assert_eq "thunderbird-beta" "$CHANNEL" "--beta channel"
parse_args --esr; assert_eq "thunderbird-esr" "$CHANNEL" "--esr channel"
parse_args -l -l 161.0; assert_eq "161.0" "$REQUESTED_VERSION" "repeating a channel flag is allowed"
parse_args -l 161.0 --lang de --no-verify; assert_eq "1" "$NO_VERIFY" "--no-verify with install"; NO_VERIFY=$OLD9_NV
parse_args -rl 153.8.0esr; assert_eq "thunderbird-esr" "$CHANNEL" "-rl infers esr"
assert_eq "install" "$ACTION" "-rl is an install"
parse_args -rl 162.0b3; assert_eq "thunderbird-beta" "$CHANNEL" "-rl infers beta"
parse_args --release 161.0; assert_eq "thunderbird" "$CHANNEL" "-rl infers stable"
parse_args -e -rl 153.8.0esr; assert_eq "thunderbird-esr" "$CHANNEL" "-rl agrees with an explicit channel"
assert_fails "-rl mismatched channel" parse_args -l -rl 153.8.0esr
assert_fails "-rl invalid version" parse_args -rl banana
assert_fails "-rl menu without a tty" parse_args -rl </dev/null
assert_fails "-e -rl menu without a tty" parse_args -e -rl </dev/null
{
  stdin_is_tty() { return 0; }
  parse_args -e -rl; assert_eq "thunderbird-esr|1|install" "$CHANNEL|$PICK_VERSION|$ACTION" "-e -rl opens the esr menu"
  parse_args -rl -e; assert_eq "thunderbird-esr|1" "$CHANNEL|$PICK_VERSION" "-rl -e opens the esr menu"
  parse_args -rl -b; assert_eq "thunderbird-beta|1" "$CHANNEL|$PICK_VERSION" "-rl -b opens the beta menu"
  parse_args -rl; assert_eq "thunderbird|1|install" "$CHANNEL|$PICK_VERSION|$ACTION" "bare -rl opens the stable menu"
  parse_args -l -rl; assert_eq "thunderbird|1" "$CHANNEL|$PICK_VERSION" "-l -rl opens the stable menu"
  parse_args -e; assert_eq "thunderbird-esr|0" "$CHANNEL|$PICK_VERSION" "-e alone does not open the menu"
  assert_fails "-u -rl still rejected with a tty" parse_args -u -rl
  assert_fails "-u -e -rl still rejected with a tty" parse_args -u -e -rl
  assert_fails "-rl -e 162.0b3 is still a channel conflict" parse_args -rl -e 162.0b3
  assert_fails "-e -b -rl is still a channel conflict" parse_args -e -b -rl
  assert_fails "-bp -rl still rejected with a tty" parse_args -bp -rl
  unset -f stdin_is_tty
  stdin_is_tty() { [[ -t 0 ]]; }
}
assert_fails "-u without channel" parse_args -u
assert_fails "-u with a version" parse_args -u -l 161.0
assert_fails "-u with -rl menu" parse_args -u -rl
assert_fails "-u -l with -rl menu" parse_args -u -l -rl
assert_fails "-u with --lang" parse_args -u -l --lang de
assert_fails "-u with --no-verify" parse_args -u -l --no-verify
assert_fails "two channels" parse_args -l -e
assert_fails "two actions" parse_args -l --check
assert_fails "two actions: -u -bp" parse_args -u -l -bp
assert_fails "--check with --version" parse_args --check --version
assert_fails "-h with an install" parse_args -h -l
assert_fails "--version with an install" parse_args --version -e
assert_fails "--lang invalid" parse_args -l --lang si
assert_fails "--lang without a value" parse_args -l --lang
assert_fails "--lang swallowing a flag" parse_args -l --lang --dry-run
assert_fails "--lang without install" parse_args --check --lang de
assert_fails "--no-verify without install" parse_args --check --no-verify
assert_fails "version not matching channel" parse_args -l 153.8.0esr
assert_fails "esr rejects a stable version" parse_args -e 161.0
assert_fails "extra positional" parse_args -l 161.0 extra
assert_fails "positional alone" parse_args 161.0
assert_fails "unknown option" parse_args --nope
assert_fails "no args" parse_args
assert_fails "only --dry-run" parse_args --dry-run
assert_fails "-bp with a channel" parse_args -bp -l
assert_fails "-bp with -rl menu" parse_args -bp -rl
assert_fails "--check then -l" parse_args --check -l
assert_fails "-bp /x then -l" parse_args -bp /x -l
assert_fails "-bp with --lang" parse_args -bp --lang de
NO_VERIFY=1; parse_args -l; assert_eq "0" "$NO_VERIFY" "inherited NO_VERIFY is reset by parse_args"; NO_VERIFY=$OLD9_NV
NO_VERIFY=1; parse_args -u -e; assert_eq "0" "$NO_VERIFY" "inherited NO_VERIFY does not leak into uninstall"; NO_VERIFY=$OLD9_NV
NO_VERIFY=1; parse_args --check; assert_eq "0" "$NO_VERIFY" "inherited NO_VERIFY does not leak into check"; NO_VERIFY=$OLD9_NV
DRY_RUN=0
parse_args --dry-run -l --lang en-US; assert_eq "1" "$DRY_RUN" "dry-run flag"; DRY_RUN=0
parse_args -l --lang en-US --dry-run; assert_eq "1" "$DRY_RUN" "dry-run flag after the action"; DRY_RUN=0
parse_args -u -e --dry-run; assert_eq "1" "$DRY_RUN" "dry-run with uninstall"; DRY_RUN=0
parse_args -bp --dry-run; assert_eq "backup" "$ACTION" "-bp action"; assert_eq "1" "$DRY_RUN" "dry-run with backup"; DRY_RUN=0
parse_args -bp; assert_eq "" "$BACKUP_DEST" "-bp without dest"
parse_args -bp /tmp/x --dry-run; assert_eq "/tmp/x" "$BACKUP_DEST" "-bp takes a destination"; DRY_RUN=0
parse_args --dry-run -bp; assert_eq "" "$BACKUP_DEST" "-bp does not eat a flag"; DRY_RUN=0
parse_args --check; assert_eq "check" "$ACTION" "check action"
parse_args -h; assert_eq "help" "$ACTION" "help action"
parse_args --version; assert_eq "version" "$ACTION" "version action"
parse_args -l 161.0; assert_eq "" "$LANG_CODE" "parse_args resets LANG_CODE"
DRY_RUN=$OLD9_DRY NO_VERIFY=$OLD9_NV
assert_eq "" "$( (parse_args -l 161.0) 2>&1)" "parse_args prints nothing on success"

# main dispatch with stubbed actions
m9() { (
  install_channel() { printf 'install %s|%s|%s\n' "$@"; }
  uninstall_channel() { printf 'uninstall %s\n' "$@"; }
  backup_profile() { printf 'backup %s\n' "${1:-<default>}"; }
  main "$@"
) 2>&1 </dev/null; }
assert_eq "uninstall thunderbird-esr" "$(m9 -u -e)" "main -u -e"
assert_eq "uninstall thunderbird-esr" "$(m9 -e -u)" "main -e -u"
assert_eq "install thunderbird|161.0|en-US" "$(m9 -l 161.0)" "main install explicit version, default locale"
assert_eq "install thunderbird|161.0|de" "$(m9 --lang de -l 161.0)" "main install honours --lang"
assert_eq "install thunderbird-esr|153.8.0esr|en-US" "$(m9 -rl 153.8.0esr)" "main -rl infers channel"
assert_eq "backup <default>" "$(m9 -bp)" "main backup default dest"
assert_eq "backup /tmp/zz" "$(m9 -bp /tmp/zz)" "main backup dest"
out=$(m9 -l --lang en-US); assert_contains "$out" "install thunderbird|latest|en-US" "main -l installs latest"
assert_eq "1.1.0" "$(m9 --version)" "main --version"
assert_contains "$(m9 -h)" "Usage:" "main -h prints usage"
assert_eq "check" "$( (check_upstream() { echo check; }; main --check) 2>&1)" "main --check dispatches to check_upstream"
out=$( (VERSIONS_JSON=''; load_versions() { echo LOADED; }; m9 -l --lang en-US) 2>&1); assert_eq "install thunderbird|latest|en-US" "$out" "main latest install neither loads nor prints metadata"
assert_not_contains "$out" "Latest" "main prints no pre-redirect 'Latest' version line"
out=$( (export ARCH=aarch64; m9 -l --lang en-US) 2>&1); assert_eq "1" "$(printf '%s\n' "$out" | grep -c '^Error:')" "main install refuses non-x86_64"
assert_not_contains "$out" "install thunderbird" "arch refusal stops before installing"
out=$( (export ARCH=aarch64; choose_locale() { echo LOCALE_ASKED; }; load_versions() { echo META; }; m9 -l) 2>&1); assert_not_contains "$out" "LOCALE_ASKED" "arch check runs before the locale prompt"
assert_not_contains "$out" "META" "arch check runs before any metadata fetch"
assert_eq "1" "$(NO_VERIFY=1 bash -c 'source "$1"; install_channel() { printf "%s" "$NO_VERIFY"; }; main -l 161.0' _ "$ROOT/thunderbird_installer.sh" </dev/null 2>&1 | grep -c '^0$')" "main resets inherited NO_VERIFY before install"
out=$(m9 -l 161.0 -u 2>&1); assert_contains "$out" "Usage:" "usage printed on a conflicting action"
assert_not_contains "$out" "install thunderbird" "conflict runs nothing"
out=$(m9 -u -l 161.0 2>&1 | grep -c '^uninstall' || true); assert_eq "0" "$out" "uninstall with a version runs nothing"

# real script, offline
T9=$(mktemp -d "${TMPDIR:-/tmp}/t9.XXXXXX")
mkdir -p "$T9/opt/thunderbird-esr" "$T9/bin" "$T9/apps" "$T9/opt/thunderbird"
out=$(THUNDERBIRD_INSTALL_DIR="$T9/opt" BIN_DIR="$T9/bin" APPLICATIONS_DIR="$T9/apps" run_script --dry-run -u -e 2>&1 </dev/null); assert_eq "0" "$?" "script --dry-run -u -e exits 0"
assert_contains "$out" "thunderbird-esr" "dry-run uninstall names esr"
assert_eq "yes" "$([[ -d $T9/opt/thunderbird-esr && -d $T9/opt/thunderbird ]] && echo yes)" "dry-run uninstall removes nothing"
(THUNDERBIRD_INSTALL_DIR="$T9/opt" BIN_DIR="$T9/bin" APPLICATIONS_DIR="$T9/apps"; SUDO=(); main -e -u) >/dev/null 2>&1 </dev/null
assert_eq "yes" "$([[ ! -e $T9/opt/thunderbird-esr && -d $T9/opt/thunderbird ]] && echo yes)" "-e -u removes only esr"
run_script --check >/dev/null 2>&1 </dev/null; assert_eq "1" "$?" "script --check exits 1 offline"
run_script -l 161.0 --check >/dev/null 2>&1 </dev/null; assert_eq "1" "$?" "script rejects -l --check"
run_script -u >/dev/null 2>&1 </dev/null; assert_eq "1" "$?" "script rejects -u without channel"
rm -rf "$T9"
unset T9 OLD9_DRY OLD9_NV

# --- Task 10: --check, --dry-run and offline guarantees ---
export VERSIONS_FILE="$ROOT/tests/fixtures/thunderbird_versions.json"
T10=$(mktemp -d "${TMPDIR:-/tmp}/t10.XXXXXX")
c10() { (
  http_status() { printf '%s' "${C10_HTTP:-200}"; }
  fetch_key() { :; }
  verify_key_pin() { :; }
  resolve_latest() {
    RESOLVED_VERSION=${C10_REDIRECT:-$(channel_version "$1")}
    RESOLVED_RELPATH=linux-x86_64/$2/thunderbird-$RESOLVED_VERSION.tar.xz
  }
  check_upstream
); }
out=$(c10 2>&1); assert_eq "0" "$?" "check passes when metadata and URLs agree"
assert_contains "$out" "ok " "check prints ok lines"
assert_not_contains "$out" "FAIL" "passing check prints no FAIL"
out=$(C10_HTTP=404 c10 2>&1); assert_eq "1" "$?" "check fails on 404"
assert_contains "$out" "FAIL" "404 check prints a FAIL line"
out=$(C10_REDIRECT=160.0 c10 2>&1); assert_eq "1" "$?" "check fails when redirect disagrees with JSON"
assert_contains "$out" "160.0" "redirect mismatch names the redirect version"
out=$(VERSIONS_FILE="$T10/none.json" VERSIONS_JSON='' c10 2>&1); assert_eq "1" "$?" "check fails when metadata cannot be loaded"
out=$( (resolve_latest() { die "bad redirect"; }; http_status() { printf 200; }; fetch_key() { :; }; verify_key_pin() { :; }; check_upstream) 2>&1); assert_eq "1" "$?" "check survives and fails when resolve_latest dies"
assert_contains "$out" "bad redirect" "resolve_latest failure reason is reported"
out=$( (fetch_key() { die "keyserver down"; }; http_status() { printf 200; }; verify_key_pin() { :; }; resolve_latest() { RESOLVED_VERSION=$(channel_version "$1"); }; check_upstream) 2>&1); assert_eq "1" "$?" "check fails when the key fetch fails"
assert_contains "$out" "keyserver down" "key fetch failure reason is reported"
out=$( (verify_key_pin() { die "fingerprint mismatch"; }; http_status() { printf 200; }; fetch_key() { :; }; resolve_latest() { RESOLVED_VERSION=$(channel_version "$1"); }; check_upstream) 2>&1); assert_eq "1" "$?" "check fails when the key pin fails"
out=$( (VERSIONS_JSON='{"LATEST_THUNDERBIRD_VERSION":"banana"}'; load_versions() { :; }; http_status() { printf 200; }; fetch_key() { :; }; verify_key_pin() { :; }; resolve_latest() { :; }; check_upstream) 2>&1); assert_eq "1" "$?" "check fails on an invalid JSON version"
out=$( (http_status() { printf '%s\n' "$1" >>"$T10/c10-urls"; printf 200; }; fetch_key() { :; }; verify_key_pin() { :; }; resolve_latest() { RESOLVED_VERSION=$(channel_version "$1"); RESOLVED_RELPATH=linux-x86_64/$2/thunderbird-$RESOLVED_VERSION.tar.xz; }; check_upstream) 2>&1)
assert_contains "$(cat "$T10/c10-urls")" "product=thunderbird-esr-latest&os=linux64&lang=en-US" "check HEADs the esr latest URL"
assert_contains "$(cat "$T10/c10-urls")" "/releases/153.8.0esr/SHA512SUMS.asc" "check HEADs the release-root SHA512SUMS.asc for the JSON version"
assert_contains "$(cat "$T10/c10-urls")" "/releases/162.0b3/SHA512SUMS" "check HEADs the release-root SHA512SUMS for beta"
assert_not_contains "$(grep SHA512SUMS "$T10/c10-urls")" "linux-x86_64" "check sums URLs have no platform/locale directory"
assert_contains "$(cat "$T10/c10-urls")" "/releases/161.0/linux-x86_64/en-US/thunderbird-161.0.tar.xz" "check HEADs the resolved archive"
assert_contains "$(cat "$T10/c10-urls")" "/releases/153.8.0esr/linux-x86_64/en-US/thunderbird-153.8.0esr.tar.xz" "check HEADs the esr archive"
rm -f "$T10/c10-urls"

out=$(env NO_NETWORK=1 VERSIONS_FILE="$VERSIONS_FILE" bash "$ROOT/thunderbird_installer.sh" --check 2>&1 </dev/null); assert_eq "1" "$?" "script --check offline exits 1"
assert_contains "$out" "network access is required" "script --check offline reports network disabled"
assert_not_contains "$out" "curl:" "script --check offline shows no curl error"
out=$(env NO_NETWORK=1 VERSIONS_FILE="$VERSIONS_FILE" bash "$ROOT/thunderbird_installer.sh" --help); assert_contains "$out" "--check" "usage documents --check"

printf 'ID=debian\n' >"$T10/os-debian"
d10() { env NO_NETWORK=1 VERSIONS_FILE="$VERSIONS_FILE" ARCH=x86_64 OS_RELEASE_FILE="$T10/os-debian" THUNDERBIRD_INSTALL_DIR="$T10/opt" BIN_DIR="$T10/bin" APPLICATIONS_DIR="$T10/apps" TMPDIR="$T10" bash "$ROOT/thunderbird_installer.sh" "$@" 2>&1 </dev/null; }
out=$(d10 --dry-run -l --lang en-US); assert_eq "0" "$?" "script --dry-run -l offline exits 0"
assert_contains "$out" "download.mozilla.org/?product=thunderbird-latest" "latest dry run prints the product URL"
assert_contains "$out" "161.0" "latest dry run prints the JSON version"
assert_not_contains "$out" "curl:" "latest dry run shows no curl error"
out=$(d10 --dry-run -rl 128.11.1esr --lang fr); assert_eq "0" "$?" "script --dry-run -rl esr offline exits 0"
assert_contains "$out" "releases/128.11.1esr/SHA512SUMS" "explicit dry run prints the release-root sums URL"
assert_contains "$out" "releases/128.11.1esr/linux-x86_64/fr/thunderbird-128.11.1esr.tar.xz" "explicit dry run prints the archive URL"
assert_fails "dry run creates no install dir" test -e "$T10/opt"
assert_fails "dry run creates no bin dir" test -e "$T10/bin"
assert_fails "dry run creates no applications dir" test -e "$T10/apps"
assert_eq "0" "$(find "$T10" -mindepth 1 -maxdepth 1 -name 'thunderbird-installer.*' | wc -l | tr -d ' ')" "dry run leaves no staging"
rm -rf "$T10"
unset T10
unset VERSIONS_FILE

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[[ $FAIL -eq 0 ]]
