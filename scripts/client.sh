#!/usr/bin/env bash
# A product's typed clients, <product>/js (npm @calimero-network/<product>) and/or <product>/py
# (PyPI calimero-<product>), generated from its newest released ABI <product>/abi/<version>.json
# by the meroctl of the core release <product>/abi/<version>.core-tag names.
#
#   scripts/client.sh gen <product>             regenerate its clients and stamp the ABI's version and
#                                               core tag into package.json and pyproject.toml
#   scripts/client.sh check <product>           gen, then fail if that changed or added any file
#   scripts/client.sh test <product>            each client's typecheck and tests
#   scripts/client.sh pack <product> <out-dir>  the npm tarball, the Python sdist and wheel,
#                                               refused unless each is at the ABI's version
#   scripts/client.sh version <product>         the newest ABI's version and its core tag
#
# meroctl goes to MEROCTL_ROOT/<tag> (default ~/.cache/calimero-clients) via install-meroctl.sh.
# Needs node, npm and python3 >= 3.9.
set -euo pipefail

SCRIPTS=$(cd "$(dirname "$0")" && pwd -P)
ROOT=$(cd "$SCRIPTS/.." && pwd -P)
MEROCTL_ROOT=${MEROCTL_ROOT:-$HOME/.cache/calimero-clients}
JS_PEER=@calimero-network/mero-js # the client the generated TypeScript runs on
PY_DEP=mero-py                    # the distribution of `calimero`, the module the generated Python imports

die() {
  echo "error: $*" >&2
  exit 1
}

# Sets product, dir, module, js and py (the package dirs, empty when that language has none),
# abi, version, tag and their PEP 440 spellings for <product>.
load() {
  product=${1:?product}
  [[ $product =~ ^[a-z0-9][a-z0-9-]*$ ]] || die "$product is not a product name"
  dir=$product
  [ -d "$ROOT/$dir/abi" ] || die "$product has no released ABI ($dir/abi)"
  module=calimero_${product//-/_}
  js='' py=''
  [ ! -f "$ROOT/$dir/js/package.json" ] || js=$dir/js
  [ ! -f "$ROOT/$dir/py/pyproject.toml" ] || py=$dir/py
  [ -n "$js$py" ] || die "$product has neither js/package.json nor py/pyproject.toml"
  read -r version tag py_version py_tag < <(python3 -I - "$ROOT/$dir/abi" <<'PY'
import pathlib, re, sys

def key(v):
    m = re.fullmatch(r"(\d+)\.(\d+)\.(\d+)(?:-([0-9A-Za-z.-]+))?", v)
    if not m:
        sys.exit(f"{v}.json in {sys.argv[1]} is not named for a version like 0.3.0")
    *core, pre = m.groups()
    ids = [(0, int(i), "") if i.isdigit() else (1, 0, i) for i in (pre or "").split(".")]
    return tuple(map(int, core)), pre is None, ids

abi = pathlib.Path(sys.argv[1])
versions = [p.stem for p in abi.glob("*.json")]
if not versions:
    sys.exit(f"{abi} holds no <version>.json")
version = max(versions, key=key)
tag_file = abi / f"{version}.core-tag"
tag = tag_file.read_text().strip() if tag_file.is_file() else ""
if not tag:
    sys.exit(f"{tag_file} is missing or empty: it names the core release the ABI was built with")
pep440 = lambda v: re.sub(r"-(rc|beta|alpha)\.?", lambda m: {"rc": "rc", "beta": "b", "alpha": "a"}[m[1]], v)
print(version, tag, pep440(version), pep440(tag))
PY
  )
  [ -n "${py_tag:-}" ] || die "no version or core tag for $product"
  abi=$ROOT/$dir/abi/$version.json
}

gen_js() {
  "$meroctl" app codegen --abi "$abi" --name "$product" --lang ts --no-openapi -o "$ROOT/$js/src/generated" >&2
  cd "$ROOT/$js"
  local before
  before=$(cat package.json)
  npm pkg set "version=$version" "peerDependencies.$JS_PEER=>=$tag" "devDependencies.$JS_PEER=$tag"
  # npm's lockfile flags differ by platform, so the lock is rewritten only for a changed package.json.
  if [ "$before" != "$(cat package.json)" ] || [ ! -f package-lock.json ]; then
    npm install --package-lock-only --ignore-scripts --no-audit --no-fund >&2
  fi
  cd - >/dev/null
}

gen_py() {
  "$meroctl" app codegen --abi "$abi" --name "$product" --lang python --no-openapi -o "$ROOT/$py/$module" >&2
  python3 -I - "$ROOT/$py/pyproject.toml" "$py_version" "$PY_DEP>=$py_tag" "$PY_DEP" <<'PY'
import re, sys

path, version, dep, name = sys.argv[1:]
text = open(path).read()
text, versions = re.subn(r'(?m)^version = ".*"$', f'version = "{version}"', text, count=1)
text, deps = re.subn(rf'"{re.escape(name)}[^"]*"', f'"{dep}"', text, count=1)
if versions != 1 or deps != 1:
    sys.exit(f"{path}: no `version = ...` line or no {name} dependency to stamp")
open(path, "w").write(text)
PY
}

gen() {
  load "$1"
  MEROCTL_TAG=$tag MEROCTL_ROOT=$MEROCTL_ROOT/$tag "$SCRIPTS/install-meroctl.sh" >&2
  meroctl=$MEROCTL_ROOT/$tag/bin/meroctl
  [ -z "$js" ] || gen_js
  [ -z "$py" ] || gen_py
  echo "$product client: $version, on core $tag" >&2
}

check() {
  gen "$1"
  local untracked
  untracked=$(git -C "$ROOT" ls-files --others --exclude-standard -- "$dir")
  if ! git -C "$ROOT" --no-pager diff --exit-code -- "$dir" >&2 || [ -n "$untracked" ]; then
    die "the $product client is not what its $version ABI generates (above${untracked:+; new: $untracked}): run scripts/client.sh gen $product and commit the result"
  fi
  echo "$product client matches its $version ABI" >&2
}

venv() {
  local env
  env=$(mktemp -d)
  python3 -m venv "$env"
  echo "$env"
}

test_() {
  load "$1"
  [ -z "$js" ] || (cd "$ROOT/$js" && npm ci --ignore-scripts --no-audit --no-fund && npm run typecheck && npm test)
  [ -n "$py" ] || return 0
  local env
  env=$(venv)
  trap 'rm -rf "$env"' RETURN
  "$env/bin/pip" install -q "$ROOT/${py}[test]"
  # pytest, not `python -m pytest`: the tests import the installed package, not the source tree.
  "$env/bin/pytest" -p no:cacheprovider "$ROOT/$py/tests"
}

pack() {
  load "$1"
  local out=${2:?out-dir}
  mkdir -p "$out"
  out=$(cd "$out" && pwd -P)
  # No dependency's install script runs, and the Python build uses only the hash-pinned tools.
  local want=() tarball env
  if [ -n "$js" ]; then
    (cd "$ROOT/$js" && npm ci --ignore-scripts --no-audit --no-fund >&2 && npm run build >&2 &&
      npm pack --ignore-scripts --pack-destination "$out" >&2)
    tarball=$(cd "$ROOT/$js" && node -p 'require("./package.json").name.replace("@", "").replace("/", "-")')
    want+=("$tarball-$version.tgz")
  fi
  if [ -n "$py" ]; then
    env=$(venv)
    trap 'rm -rf "$env"' RETURN
    "$env/bin/pip" install -q --require-hashes --no-deps -r "$SCRIPTS/pack-requirements.txt"
    "$env/bin/python" -m build --no-isolation --outdir "$out" "$ROOT/$py" >&2
    want+=("$module-$py_version.tar.gz" "$module-$py_version-py3-none-any.whl")
  fi
  for file in "${want[@]}"; do
    [ -f "$out/$file" ] || die "packing did not write $file: is every package at the ABI's version $version? (client.sh check $product)"
  done
  [ "$(find "$out" -type f | wc -l)" -eq "${#want[@]}" ] || die "$out holds more than ${want[*]}"
  printf '%s\n' "${want[@]}"
}

case "${1:-}" in
  gen | check) "$1" "${2:-}" ;;
  test) test_ "${2:-}" ;;
  pack) pack "${2:-}" "${3:-}" ;;
  version)
    load "${2:-}"
    echo "$version $tag"
    ;;
  *)
    sed -n '2,/^set /s/^# \{0,1\}//p' "$0"
    exit 2
    ;;
esac
