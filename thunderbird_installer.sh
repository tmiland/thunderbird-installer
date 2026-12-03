#!/usr/bin/env bash

## Author: Tommy Miland (@tmiland) - Copyright (c) 2025


######################################################################
####                  thunderbird_installer.sh                    ####
####                   Thunderbird Installer                      ####
####      Install any version of thunderbird from Mozilla.org     ####
####                   Maintained by @tmiland                     ####
######################################################################

VERSION='1.1.0'

#------------------------------------------------------------------------------#
#
# MIT License
#
# Copyright (c) 2025 Tommy Miland
#
# Permission is hereby granted, free of charge, to any person obtaining a copy
# of this software and associated documentation files (the "Software"), to deal
# in the Software without restriction, including without limitation the rights
# to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
# copies of the Software, and to permit persons to whom the Software is
# furnished to do so, subject to the following conditions:
#
# The above copyright notice and this permission notice shall be included in all
# copies or substantial portions of the Software.
#
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
# FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
# AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
# LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
# OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
# SOFTWARE.
#
#------------------------------------------------------------------------------#

SCRIPT_FILENAME=$(basename "$(readlink -f "${BASH_SOURCE[0]}")")
# shellcheck disable=SC2034 # used by later tasks (res/ lookup)
SCRIPT_DIR=$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)

PRODUCT_DETAILS_URL=${PRODUCT_DETAILS_URL:-https://product-details.mozilla.org/1.0}
DOWNLOAD_REDIRECT=${DOWNLOAD_REDIRECT:-https://download.mozilla.org}
DOWNLOAD_BASE_URL=${DOWNLOAD_BASE_URL:-https://download-installer.cdn.mozilla.net/pub/thunderbird/releases}

die() {
  printf 'Error: %s\n' "$*" >&2
  exit 1
}

warn() {
  printf 'Warning: %s\n' "$*" >&2
}

usage() {
  cat <<EOF
Usage: $SCRIPT_FILENAME [options]

Install any version of Thunderbird from Mozilla.org.

Options:
  -h, --help                  Show this help and exit
      --version               Print the script version and exit
  -l, --thunderbird [ver]     Install Thunderbird release (optionally a specific version)
  -e, --esr [ver]             Install Thunderbird ESR
  -b, --beta [ver]            Install Thunderbird Beta
  -rl, --release [ver]        Install Thunderbird release channel
  -u, --uninstall             Uninstall Thunderbird
  -bp, --backup-profile [dest]
                              Back up the Thunderbird profile
      --lang <code>           Locale to install (default: en-US)
      --dry-run               Show what would be done without changing anything
      --no-verify             Skip download verification
      --check                 Check for the latest version and exit
EOF
}

main() {
  case "${1:-}" in
    -h | --help)
      usage
      return 0
      ;;
    --version)
      printf '%s\n' "$VERSION"
      return 0
      ;;
    *)
      usage >&2
      return 1
      ;;
  esac
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  main "$@"
fi
