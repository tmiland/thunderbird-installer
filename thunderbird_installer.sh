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
SCRIPT_DIR=$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)

PRODUCT_DETAILS_URL=${PRODUCT_DETAILS_URL:-https://product-details.mozilla.org/1.0}
DOWNLOAD_REDIRECT=${DOWNLOAD_REDIRECT:-https://download.mozilla.org}
DOWNLOAD_BASE_URL=${DOWNLOAD_BASE_URL:-https://download-installer.cdn.mozilla.net/pub/thunderbird/releases}
THUNDERBIRD_INSTALL_DIR=${THUNDERBIRD_INSTALL_DIR:-/opt}
BIN_DIR=${BIN_DIR:-/usr/local/bin}
APPLICATIONS_DIR=${APPLICATIONS_DIR:-/usr/local/share/applications}
DESKTOP_FALLBACK_URL=${DESKTOP_FALLBACK_URL:-https://raw.githubusercontent.com/tmiland/thunderbird-installer/main/res}
OS_RELEASE_FILE=${OS_RELEASE_FILE:-/etc/os-release}
DRY_RUN=${DRY_RUN:-0}
if ((EUID == 0)); then SUDO=(); else SUDO=(sudo); fi

die() {
  printf 'Error: %s\n' "$*" >&2
  exit 1
}

warn() {
  printf 'Warning: %s\n' "$*" >&2
}

need_net() {
  [[ ${NO_NETWORK:-0} == 1 ]] && die "network access is required but NO_NETWORK=1 is set"
  return 0
}

VERSIONS_JSON=${VERSIONS_JSON:-}

load_versions() {
  local source_name
  if [[ -n ${VERSIONS_FILE:-} && -r $VERSIONS_FILE ]]; then
    source_name=$VERSIONS_FILE
    VERSIONS_JSON=$(cat "$VERSIONS_FILE") || die "cannot read $VERSIONS_FILE"
  else
    need_net
    source_name="$PRODUCT_DETAILS_URL/thunderbird_versions.json"
    VERSIONS_JSON=$(curl -fsSL "$source_name") || die "failed to fetch $source_name"
  fi
  [[ $VERSIONS_JSON =~ [^[:space:]] ]] || die "empty response from $source_name"
}

json_string() {
  printf '%s\n' "$1" |
    sed -n 's/.*"'"$2"'"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' |
    head -n1
}

channel_version() {
  local key
  case "$1" in
    thunderbird) key=LATEST_THUNDERBIRD_VERSION ;;
    thunderbird-esr) key=THUNDERBIRD_ESR ;;
    thunderbird-beta) key=LATEST_THUNDERBIRD_DEVEL_VERSION ;;
    *) die "unknown channel: $1" ;;
  esac
  json_string "$VERSIONS_JSON" "$key"
}

valid_version() {
  case "$1" in
    thunderbird) [[ $2 =~ ^[0-9]+(\.[0-9]+)*$ ]] ;;
    thunderbird-esr) [[ $2 =~ ^[0-9]+(\.[0-9]+)*esr$ ]] ;;
    thunderbird-beta) [[ $2 =~ ^[0-9]+(\.[0-9]+)*b[0-9]+$ ]] ;;
    *) return 1 ;;
  esac
}

require_version() {
  local channel=$1 version
  [[ -n $VERSIONS_JSON ]] || load_versions
  version=$(channel_version "$channel") || exit 1
  [[ -n $version ]] || die "no version found for channel $channel"
  valid_version "$channel" "$version" || die "invalid version '$version' for channel $channel"
  printf '%s\n' "$version"
}

RELEASES_JSON=${RELEASES_JSON:-}

load_releases() {
  local source_name
  if [[ -n ${RELEASES_FILE:-} && -r $RELEASES_FILE ]]; then
    source_name=$RELEASES_FILE
    RELEASES_JSON=$(cat "$RELEASES_FILE") || die "cannot read $RELEASES_FILE"
  else
    need_net
    source_name="$PRODUCT_DETAILS_URL/thunderbird.json"
    RELEASES_JSON=$(curl -fsSL "$source_name") || die "failed to fetch $source_name"
  fi
  [[ $RELEASES_JSON =~ [^[:space:]] ]] || die "empty response from $source_name"
}

versions_from_json() {
  local json=$1 channel=$2 re
  case "$channel" in
    thunderbird) re='^[0-9]+(\.[0-9]+)*$' ;;
    thunderbird-esr) re='^[0-9]+(\.[0-9]+)*esr$' ;;
    thunderbird-beta) re='^[0-9]+(\.[0-9]+)*b[0-9]+$' ;;
    *) die "unknown channel: $channel" ;;
  esac
  printf '%s\n' "$json" |
    grep -oE '"thunderbird-[^"]+"' |
    sed 's/^"thunderbird-//; s/"$//' |
    grep -E "$re" |
    sort -Vr |
    head -n 50
}

infer_channel() {
  local version=$1
  if valid_version thunderbird-esr "$version"; then
    printf 'thunderbird-esr\n'
  elif valid_version thunderbird-beta "$version"; then
    printf 'thunderbird-beta\n'
  elif valid_version thunderbird "$version"; then
    printf 'thunderbird\n'
  else
    die "cannot determine channel for version '$version'"
  fi
}

require_x86_64() {
  local arch
  arch=$(uname -m)
  if [[ ${TBI_TEST:-0} == 1 && -n ${ARCH:-} ]]; then
    arch=$ARCH
  fi
  [[ $arch == x86_64 ]] || die "unsupported architecture '$arch': only x86_64 is supported"
}

latest_url() {
  printf '%s/?product=%s-latest&os=linux64&lang=%s\n' "$DOWNLOAD_REDIRECT" "$1" "$2"
}

release_dir() {
  printf '%s/%s\n' "$DOWNLOAD_BASE_URL" "$1"
}

archive_dir() {
  printf '%s/%s/linux-x86_64/%s\n' "$DOWNLOAD_BASE_URL" "$1" "$2"
}

sums_path() {
  local sums=$1 version=$2 lang=$3 line path prefix
  prefix="linux-x86_64/$lang/thunderbird-$version.tar."
  while IFS= read -r line; do
    path=${line#*[[:space:]]}
    path=${path#"${path%%[![:space:]]*}"}
    path=${path#\*}
    case $path in
      "$prefix"xz | "$prefix"bz2)
        printf '%s\n' "$path"
        return 0
        ;;
    esac
  done <<<"$sums"
  return 1
}

archive_url() {
  printf '%s/%s\n' "$(archive_dir "$1" "$2")" "${3##*/}"
}

GPG=${GPG:-gpg}
VERIFY_KEY_FPR=${VERIFY_KEY_FPR:-14F26682D0916CDD81E37B6D61B7B526D98F0353}
KEYSERVER_URL=${KEYSERVER_URL:-https://keyserver.ubuntu.com/pks/lookup?op=get&search=0x}
KEY_FILE=${KEY_FILE:-}
NO_VERIFY=${NO_VERIFY:-0}

need_gpg() {
  command -v "$GPG" >/dev/null 2>&1 ||
    die "'$GPG' is required to verify signatures but was not found; install gnupg or pass --no-verify"
}

fetch_key() {
  local dest=$1
  if [[ -n $KEY_FILE ]]; then
    [[ -r $KEY_FILE ]] || die "cannot read key file $KEY_FILE"
    cp "$KEY_FILE" "$dest" || die "cannot copy key file $KEY_FILE"
  else
    need_net
    curl -fsSL -o "$dest" "$KEYSERVER_URL$VERIFY_KEY_FPR" ||
      die "failed to fetch signing key $VERIFY_KEY_FPR from $KEYSERVER_URL"
  fi
  [[ -s $dest ]] || die "signing key file is empty: $dest"
}

gpg_home_cleanup() {
  GNUPGHOME=$1 gpgconf --kill all >/dev/null 2>&1
  rm -rf "$1"
}

key_records() {
  local keyfile=$1 home out
  home=$(mktemp -d) || die "cannot create temporary GnuPG home"
  out=$(GNUPGHOME=$home "$GPG" --batch --no-autostart --with-colons --import-options show-only --import "$keyfile" 2>/dev/null)
  gpg_home_cleanup "$home"
  printf '%s\n' "$out"
}

key_fingerprint() {
  key_records "$1" | awk -F: '$1 == "fpr" { print $10; exit }'
}

verify_key_pin() {
  local keyfile=$1 records fpr primaries
  need_gpg
  records=$(key_records "$keyfile")
  fpr=$(printf '%s\n' "$records" | awk -F: '$1 == "fpr" { print $10; exit }')
  primaries=$(printf '%s\n' "$records" | grep -cE '^(pub|sec):')
  [[ -n $fpr ]] || die "key fingerprint check failed: no OpenPGP key found in $keyfile"
  ! printf '%s\n' "$records" | grep -q '^sec:' ||
    die "key fingerprint check failed: $keyfile contains a secret key"
  ((primaries == 1)) || die "key fingerprint check failed: $keyfile contains $primaries primary keys, expected exactly 1"
  [[ $fpr == "$VERIFY_KEY_FPR" ]] ||
    die "key fingerprint mismatch: expected $VERIFY_KEY_FPR, got $fpr"
}

verify_signature() {
  local home=$1 keyfile=$2 sums=$3 asc=$4 status rc validsig
  need_gpg
  [[ -r $sums ]] || die "signature check failed: cannot read $sums"
  [[ -r $asc ]] || die "signature check failed: cannot read $asc"
  mkdir -p "$home" || die "signature check failed: cannot create GnuPG home $home"
  chmod 700 "$home"
  GNUPGHOME=$home "$GPG" --batch --no-autostart --import "$keyfile" >/dev/null 2>&1 ||
    die "signature check failed: cannot import signing key $keyfile"
  status=$(GNUPGHOME=$home "$GPG" --status-fd 1 --batch --no-autostart --verify "$asc" "$sums" 2>/dev/null)
  rc=$?
  validsig=$(printf '%s\n' "$status" | awk '$1 == "[GNUPG:]" && $2 == "VALIDSIG" { print $NF; exit }')
  [[ $rc -eq 0 && -n $validsig ]] ||
    die "signature verification failed for $sums"
  [[ $validsig == "$VERIFY_KEY_FPR" ]] ||
    die "signature verification failed for $sums: signed by $validsig, expected $VERIFY_KEY_FPR"
}

verify_checksum() {
  local dir=$1 sums=$2 relpath=$3 line
  line=$(REL=$relpath awk '{ f = $0; sub(/^[^[:space:]]+[[:space:]]+\*?/, "", f); if (f == ENVIRON["REL"]) { print; exit } }' "$sums")
  [[ -n $line ]] || die "checksum check failed: $relpath is not listed in $sums"
  (cd "$dir" && printf '%s\n' "$line" | sha512sum -c - >/dev/null 2>&1) ||
    die "checksum mismatch for $relpath"
}

sums_available() {
  local status
  status=$(http_status "$(release_dir "$1")/SHA512SUMS")
  case $status in
    200) return 0 ;;
    404) return 1 ;;
    *) die "cannot fetch SHA512SUMS for $1: HTTP ${status:-none}; try again" ;;
  esac
}

fetch_sums() {
  local dest=$1 version=$2 lang=$3 name
  need_net
  sums_available "$version" ||
    die "no verification metadata for $version (SHA512SUMS unavailable)"
  mkdir -p "$dest" || die "cannot create $dest"
  for name in SHA512SUMS SHA512SUMS.asc; do
    curl -fsSL -o "$dest/$name" "$(release_dir "$version")/$name" ||
      die "failed to download $name for version $version"
  done
}

verify_release() {
  local dir=$1 relpath=$2 home
  if [[ $NO_VERIFY == 1 ]]; then
    warn "NO_VERIFY=1: skipping signature verification; only the checksum from the unauthenticated SHA512SUMS is checked"
  else
    need_gpg
    fetch_key "$dir/mozilla-releases.asc"
    verify_key_pin "$dir/mozilla-releases.asc"
    home=$(mktemp -d) || die "cannot create temporary GnuPG home"
    if ! (verify_signature "$home" "$dir/mozilla-releases.asc" "$dir/SHA512SUMS" "$dir/SHA512SUMS.asc"); then
      gpg_home_cleanup "$home"
      exit 1
    fi
    gpg_home_cleanup "$home"
  fi
  verify_checksum "$dir" "$dir/SHA512SUMS" "$relpath"
}

LANG_TABLE=(
  "English (US)               lang=en-US"
  "Albanian                   lang=sq"
  "Arabic                     lang=ar"
  "Armenian                   lang=hy-AM"
  "Asturian                   lang=ast"
  "Basque                     lang=eu"
  "Belarusian                 lang=be"
  "Breton                     lang=br"
  "Bulgarian                  lang=bg"
  "Catalan                    lang=ca"
  "Chinese (Simplified)       lang=zh-CN"
  "Chinese (Traditional)      lang=zh-TW"
  "Croatian                   lang=hr"
  "Czech                      lang=cs"
  "Danish                     lang=da"
  "Dutch                      lang=nl"
  "English (British)          lang=en-GB"
  "Estonian                   lang=et"
  "Finnish                    lang=fi"
  "French                     lang=fr"
  "Frisian                    lang=fy-NL"
  "Gaelic (Scotland)          lang=gd"
  "Galician                   lang=gl"
  "German                     lang=de"
  "Greek                      lang=el"
  "Hebrew                     lang=he"
  "Hungarian                  lang=hu"
  "Icelandic                  lang=is"
  "Indonesian                 lang=id"
  "Irish                      lang=ga-IE"
  "Italian                    lang=it"
  "Korean                     lang=ko"
  "Lithuanian                 lang=lt"
  "Lower Sorbian              lang=dsb"
  "Norwegian (Bokmål)         lang=nb-NO"
  "Norwegian (Nynorsk)        lang=nn-NO"
  "Polish                     lang=pl"
  "Portuguese (Brazilian)     lang=pt-BR"
  "Portuguese (Portugal)      lang=pt-PT"
  "Punjabi (India)            lang=pa-IN"
  "Romanian                   lang=ro"
  "Romansh                    lang=rm"
  "Russian                    lang=ru"
  "Serbian                    lang=sr"
  "Slovak                     lang=sk"
  "Slovenian                  lang=sl"
  "Spanish (Argentina)        lang=es-AR"
  "Spanish (Spain)            lang=es-ES"
  "Swedish                    lang=sv-SE"
  "Turkish                    lang=tr"
  "Ukrainian                  lang=uk"
  "Upper Sorbian              lang=hsb"
  "Vietnamese                 lang=vi"
  "Welsh                      lang=cy"
)

LANG_CODES=()
for _entry in "${LANG_TABLE[@]}"; do
  LANG_CODES+=("${_entry##*lang=}")
done
unset _entry

valid_locale() {
  local code
  for code in "${LANG_CODES[@]}"; do
    [[ $code == "$1" ]] && return 0
  done
  return 1
}

locale_by_index() {
  local n
  [[ $1 =~ ^[0-9]+$ ]] || return 1
  n=$((10#$1))
  ((n >= 1 && n <= ${#LANG_CODES[@]})) || return 1
  printf '%s\n' "${LANG_CODES[$((n - 1))]}"
}

choose_locale() {
  local i choice code
  if [[ -n ${LANG_CODE:-} ]]; then
    printf '%s\n' "$LANG_CODE"
    return 0
  fi
  if [[ ! -t 0 ]]; then
    printf 'en-US\n'
    return 0
  fi
  for i in "${!LANG_TABLE[@]}"; do
    printf '%d: %s\n' "$((i + 1))" "${LANG_TABLE[i]}" >&2
  done
  printf 'Select a language [1]: ' >&2
  read -r choice || choice=
  choice=${choice:-1}
  code=$(locale_by_index "$choice") || die "invalid language selection: $choice"
  printf '%s\n' "$code"
}

version_by_index() {
  local channel=$1 n=$2 list
  [[ $n =~ ^[0-9]+$ ]] || return 1
  n=$((10#$n))
  [[ -n ${RELEASES_JSON:-} ]] || load_releases
  list=$(versions_from_json "$RELEASES_JSON" "$channel") || return 1
  ((n >= 1 && n <= $(printf '%s\n' "$list" | grep -c .))) || return 1
  printf '%s\n' "$list" | sed -n "${n}p"
}

choose_version() {
  local channel=$1 list choice version
  [[ -t 0 ]] || die "a version selection requires an interactive terminal"
  [[ -n ${RELEASES_JSON:-} ]] || load_releases
  list=$(versions_from_json "$RELEASES_JSON" "$channel") || exit 1
  [[ -n $list ]] || die "no versions found for channel $channel"
  printf '%s\n' "$list" | awk '{ printf "%d: %s\n", NR, $0 }' >&2
  printf 'Select a version: ' >&2
  read -r choice || choice=
  version=$(version_by_index "$channel" "$choice") || die "invalid version selection: ${choice:-<empty>}"
  printf '%s\n' "$version"
}

as_root() {
  "${SUDO[@]+"${SUDO[@]}"}" "$@"
}

run() {
  if [[ $DRY_RUN == 1 ]]; then
    printf '+'
    printf ' %q' "$@"
    printf '\n'
    return 0
  fi
  "$@"
}

run_root() {
  run "${SUDO[@]+"${SUDO[@]}"}" "$@"
}

http_status() {
  need_net
  curl -sIL -o /dev/null -w '%{http_code}' "$1"
}

RESOLVED_VERSION=
RESOLVED_RELPATH=

resolve_latest() {
  local channel=$1 lang=$2 url version file got_lang
  need_net
  url=$(curl -sIL -o /dev/null -w '%{url_effective}' "$(latest_url "$channel" "$lang")") ||
    die "failed to resolve the latest $channel download"
  [[ $url =~ /releases/([^/]+)/linux-x86_64/([^/]+)/([^/?#]+)$ ]] ||
    die "unexpected redirect target for latest $channel: ${url:-<empty>}"
  version=${BASH_REMATCH[1]}
  got_lang=${BASH_REMATCH[2]}
  file=${BASH_REMATCH[3]}
  valid_version "$channel" "$version" ||
    die "latest $channel resolved to unexpected version '$version'"
  [[ $got_lang == "$lang" ]] ||
    die "latest $channel resolved to locale '$got_lang', expected '$lang'"
  [[ $file == "thunderbird-$version.tar.xz" || $file == "thunderbird-$version.tar.bz2" ]] ||
    die "latest $channel resolved to unexpected file '$file'"
  RESOLVED_VERSION=$version
  RESOLVED_RELPATH=linux-x86_64/$lang/$file
}

swap_install() {
  local staged=$1 target=$2 previous=$2.previous
  [[ -n $target ]] || die "swap_install: empty target"
  if [[ ! -e $target && -e $previous ]]; then
    as_root mv -T -- "$previous" "$target" || die "cannot recover the previous install from $previous"
  fi
  as_root rm -rf -- "$previous" || die "cannot clear stale $previous"
  if [[ -e $target ]]; then
    as_root mv -T -- "$target" "$previous" || die "cannot move $target aside"
  fi
  if ! as_root mv -T -- "$staged" "$target"; then
    as_root rm -rf -- "$target" || warn "cannot remove partial $target"
    if [[ -e $previous ]]; then
      as_root mv -T -- "$previous" "$target" ||
        die "installing $target failed and restoring failed; previous install is at $previous"
    fi
    die "installing $target failed; previous install restored"
  fi
}

finalize_install() {
  [[ -n $1 ]] || die "finalize_install: empty target"
  as_root rm -rf -- "$1.previous" || warn "could not remove $1.previous"
}

install_desktop() {
  local channel=$1 src content line icon exec_path
  local target=$THUNDERBIRD_INSTALL_DIR/$channel
  icon=$target/chrome/icons/default/default128.png
  exec_path=$target/thunderbird
  src=$SCRIPT_DIR/res/$channel.desktop
  if [[ -r $src ]]; then
    content=$(cat "$src") || die "cannot read $src"
  else
    need_net
    content=$(curl -fsSL "$DESKTOP_FALLBACK_URL/$channel.desktop") ||
      die "no desktop file for $channel: $src is missing and the download failed"
  fi
  [[ -n $content ]] || die "desktop file for $channel is empty"
  as_root mkdir -p "$APPLICATIONS_DIR" || die "cannot create $APPLICATIONS_DIR"
  while IFS= read -r line || [[ -n $line ]]; do
    case $line in
      Icon=thunderbird) line=Icon=$icon ;;
      "Exec=/opt/thunderbird/thunderbird"*) line=Exec=$exec_path${line#Exec=/opt/thunderbird/thunderbird} ;;
    esac
    printf '%s\n' "$line"
  done <<<"$content" | as_root tee "$APPLICATIONS_DIR/$channel.desktop" >/dev/null ||
    die "cannot write $APPLICATIONS_DIR/$channel.desktop"
  if command -v update-menus >/dev/null 2>&1; then
    as_root update-menus || warn "update-menus failed"
  fi
}

distro_group() {
  local id id_like word
  [[ -r $OS_RELEASE_FILE ]] || return 0
  id=$(sed -n 's/^ID=//p' "$OS_RELEASE_FILE" | head -n1 | tr -d "\"'")
  id_like=$(sed -n 's/^ID_LIKE=//p' "$OS_RELEASE_FILE" | head -n1 | tr -d "\"'")
  for word in $id $id_like; do
    case $word in
      debian | ubuntu | linuxmint | pop | devuan | pureos)
        printf 'Debian\n'
        return 0
        ;;
    esac
  done
  return 0
}

pkg_installed() {
  dpkg-query -W -f='${Status}' "$1" 2>/dev/null | grep -qx 'install ok installed'
}

have_cmd() {
  command -v "$1" >/dev/null 2>&1
}

install_prereqs() {
  local relpath=$2 pkg cmd wanted missing=()
  if [[ $(distro_group) != Debian ]]; then
    [[ $NO_VERIFY == 1 ]] || wanted=("$GPG")
    case $relpath in
      *.tar.bz2) wanted+=(bzip2) ;;
      *.tar.xz) wanted+=(xz) ;;
    esac
    for cmd in "${wanted[@]}"; do
      have_cmd "$cmd" || missing+=("$cmd")
    done
    ((${#missing[@]} == 0)) && return 0
    if [[ $DRY_RUN == 1 ]]; then
      warn "missing prerequisites: ${missing[*]} (automatic installation only supports Debian-based systems)"
      return 0
    fi
    die "missing prerequisites: ${missing[*]}; automatic installation only supports Debian-based systems, install them yourself"
  fi
  wanted=(menu debianutils gnupg)
  case $relpath in
    *.tar.bz2) wanted+=(bzip2) ;;
    *.tar.xz) wanted+=(xz-utils) ;;
  esac
  for pkg in "${wanted[@]}"; do
    pkg_installed "$pkg" || missing+=("$pkg")
  done
  ((${#missing[@]} == 0)) && return 0
  run_root apt-get install -y "${missing[@]}" ||
    die "failed to install prerequisites: ${missing[*]}"
}

backup_path() {
  if [[ -e $1 || -L $1 ]]; then
    cp -a -- "$1" "$2" || die "cannot back up $1"
  fi
}

restore_path() {
  as_root rm -f -- "$2" || warn "rollback: cannot remove $2"
  if [[ -e $1 || -L $1 ]]; then
    as_root cp -a --no-preserve=ownership -- "$1" "$2" || warn "rollback: cannot restore $2"
  fi
}

rollback_install() {
  local target=$1 backup=$2 channel=$3
  as_root rm -rf -- "$target" || warn "rollback: cannot remove $target"
  if [[ -e $target.previous ]]; then
    as_root mv -T -- "$target.previous" "$target" ||
      die "rollback failed; the previous install is at $target.previous"
  fi
  restore_path "$backup/link" "$BIN_DIR/$channel"
  restore_path "$backup/desktop" "$APPLICATIONS_DIR/$channel.desktop"
}

POST_SWAP_FAILED=

post_swap_steps() {
  local channel=$1 target=$2
  if ((EUID == 0 || ${#SUDO[@]} > 0)); then
    as_root chown -R root:root "$target" || { POST_SWAP_FAILED="setting ownership of $target"; return 1; }
  fi
  as_root ln -sfn "$target/thunderbird" "$BIN_DIR/$channel" ||
    { POST_SWAP_FAILED="linking $BIN_DIR/$channel"; return 1; }
  (install_desktop "$channel") || { POST_SWAP_FAILED="installing the desktop file"; return 1; }
}

STAGING_DIR=

cleanup_staging() {
  if [[ -n $STAGING_DIR && -d $STAGING_DIR ]]; then
    rm -rf -- "$STAGING_DIR"
  fi
  STAGING_DIR=
  return 0
}

plan_install() {
  local channel=$1 version=$2 lang=$3 relpath url staging target dir
  staging=${TMPDIR:-/tmp}/thunderbird-installer.XXXXXXXX
  target=$THUNDERBIRD_INSTALL_DIR/$channel
  if [[ $version == latest ]]; then
    version=$(require_version "$channel") || exit 1
    printf '# dry run: latest %s resolves via %s (metadata version %s; the redirect is not queried)\n' \
      "$channel" "$(latest_url "$channel" "$lang")" "$version"
  fi
  relpath=linux-x86_64/$lang/thunderbird-$version.tar.xz
  printf '# dry run: archive extension (.tar.xz assumed) is confirmed at install time from the redirect (latest) or SHA512SUMS (a specific version)\n'
  dir=$(release_dir "$version")
  run curl -fsSL -o "$staging/SHA512SUMS" "$dir/SHA512SUMS"
  run curl -fsSL -o "$staging/SHA512SUMS.asc" "$dir/SHA512SUMS.asc"
  install_prereqs "$channel" "$relpath"
  url=$(archive_url "$version" "$lang" "$relpath")
  run curl -fL --proto '=https' -o "$staging/$relpath" "$url"
  run tar -xf "$staging/$relpath" -C "$staging/unpacked"
  [[ ! -e $target ]] || run_root mv -T -- "$target" "$target.previous"
  run_root mv -T -- "$staging/unpacked/thunderbird" "$target"
  run_root ln -sfn "$target/thunderbird" "$BIN_DIR/$channel"
  run_root tee "$APPLICATIONS_DIR/$channel.desktop"
}

install_channel() {
  local channel=$1 version=$2 lang=$3 sums relpath='' url unpacked target status have_sums ext probe
  require_x86_64
  case $channel in
    thunderbird | thunderbird-esr | thunderbird-beta) ;;
    *) die "unknown channel: $channel" ;;
  esac
  valid_locale "$lang" || die "unsupported locale: $lang"
  if [[ $version != latest ]]; then
    valid_version "$channel" "$version" || die "invalid version '$version' for channel $channel"
  fi

  target=$THUNDERBIRD_INSTALL_DIR/$channel

  if [[ $DRY_RUN == 1 ]]; then
    plan_install "$channel" "$version" "$lang"
    return 0
  fi

  STAGING_DIR=$(mktemp -d "${TMPDIR:-/tmp}/thunderbird-installer.XXXXXXXX") ||
    die "cannot create a staging directory"
  trap cleanup_staging EXIT
  trap 'cleanup_staging; exit 130' INT
  trap 'cleanup_staging; exit 143' TERM
  trap 'cleanup_staging; exit 129' HUP

  if [[ $version == latest ]]; then
    resolve_latest "$channel" "$lang"
    version=$RESOLVED_VERSION
    relpath=$RESOLVED_RELPATH
  fi

  have_sums=1
  if [[ $NO_VERIFY == 1 ]] && ! sums_available "$version"; then
    have_sums=0
    warn "NO_VERIFY=1: $version has no SHA512SUMS; installing WITHOUT any signature or checksum verification"
  else
    fetch_sums "$STAGING_DIR" "$version" "$lang"
  fi

  if [[ -z $relpath && $have_sums == 1 ]]; then
    sums=$(cat "$STAGING_DIR/SHA512SUMS") || die "cannot read SHA512SUMS"
    relpath=$(sums_path "$sums" "$version" "$lang") ||
      die "no linux-x86_64/$lang archive for $channel $version in SHA512SUMS"
  elif [[ -z $relpath ]]; then
    for ext in xz bz2; do
      probe=linux-x86_64/$lang/thunderbird-$version.tar.$ext
      if [[ $(http_status "$(archive_url "$version" "$lang" "$probe")") == 200 ]]; then
        relpath=$probe
        break
      fi
    done
    [[ -n $relpath ]] || die "no linux-x86_64/$lang archive (.tar.xz or .tar.bz2) found for $channel $version"
  fi

  install_prereqs "$channel" "$relpath"

  url=$(archive_url "$version" "$lang" "$relpath")
  unpacked=$STAGING_DIR/unpacked

  status=$(http_status "$url") || die "cannot check $url"
  [[ $status == 200 ]] || die "download not available (HTTP ${status:-none}): $url"
  mkdir -p "$STAGING_DIR/${relpath%/*}" || die "cannot create staging directory"
  curl -fL --proto '=https' -o "$STAGING_DIR/$relpath" "$url" || die "download failed: $url"
  if [[ $have_sums == 1 ]]; then
    verify_release "$STAGING_DIR" "$relpath"
  fi

  mkdir -p "$unpacked" || die "cannot create $unpacked"
  tar -xf "$STAGING_DIR/$relpath" --no-same-owner -C "$unpacked" || die "failed to extract $relpath"
  [[ -f $unpacked/thunderbird/thunderbird && -x $unpacked/thunderbird/thunderbird ]] ||
    die "extracted archive has no executable thunderbird/thunderbird"
  [[ -f $unpacked/thunderbird/application.ini ]] ||
    die "extracted archive has no thunderbird/application.ini"

  as_root mkdir -p "$THUNDERBIRD_INSTALL_DIR" "$BIN_DIR" || die "cannot create install directories"
  mkdir -p "$STAGING_DIR/backup" || die "cannot create backup directory"
  backup_path "$BIN_DIR/$channel" "$STAGING_DIR/backup/link"
  backup_path "$APPLICATIONS_DIR/$channel.desktop" "$STAGING_DIR/backup/desktop"
  swap_install "$unpacked/thunderbird" "$target"
  if ! post_swap_steps "$channel" "$target"; then
    rollback_install "$target" "$STAGING_DIR/backup" "$channel"
    die "$POST_SWAP_FAILED failed; the previous install state was restored"
  fi
  finalize_install "$target"
  cleanup_staging
  trap - EXIT INT TERM HUP
  printf 'Installed Thunderbird %s (%s) to %s\n' "$version" "$lang" "$target"
}

valid_channel() {
  case $1 in
    thunderbird | thunderbird-esr | thunderbird-beta) return 0 ;;
    *) return 1 ;;
  esac
}

uninstall_channel() {
  local channel=$1 path failed=0
  valid_channel "$channel" || die "unknown channel: ${channel:-<empty>}"
  for path in \
    "$BIN_DIR/$channel" \
    "$APPLICATIONS_DIR/$channel.desktop" \
    "$THUNDERBIRD_INSTALL_DIR/$channel" \
    "$THUNDERBIRD_INSTALL_DIR/$channel.previous"; do
    if [[ $DRY_RUN == 1 ]]; then
      run_root rm -rf -- "$path"
    elif [[ -e $path || -L $path ]]; then
      if as_root rm -rf -- "$path"; then
        printf 'removed %s\n' "$path"
      else
        warn "cannot remove $path"
        failed=1
      fi
    else
      printf 'not installed %s\n' "$path"
    fi
  done
  ((failed == 0)) || die "uninstall of $channel incomplete"
}

backup_name() {
  printf '%s-%s.tar.gz\n' "$(basename -- "$1")" "$(date +%Y-%m-%d_%H%M)"
}

read_profile() {
  local ini=$1 line section='' key value choice i
  local -A names=() paths=() rels=()
  local -a order=()
  [[ -r $ini ]] || return 1
  while IFS= read -r line || [[ -n $line ]]; do
    line=${line%$'\r'}
    if [[ $line =~ ^\[Profile([0-9]+)\]$ ]]; then
      section=${BASH_REMATCH[1]}
      order+=("$section")
      continue
    elif [[ $line == \[* ]]; then
      section=
      continue
    fi
    [[ -n $section && $line == *=* ]] || continue
    key=${line%%=*}
    value=${line#*=}
    case "$key" in
      Name) names[$section]=$value ;;
      Path) paths[$section]=$value ;;
      IsRelative) rels[$section]=$value ;;
    esac
  done <"$ini"

  ((${#order[@]} > 0)) || return 1
  choice=${order[0]}
  if ((${#order[@]} > 1)); then
    {
      printf 'Available profiles:\n'
      for i in "${order[@]}"; do
        printf '  %s) %s (%s)\n' "$i" "${names[$i]:-unnamed}" "${paths[$i]:-?}"
      done
      printf 'Profile number: '
    } >&2
    read -r choice || choice=
    [[ $choice =~ ^[0-9]+$ ]] || return 1
  fi
  [[ -n ${paths[$choice]:-} ]] || return 1

  if [[ ${rels[$choice]:-0} == 1 ]]; then
    PROFILE_PATH=$(dirname -- "$ini")/${paths[$choice]}
  else
    PROFILE_PATH=${paths[$choice]}
  fi
  PROFILE_ID=$(basename -- "$PROFILE_PATH")
}

backup_profile() {
  local dest=${1:-$HOME/.thunderbird-backup}
  local tb_dir=$HOME/.thunderbird
  local ini=$tb_dir/profiles.ini
  local archive tmp
  [[ -f $ini ]] || die "no Thunderbird profile found: $ini does not exist"
  PROFILE_PATH='' PROFILE_ID=''
  read_profile "$ini" || die "could not select a profile from $ini"
  [[ -d $PROFILE_PATH ]] || die "profile directory not found: $PROFILE_PATH"
  archive=$dest/$(backup_name "$PROFILE_PATH")

  run mkdir -p -- "$dest" || die "cannot create backup directory $dest"
  run cp -- "$ini" "$PROFILE_PATH/profiles.ini" || die "cannot copy profiles.ini into the profile"
  if [[ -f $tb_dir/installs.ini ]]; then
    run cp -- "$tb_dir/installs.ini" "$PROFILE_PATH/installs.ini" || die "cannot copy installs.ini into the profile"
  fi

  if [[ $DRY_RUN == 1 ]]; then
    run tar -C "$(dirname -- "$PROFILE_PATH")" -czf "$archive" "$PROFILE_ID"
    return 0
  fi
  tmp=$(mktemp -- "$dest/.backup.XXXXXX") || die "cannot create temporary file in $dest"
  if ! tar -C "$(dirname -- "$PROFILE_PATH")" -czf "$tmp" "$PROFILE_ID"; then
    rm -f -- "$tmp"
    die "tar failed while archiving $PROFILE_PATH"
  fi
  if ! mv -- "$tmp" "$archive"; then
    rm -f -- "$tmp"
    die "cannot move archive to $archive"
  fi
  printf 'Profile %s backed up to %s\n' "$PROFILE_ID" "$archive"
}

CHECK_FAILURES=0

check_ok() {
  printf 'ok %s\n' "$1"
}

check_fail() {
  CHECK_FAILURES=$((CHECK_FAILURES + 1))
  CHANNEL_FAILURES=$((CHANNEL_FAILURES + 1))
  printf 'FAIL %s: %s\n' "$1" "$2"
}

check_http_200() {
  local label=$1 url=$2 status
  status=$(http_status "$url" 2>&1)
  if [[ ${NO_NETWORK:-0} == 1 && $status == *"network access is required"* ]]; then
    printf '%s\n' "$status" >&2
    exit 1
  fi
  if [[ $status == 200 ]]; then
    check_ok "$label"
  else
    check_fail "$label" "expected HTTP 200, got ${status:-no response} for $url"
  fi
}

check_metadata() {
  local channel=$1 lang=en-US version dir keydir err relpath
  CHANNEL_FAILURES=0
  if ! version=$(require_version "$channel" 2>&1); then
    check_fail "$channel version" "$version"
    return 1
  fi
  check_ok "$channel version $version"

  check_http_200 "$channel latest url" "$(latest_url "$channel" "$lang")"

  relpath=
  if err=$(resolve_latest "$channel" "$lang" 2>&1 && printf '\nRESOLVED=%s|%s' "$RESOLVED_VERSION" "$RESOLVED_RELPATH"); then
    err=${err##*RESOLVED=}
    relpath=${err#*|}
    err=${err%%|*}
    if [[ $err == "$version" ]]; then
      check_ok "$channel redirect matches metadata"
    else
      check_fail "$channel redirect matches metadata" "redirect resolves to '$err', metadata says '$version'"
    fi
    if [[ -n $relpath ]]; then
      check_http_200 "$channel archive" "$(archive_url "$err" "$lang" "$relpath")"
    else
      check_fail "$channel archive" "redirect gave no archive path"
    fi
  else
    check_fail "$channel redirect matches metadata" "$err"
  fi

  dir=$(release_dir "$version")
  check_http_200 "$channel SHA512SUMS" "$dir/SHA512SUMS"
  check_http_200 "$channel SHA512SUMS.asc" "$dir/SHA512SUMS.asc"

  if keydir=$(mktemp -d); then
    if err=$(fetch_key "$keydir/mozilla-releases.asc" 2>&1); then
      check_ok "$channel signing key fetch"
      if err=$(verify_key_pin "$keydir/mozilla-releases.asc" 2>&1); then
        check_ok "$channel signing key pin"
      else
        check_fail "$channel signing key pin" "$err"
      fi
    else
      check_fail "$channel signing key fetch" "$err"
    fi
    rm -rf -- "$keydir"
  else
    check_fail "$channel signing key" "cannot create a temporary directory"
  fi
  ((CHANNEL_FAILURES == 0))
}

check_upstream() {
  local channel
  CHECK_FAILURES=0
  load_versions
  for channel in thunderbird thunderbird-esr thunderbird-beta; do
    check_metadata "$channel" || true
  done
  if ((CHECK_FAILURES > 0)); then
    printf '%d check(s) failed\n' "$CHECK_FAILURES"
    return 1
  fi
  printf 'all checks passed\n'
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
                              (reads version metadata only; no downloads)
      --no-verify             Skip download verification
      --check                 Check upstream metadata, download URLs and the
                              signing key, then exit (needs network, no root)
EOF
}

ACTION=''
CHANNEL=''
REQUESTED_VERSION=''
LANG_CODE=''
BACKUP_DEST=''
PICK_VERSION=0

usage_error() {
  printf 'Error: %s\n' "$*" >&2
  usage >&2
  exit 1
}

set_action() {
  [[ -z $ACTION || $ACTION == "$1" ]] || usage_error "conflicting actions: $ACTION and $1"
  ACTION=$1
}

set_channel() {
  [[ -z $CHANNEL || $CHANNEL == "$1" ]] || usage_error "conflicting channels: $CHANNEL and $1"
  CHANNEL=$1
}

stdin_is_tty() {
  [[ -t 0 ]]
}

parse_args() {
  ACTION='' CHANNEL='' REQUESTED_VERSION='' LANG_CODE='' BACKUP_DEST='' PICK_VERSION=0 NO_VERIFY=0
  local arg value menu=0 lang_given=0 no_verify_given=0
  (($# > 0)) || usage_error "no arguments given"
  while (($# > 0)); do
    arg=$1
    value=
    case $arg in
      -h | --help) set_action help ;;
      --version) set_action version ;;
      --check) set_action check ;;
      -u | --uninstall) set_action uninstall ;;
      --dry-run) DRY_RUN=1 ;;
      --no-verify)
        NO_VERIFY=1
        no_verify_given=1
        ;;
      --lang)
        if (($# < 2)) || [[ $2 == -* ]]; then usage_error "$arg requires a locale code"; fi
        valid_locale "$2" || die "unsupported locale: $2"
        LANG_CODE=$2
        lang_given=1
        shift
        ;;
      -l | --thunderbird | -e | --esr | -b | --beta | -rl | --release)
        if (($# > 1)) && [[ $2 != -* ]]; then
          value=$2
          [[ -n $value ]] || usage_error "empty version after $arg"
          shift
        fi
        case $arg in
          -l | --thunderbird) set_channel thunderbird ;;
          -e | --esr) set_channel thunderbird-esr ;;
          -b | --beta) set_channel thunderbird-beta ;;
          *)
            if [[ -n $value ]]; then
              set_channel "$(infer_channel "$value")"
            else
              menu=1
            fi
            ;;
        esac
        [[ -z $value ]] || REQUESTED_VERSION=$value
        ;;
      -bp | --backup-profile)
        set_action backup
        if (($# > 1)) && [[ $2 != -* ]]; then
          [[ -n $2 ]] || usage_error "empty destination after $arg"
          BACKUP_DEST=$2
          shift
        fi
        ;;
      -*) usage_error "unknown option: $arg" ;;
      *) usage_error "unexpected argument: $arg" ;;
    esac
    shift
  done

  if ((menu == 1)) && [[ -z $CHANNEL ]]; then
    CHANNEL=thunderbird
  fi

  if [[ -z $ACTION ]]; then
    [[ -n $CHANNEL ]] || usage_error "no action given"
    ACTION=install
  fi

  if [[ $ACTION != install ]]; then
    ((lang_given == 0)) || usage_error "--lang requires an install"
    ((no_verify_given == 0)) || usage_error "--no-verify requires an install"
  fi

  case $ACTION in
    install)
      if [[ -n $REQUESTED_VERSION ]]; then
        valid_version "$CHANNEL" "$REQUESTED_VERSION" ||
          die "invalid version '$REQUESTED_VERSION' for channel $CHANNEL"
      elif ((menu == 1)); then
        stdin_is_tty || die "-rl without a version requires an interactive terminal"
        PICK_VERSION=1
      fi
      ;;
    uninstall)
      [[ -n $CHANNEL ]] || usage_error "--uninstall requires a channel option (-l, -e or -b)"
      ((menu == 0)) || usage_error "--uninstall requires -l, -e or -b"
      [[ -z $REQUESTED_VERSION ]] || usage_error "--uninstall does not take a version"
      ;;
    *)
      [[ -z $CHANNEL && -z $REQUESTED_VERSION ]] || usage_error "$ACTION cannot be combined with a channel option"
      ((menu == 0)) || usage_error "$ACTION cannot be combined with a channel option"
      ;;
  esac
}

main() {
  local version lang
  parse_args "$@"
  case $ACTION in
    help)
      usage
      return 0
      ;;
    version)
      printf '%s\n' "$VERSION"
      return 0
      ;;
    check)
      check_upstream
      ;;
    uninstall)
      uninstall_channel "$CHANNEL"
      ;;
    backup)
      if [[ -n $BACKUP_DEST ]]; then
        backup_profile "$BACKUP_DEST"
      else
        backup_profile
      fi
      ;;
    install)
      require_x86_64
      lang=$(choose_locale) || exit 1
      version=$REQUESTED_VERSION
      if [[ -z $version ]]; then
        if ((PICK_VERSION == 1)); then
          version=$(choose_version "$CHANNEL") || exit 1
        else
          version=latest
        fi
      fi
      install_channel "$CHANNEL" "$version" "$lang"
      ;;
  esac
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  main "$@"
fi
