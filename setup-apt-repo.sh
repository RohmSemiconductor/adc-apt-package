#!/bin/sh
set -eu

REPO_URL="https://raw.githubusercontent.com/RohmSemiconductor/adc-apt-package/main"
KEY_URL="$REPO_URL/pubkey.gpg"
KEYRING_PATH="/usr/share/keyrings/rohm-adc-app.gpg"
SOURCE_LIST_PATH="/etc/apt/sources.list.d/rohm-adc-app.list"
EXPECTED_FINGERPRINT="C41C0A62E30AE220685543D041C648D6C2CEF7B3"

fail() {
    printf 'Error: %s\n' "$*" >&2
    exit 1
}

if [ "$(id -u)" -ne 0 ]; then
    fail "Run with root privileges, for example: sudo sh setup-apt-repo.sh"
fi

command -v dpkg >/dev/null 2>&1 || fail "dpkg is required."
command -v getconf >/dev/null 2>&1 || fail "getconf is required."
command -v apt-get >/dev/null 2>&1 || fail "apt-get is required."

architecture=$(dpkg --print-architecture)
word_size=$(getconf LONG_BIT)
if [ "$architecture" != "armhf" ] || [ "$word_size" != "32" ]; then
    fail "This repository supports 32-bit armhf systems only (detected $architecture, ${word_size}-bit)."
fi

if [ ! -r /etc/os-release ]; then
    fail "Cannot identify the operating system; expected Raspberry Pi OS 13 (trixie)."
fi

. /etc/os-release
if [ "${VERSION_CODENAME:-}" != "trixie" ]; then
    fail "This repository targets Raspberry Pi OS 13 (trixie); detected ${VERSION_CODENAME:-unknown}."
fi

if ! command -v curl >/dev/null 2>&1 ||
    ! command -v gpg >/dev/null 2>&1 ||
    [ ! -s /etc/ssl/certs/ca-certificates.crt ]; then
    apt-get update
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        ca-certificates curl gnupg
fi

tmp_dir=$(mktemp -d)
trap 'rm -rf "$tmp_dir"' 0

if ! curl -fsSL "$KEY_URL" -o "$tmp_dir/pubkey.asc"; then
    fail "Could not download the public repository key from $KEY_URL."
fi

if ! key_info=$(gpg --batch --with-colons --show-keys "$tmp_dir/pubkey.asc"); then
    fail "The downloaded repository key could not be read."
fi

fingerprint=$(printf '%s\n' "$key_info" |
    awk -F: '$1 == "fpr" { print $10; exit }')
if [ "$fingerprint" != "$EXPECTED_FINGERPRINT" ]; then
    fail "Repository key fingerprint mismatch (expected $EXPECTED_FINGERPRINT, got ${fingerprint:-none})."
fi

if ! gpg --batch --yes --dearmor \
    --output "$tmp_dir/rohm-adc-app.gpg" "$tmp_dir/pubkey.asc"; then
    fail "Could not convert the repository key to a keyring."
fi

printf 'deb [arch=armhf signed-by=%s] %s stable main\n' \
    "$KEYRING_PATH" "$REPO_URL" > "$tmp_dir/rohm-adc-app.list"

install -d -m 0755 /usr/share/keyrings /etc/apt/sources.list.d
install -m 0644 "$tmp_dir/rohm-adc-app.gpg" "$KEYRING_PATH"
install -m 0644 "$tmp_dir/rohm-adc-app.list" "$SOURCE_LIST_PATH"

if ! apt-get update; then
    fail "apt-get update failed after configuring the ADC package repository."
fi

printf '\nADC package repository configured.\n'
printf 'Install the application with: sudo apt install rohm-adc-app\n'
