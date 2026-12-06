#!/usr/bin/env bash
# Smoke test of the packaged app image (after package.sh): the bundled runtime starts the CLI, the
# CLI starts the app from the image (D15), the API answers with the bundled labs, and quit works.
# Uses a throw-away data folder; touches no VMs.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
IMAGE="$ROOT/target/package/image"
case "$(uname -s)" in
  MINGW* | MSYS* | CYGWIN*) devlab="$IMAGE/devlab/devlab.exe" ;;
  Darwin) devlab="$IMAGE/devlab.app/Contents/MacOS/devlab" ;;
  *) devlab="$IMAGE/devlab/bin/devlab" ;;
esac
home=$(mktemp -d)
if command -v cygpath >/dev/null; then
  home=$(cygpath -w "$home")
fi
export JAVA_TOOL_OPTIONS="-Ddevlab.home=$home"
trap '"$devlab" quit >/dev/null 2>&1 || true; rm -rf "$home"' EXIT

"$devlab" --version
out=$("$devlab" list 2>&1) || { echo "$out"; cat "$home/logs/app-console.log" || true; exit 1; }
echo "$out"
grep -q "1.1-shell-basics" <<<"$out" || { echo "Lab list is missing the Module 1 labs." >&2; exit 1; }
"$devlab" hint 1.1 1 >/dev/null
"$devlab" quit
echo "Smoke test passed."
