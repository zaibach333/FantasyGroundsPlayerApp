#!/usr/bin/env bash
# Builds the macOS or Linux companion and desktop app and adds them to deploy/.
# (The Windows companion, Windows app and Android APK come from build_deploy.ps1.)
#
#   tools/build_deploy.sh [--skip-tests] [--skip-app]
#
# Needs: python3, Flutter (with the desktop toolchain for this OS).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEPLOY="$ROOT/deploy"
SKIP_TESTS=0; SKIP_APP=0
for a in "$@"; do
  case "$a" in --skip-tests) SKIP_TESTS=1;; --skip-app) SKIP_APP=1;; esac
done
case "$(uname -s)" in
  Darwin) OS=macos; OSNAME=macOS;;
  Linux) OS=linux; OSNAME=Linux;;
  *) echo "Run tools/build_deploy.ps1 on Windows."; exit 1;;
esac

PY="$ROOT/companion/.venv/bin/python"
[ -x "$PY" ] || python3 -m venv "$ROOT/companion/.venv"
"$PY" -m pip install -q -r "$ROOT/companion/requirements-dev.txt"

if [ $SKIP_TESTS -eq 0 ]; then
  "$PY" -m pytest "$ROOT/extension/tests" "$ROOT/companion/tests" -q
  [ $SKIP_APP -eq 1 ] || (cd "$ROOT/app" && flutter test)
fi

mkdir -p "$DEPLOY/extension" "$DEPLOY/companion" "$DEPLOY/app"
"$PY" "$ROOT/tools/package_ext.py"
cp "$ROOT/build/TableLink.ext" "$DEPLOY/extension/TableLink.ext"

(cd "$ROOT/companion" && "$PY" -m PyInstaller --noconfirm --clean --onefile --console \
  --name "FGUTableLink-Companion-$OS" --add-data "$ROOT/layouts:layouts" --icon "$ROOT/companion/icon.png" \
  --distpath "$ROOT/build/dist" --workpath "$ROOT/build/pyi" --specpath "$ROOT/build" tablelink_companion.py)
cp "$ROOT/build/dist/FGUTableLink-Companion-$OS" "$DEPLOY/companion/"

if [ $SKIP_APP -eq 0 ]; then
  cd "$ROOT/app"
  flutter build "$OS" --release --no-tree-shake-icons   # full icon font on desktop
  if [ "$OS" = macos ]; then
    APP="$(ls -d build/macos/Build/Products/Release/*.app | head -1)"
    (cd "$(dirname "$APP")" && ditto -c -k --keepParent "$(basename "$APP")" "$DEPLOY/app/FGUTableLink-$OSNAME.zip")
  else
    tar -C build/linux/x64/release/bundle -czf "$DEPLOY/app/FGUTableLink-$OSNAME.tar.gz" .
  fi
  # The companion again, also hosting the app for browsers.
  flutter build web --release --no-web-resources-cdn
  rm -rf "$ROOT/build/web" && cp -R build/web "$ROOT/build/web"
  find "$ROOT/build/web" -name '*.symbols' -delete
  (cd "$ROOT/companion" && "$PY" -m PyInstaller --noconfirm --clean --onefile --console \
    --name "FGUTableLink-Companion-Web-$OS" --add-data "$ROOT/layouts:layouts" --add-data "$ROOT/build/web:web" \
    --icon "$ROOT/companion/icon.png" --distpath "$ROOT/build/dist" --workpath "$ROOT/build/pyi-web" \
    --specpath "$ROOT/build" tablelink_companion.py)
  cp "$ROOT/build/dist/FGUTableLink-Companion-Web-$OS" "$DEPLOY/companion/"
fi
echo "Done:"; find "$DEPLOY" -type f | sort
