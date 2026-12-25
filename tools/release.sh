#!/bin/bash
# Signs a release on your own computer, so nobody can send Honu an update
# without your key. It signs the files that are in the draft at that moment:
# it can't tell if someone swapped one there first.
#
#   tools/release.sh key          once: makes the signing key
#   tools/release.sh sign v0.7.0  each release: signs the draft, publishes it
#
# Only sign a release you tagged yourself.
set -euo pipefail
cd "$(dirname "$0")/.."
key="${HONU_RELEASE_KEY:-$HOME/.config/honu/release-key.pem}"
public="${HONU_UPDATE_KEY:-app/lib/core/update_key.dart}"
repo=NIKK0MAN/honu

modulus() { openssl rsa -pubin -in "$key.pub" -noout -modulus | cut -d= -f2; }

case "${1:-}" in
key)
  [ -e "$key" ] && { echo "There's a key already: $key"; exit 1; }
  mkdir -p "$(dirname "$key")"
  echo "Pick a passphrase (8 characters or more). You type it for each release."
  (umask 077; openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:3072 -aes-256-cbc -out "$key.new")
  echo "The same passphrase once more:"
  openssl pkey -in "$key.new" -pubout -out "$key.pub"
  mv "$key.new" "$key"
  cat > "$public" <<DART
// The public half of the key releases are signed with (tools/release.sh).
// Honu only installs updates signed with the other half, which never leaves
// the releaser's computer.
const updateKey =
    '$(modulus)';
DART
  echo "Done. Now keep a copy of $key somewhere safe (a password manager)."
  echo "Without it, nobody's Honu can update by itself again."
  ;;
sign)
  tag="${2:?Which release? For example: tools/release.sh sign v0.7.0}"
  [ -f "$key" ] || { echo "No key at $key"; exit 1; }
  # The key this very version was built with: a later one can't be checked.
  git show "$tag:app/lib/core/update_key.dart" | grep -q "$(modulus)" \
    || { echo "$tag wasn't built with this key's public half."; exit 1; }
  [ "$(gh release view "$tag" -R "$repo" --json isDraft --jq .isDraft)" = true ] \
    || { echo "$tag isn't a draft: is it built, or published already?"; exit 1; }
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT
  # The version is signed too, so an old release can't pass for a new one.
  {
    echo "Honu ${tag#v}"
    gh release view "$tag" -R "$repo" --json assets --jq \
      '.assets[] | select(.name | startswith("SHA256SUMS") | not) | "\(.digest | ltrimstr("sha256:"))  \(.name)"'
  } > "$work/SHA256SUMS"
  for file in Honu-x86_64.AppImage Honu-Windows-Setup.exe Honu.dmg Honu.Social.dll; do
    grep -qE "^[0-9a-f]{64}  $file\$" "$work/SHA256SUMS" || { echo "$file isn't there yet."; exit 1; }
  done
  cat "$work/SHA256SUMS"
  openssl dgst -sha256 -sign "$key" -out "$work/SHA256SUMS.sig" "$work/SHA256SUMS"
  openssl dgst -sha256 -verify "$key.pub" -signature "$work/SHA256SUMS.sig" "$work/SHA256SUMS"
  gh release upload "$tag" "$work/SHA256SUMS" "$work/SHA256SUMS.sig" -R "$repo" --clobber
  # A dash is a test: never what friends get.
  if [[ "$tag" == *-* ]]; then
    gh release edit "$tag" -R "$repo" --draft=false --prerelease --latest=false
  else
    gh release edit "$tag" -R "$repo" --draft=false --latest
  fi
  ;;
*)
  sed -n '2,9p' "$0" | cut -c3-
  exit 1
  ;;
esac
