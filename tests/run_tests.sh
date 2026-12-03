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

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[[ $FAIL -eq 0 ]]
