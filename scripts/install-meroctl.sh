#!/usr/bin/env bash
# Puts core's `meroctl` release MEROCTL_TAG into MEROCTL_ROOT/bin (default ~/.local/bin):
# the tool client.sh generates the clients with.
#
#   MEROCTL_TAG=1.0.0-rc.39 MEROCTL_ROOT=/opt/meroctl scripts/install-meroctl.sh
#
# It downloads the release's `meroctl_<target>.tar.gz` and checks it against
# that release's SHA256SUMS before putting it in place; nothing is compiled.
set -euo pipefail

TAG="${MEROCTL_TAG:?set MEROCTL_TAG to a core release, e.g. 1.0.0-rc.39}"
ROOT="${MEROCTL_ROOT:-$HOME/.local}"
BIN="$ROOT/bin"
BASE="https://github.com/calimero-network/core/releases/download/$TAG"

case "$(uname -s)/$(uname -m)" in
  Linux/x86_64 | Linux/amd64) target=x86_64-unknown-linux-gnu ;;
  Linux/aarch64 | Linux/arm64) target=aarch64-unknown-linux-gnu ;;
  Darwin/arm64 | Darwin/aarch64) target=aarch64-apple-darwin ;;
  *)
    echo "no meroctl release for $(uname -s)/$(uname -m) (Linux x86_64/aarch64, macOS aarch64)" >&2
    exit 1
    ;;
esac

if command -v sha256sum >/dev/null 2>&1; then
  sha256() { sha256sum "$1" | cut -d' ' -f1; }
else
  sha256() { shasum -a 256 "$1" | cut -d' ' -f1; }
fi

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

if ! curl -fsSL --retry 3 -o "$tmp/SHA256SUMS" "$BASE/SHA256SUMS"; then
  echo "release $TAG has no SHA256SUMS at $BASE (is it released?)" >&2
  exit 1
fi

for tool in "${@:-meroctl}"; do
  stamp="$ROOT/.$tool-tag"
  if [ -x "$BIN/$tool" ] && [ "$(cat "$stamp" 2>/dev/null)" = "$TAG" ]; then
    echo "$tool $TAG already in $BIN"
    continue
  fi
  archive="${tool}_$target.tar.gz"
  want="$(awk -v f="$archive" '$2 == f || $2 == "*"f { print $1 }' "$tmp/SHA256SUMS")"
  if [ -z "$want" ]; then
    echo "release $TAG lists no $archive in its SHA256SUMS" >&2
    exit 1
  fi
  curl -fsSL --retry 3 -o "$tmp/$archive" "$BASE/$archive"
  got="$(sha256 "$tmp/$archive")"
  if [ "$got" != "$want" ]; then
    echo "$archive does not match release $TAG's SHA256SUMS (got $got, want $want)" >&2
    exit 1
  fi
  tar -xzf "$tmp/$archive" -C "$tmp" "$tool"
  mkdir -p "$BIN"
  chmod 0755 "$tmp/$tool"
  mv -f "$tmp/$tool" "$BIN/$tool"
  echo "$TAG" >"$stamp"
  echo "$tool $TAG installed in $BIN"
done

case ":$PATH:" in
  *":$BIN:"*) ;;
  *) echo "add $BIN to your PATH: export PATH=\"$BIN:\$PATH\"" ;;
esac
