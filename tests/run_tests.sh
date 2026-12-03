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

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[[ $FAIL -eq 0 ]]
