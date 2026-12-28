#!/usr/bin/env bash
# Builds the web that Cloudflare publishes next to the API, into app/build/web.
# Without Flutter, as in Workers Builds, it downloads the version below first.
#
# Usage: scripts/build-web.sh
set -euo pipefail

FLUTTER_VERSION=3.50.1
cd "$(dirname "$0")/.."

if ! command -v flutter >/dev/null; then
  sdk="${FLUTTER_SDK_DIR:-$HOME/.flutter-$FLUTTER_VERSION}"
  if [ ! -x "$sdk/bin/flutter" ]; then
    git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$FLUTTER_VERSION" https://github.com/flutter/flutter.git "$sdk"
  fi
  export PATH="$sdk/bin:$PATH"
fi

cd app
flutter pub get --enforce-lockfile
# API_URL is empty because the API is at the same address as the web.
flutter build web --release --no-web-resources-cdn --dart-define=API_URL=
# Otherwise every visit would tell Google the IP of the customer.
grep -q '"useLocalCanvasKit":true' build/web/index.html
# Without either of them, Cloudflare would answer `/` with the app instead of the public page.
test -s build/web/landing.html
test -s build/web/_redirects
