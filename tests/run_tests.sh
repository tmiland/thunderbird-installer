#!/usr/bin/env bash
set -uo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
export NO_NETWORK=1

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
assert_eq "0" "$([[ -s $TMP/mozilla-releases.asc ]]; echo $?)" "verify_release stores key in dir"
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
mkdir -p "$WORK/mirror/161.0/linux-x86_64/en-US"
cp "$TMP/SHA512SUMS" "$TMP/SHA512SUMS.asc" "$WORK/mirror/161.0/linux-x86_64/en-US/"
NO_NETWORK=0 DOWNLOAD_BASE_URL="file://$WORK/mirror" bash -c 'source "$1"; fetch_sums "$2" 161.0 en-US' _ "$ROOT/thunderbird_installer.sh" "$WORK/dl4" >/dev/null 2>&1
assert_eq "0" "$([[ -s $WORK/dl4/SHA512SUMS && -s $WORK/dl4/SHA512SUMS.asc ]]; echo $?)" "fetch_sums downloads both files"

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

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[[ $FAIL -eq 0 ]]
