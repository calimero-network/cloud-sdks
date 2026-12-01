#!/usr/bin/env bash
# Checks client.sh on a product with only a Python client and one with only a JS client:
# gen, check, test and pack touch only the language present, the newest ABI sets the version,
# and a product with neither is refused. meroctl is a stand-in; test and pack install the
# clients' real dependencies (network).
set -euo pipefail

SRC=$(cd "$(dirname "$0")" && pwd -P)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }
# A core release whose mero-js and mero-py exist, so test and pack can install them.
TAG=$("$SRC/client.sh" version confidential-kv | cut -d' ' -f2)

mkdir -p "$T/scripts" "$T/meroctl/$TAG/bin"
cp "$SRC/client.sh" "$SRC/pack-requirements.txt" "$T/scripts/"
printf '#!/usr/bin/env bash\n' >"$T/scripts/install-meroctl.sh"
cat >"$T/meroctl/$TAG/bin/meroctl" <<'SH'
#!/usr/bin/env bash
while [ $# -gt 0 ]; do
  case "$1" in --lang) lang=$2 ;; -o) out=$2 ;; esac
  shift
done
mkdir -p "$out"
case "$lang" in
  ts) echo 'export const generated = 1;' >"$out/client.ts" ;;
  python) echo 'GENERATED = 1' >"$out/client.py" ;;
esac
SH
chmod +x "$T/scripts/install-meroctl.sh" "$T/meroctl/$TAG/bin/meroctl"
export MEROCTL_ROOT=$T/meroctl

# <product> <version>...: released ABIs at each version, on core $TAG.
abi() {
  local product=$1 version
  shift
  mkdir -p "$T/$product/abi"
  for version in "$@"; do
    echo '{}' >"$T/$product/abi/$version.json"
    echo "$TAG" >"$T/$product/abi/$version.core-tag"
  done
}

# Python only: confidential-sql, whose newest ABI is 0.10.0 (after 0.9.0 and its own pre-release).
abi confidential-sql 0.9.0 0.10.0-rc.1 0.10.0
py=$T/confidential-sql/py
mkdir -p "$py/calimero_confidential_sql" "$py/tests"
cat >"$py/pyproject.toml" <<'TOML'
[build-system]
requires = ["setuptools>=77"]
build-backend = "setuptools.build_meta"
[project]
name = "calimero-confidential-sql"
version = "0.0.0"
dependencies = ["mero-py"]
[project.optional-dependencies]
test = ["pytest"]
[tool.setuptools]
packages = ["calimero_confidential_sql"]
TOML
echo 'from .client import GENERATED' >"$py/calimero_confidential_sql/__init__.py"
printf 'from calimero_confidential_sql import GENERATED\n\n\ndef test_generated():\n    assert GENERATED == 1\n' >"$py/tests/test_it.py"

# JS only: confidential-docs.
abi confidential-docs 0.1.0
js=$T/confidential-docs/js
mkdir -p "$js/src"
cat >"$js/package.json" <<'JSON'
{
  "name": "@calimero-network/confidential-docs",
  "version": "0.0.0",
  "files": ["src"],
  "scripts": { "build": "true", "typecheck": "true", "test": "test -f src/generated/client.ts" }
}
JSON

# Neither: private-inference.
abi private-inference 0.1.0

cd "$T"
git init -q && git config user.email t@t && git config user.name t && git config commit.gpgsign false
run() { scripts/client.sh "$@" >"$T/out.txt" 2>&1 || { cat "$T/out.txt" >&2; return 1; }; }

run gen confidential-sql || fail "gen of a Python-only client"
[ ! -e confidential-sql/js ] || fail "gen wrote a JS client for a Python-only product"
grep -q '^version = "0.10.0"$' "$py/pyproject.toml" || fail "gen did not stamp the newest ABI's version: $(grep '^version' "$py/pyproject.toml")"
run gen confidential-docs || fail "gen of a JS-only client"
[ ! -e confidential-docs/py ] || fail "gen wrote a Python client for a JS-only product"
[ "$(node -p 'require("./confidential-docs/js/package.json").version')" = 0.1.0 ] || fail "gen did not stamp the JS version"
git add -A && git commit -qm fixture

for product in confidential-sql confidential-docs; do
  run check "$product" || fail "check of $product right after gen"
  run test "$product" || fail "test of $product"
done

run pack confidential-sql "$T/sql" || fail "pack of a Python-only client"
[ "$(cd "$T/sql" && printf '%s ' *)" = "calimero_confidential_sql-0.10.0-py3-none-any.whl calimero_confidential_sql-0.10.0.tar.gz " ] || fail "pack of a Python-only client wrote $(cd "$T/sql" && echo *)"
run pack confidential-docs "$T/docs" || fail "pack of a JS-only client"
[ "$(cd "$T/docs" && echo *)" = calimero-network-confidential-docs-0.1.0.tgz ] || fail "pack of a JS-only client wrote $(cd "$T/docs" && echo *)"

! run gen private-inference 2>/dev/null || fail "gen of a product with no client package"
grep -q "neither" "$T/out.txt" || fail "a product with no client package is not refused by name: $(cat "$T/out.txt")"

rm "$T/confidential-docs/abi/0.1.0.core-tag"
! run gen confidential-docs 2>/dev/null || fail "gen of an ABI with no core tag"
grep -q "core-tag is missing" "$T/out.txt" || fail "an ABI with no core tag is not refused by name: $(cat "$T/out.txt")"

echo "client.sh language checks passed"
