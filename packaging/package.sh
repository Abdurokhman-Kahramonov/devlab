#!/usr/bin/env bash
# Builds the devlab app image and installer for the current OS (project.md 12.1, D16):
#   jlink runtime + devlab-cli.jar (launcher main) + devlab-app.jar + content/ (labs, vms, vm-lib).
# Usage: packaging/package.sh [VERSION]   (after `./mvnw clean package`; JAVA_HOME = JDK 25)
# Output: target/dist/devlab-<version>-<os>-<arch>.{zip|tar.gz} and the native installer.
# Set SKIP_INSTALLER=1 to build only the app image + archive (no WiX needed on Windows).
set -euo pipefail

VERSION=${1:-0.3.0}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUT="$ROOT/target/dist"
WORK="$ROOT/target/package"
JDK_BIN="${JAVA_HOME:?JAVA_HOME must point to JDK 25}/bin"

case "$(uname -s)" in
  MINGW* | MSYS* | CYGWIN*) os=windows ;;
  Darwin) os=macos ;;
  Linux) os=linux ;;
  *) echo "Unsupported OS: $(uname -s)" >&2; exit 1 ;;
esac
case "$(uname -m)" in
  x86_64 | amd64) arch=x64 ;;
  arm64 | aarch64) arch=arm64 ;;
  *) arch=$(uname -m) ;;
esac
name="devlab-$VERSION-$os-$arch"
# macOS app bundles can't have a version starting with 0 (jpackage refuses it). While devlab is
# 0.x, the bundle's internal version is 1.<minor>.<patch>; file names and `devlab --version` (from
# the jar) still show the real version.
app_version=$VERSION
if [ "$os" = macos ] && [ "${VERSION%%.*}" = 0 ]; then
  app_version="1.${VERSION#*.}"
fi

rm -rf "$WORK" "$OUT"
mkdir -p "$WORK/input/lib" "$WORK/input/content" "$OUT"

echo "== Runtime (jlink)"
modules=$(grep -v '^#' "$ROOT/packaging/modules.txt" | grep -v '^$' | paste -sd, -)
"$JDK_BIN/jlink" --add-modules "$modules" --include-locales=en,uz \
  --strip-debug --no-header-files --no-man-pages --compress=zip-6 \
  --output "$WORK/runtime"

echo "== Input"
cp "$ROOT"/devlab-cli/target/devlab-cli-*.jar "$WORK/input/devlab-cli.jar"
cp "$ROOT"/devlab-cli/target/lib/*.jar "$WORK/input/lib/"
cp "$ROOT"/devlab-app/target/devlab-app-*.jar "$WORK/input/devlab-app.jar"
cp -r "$ROOT/labs" "$ROOT/vms" "$ROOT/vm-lib" "$WORK/input/content/"
# The CLI jar's manifest finds its libraries as lib/devlab-core-<version>.jar etc.

echo "== App image (jpackage)"
# The app itself: used for the app image, and on Windows for the MSI too (see Installer).
# $APPDIR is expanded by the jpackage launcher at run time, not by this shell.
# shellcheck disable=SC2016
app_opts=(--name devlab --app-version "$app_version" --vendor devlab
  --description "devlab, a free local DevOps lab"
  --input "$WORK/input" --main-jar devlab-cli.jar --main-class dev.devlab.cli.DevlabCli
  --runtime-image "$WORK/runtime" --java-options '-Ddevlab.app-dir=$APPDIR')
if [ "$os" = windows ]; then
  app_opts+=(--win-console --add-launcher "devlab-ui=$ROOT/packaging/devlab-ui.properties")
fi
"$JDK_BIN/jpackage" --type app-image "${app_opts[@]}" --dest "$WORK/image"

echo "== Archive"
cd "$WORK/image"
if [ "$os" = linux ]; then
  tar -czf "$OUT/$name.tar.gz" devlab
elif [ "$os" = windows ]; then
  powershell.exe -NoProfile -Command \
    "Compress-Archive -Path 'devlab' -DestinationPath '$(cygpath -w "$OUT/$name.zip")'"
else
  ditto -c -k --keepParent devlab.app "$OUT/$name.zip"
fi

if [ "${SKIP_INSTALLER:-0}" = 1 ]; then
  ls -l "$OUT"
  exit 0
fi

echo "== Installer"
from=(--app-image "$WORK/image/devlab")
installer_opts=()
case "$os" in
  windows)
    # Built from the app definition, not the app image: from an app image, jpackage (JDK 25) loses
    # the devlab-ui launcher's own shortcut settings, and the only fallback (--win-shortcut) would
    # give the console launcher shortcuts too.
    from=("${app_opts[@]}")
    # A fixed upgrade code lets a newer MSI replace an older install. Per-user, in the default
    # %LOCALAPPDATA%\devlab (owner-only); no folder chooser: a folder like C:\devlab would be
    # writable by other local users, who could then replace the app.
    installer_opts=(--type msi --win-per-user-install --win-menu-group devlab
      --win-upgrade-uuid 7c2a7b3e-5f0e-4d4b-9a51-0d3c9f1e6a21)
    ;;
  macos)
    from=(--app-image "$WORK/image/devlab.app")
    installer_opts=(--type dmg)
    ;;
  linux)
    installer_opts=(--type deb --linux-shortcut --linux-package-name devlab
      --linux-app-category devel --linux-deb-maintainer "devlab <noreply@github.com>")
    ;;
esac
if [ "$os" = windows ]; then
  "$JDK_BIN/jpackage" "${from[@]}" --dest "$WORK/installer" "${installer_opts[@]}"
else
  "$JDK_BIN/jpackage" --name devlab --app-version "$app_version" --vendor devlab \
    --description "devlab, a free local DevOps lab" \
    "${from[@]}" --dest "$WORK/installer" "${installer_opts[@]}"
fi
for f in "$WORK"/installer/*; do
  ext="${f##*.}"
  cp "$f" "$OUT/$name.$ext"
done
ls -l "$OUT"
