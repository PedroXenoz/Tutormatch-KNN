#!/usr/bin/env bash
set -euo pipefail

FLUTTER_VERSION="${FLUTTER_VERSION:-3.47.8}"
FLUTTER_HOME="${HOME}/flutter-${FLUTTER_VERSION}"
API_BASE_URL="${API_BASE_URL:?Set API_BASE_URL to the deployed API URL}"

case "$API_BASE_URL" in
  https://*) ;;
  *)
    echo "API_BASE_URL must use HTTPS for the deployed web app." >&2
    exit 1
    ;;
esac

if [ ! -x "${FLUTTER_HOME}/bin/flutter" ]; then
  git clone --depth 1 --branch "$FLUTTER_VERSION" \
    https://github.com/flutter/flutter.git "$FLUTTER_HOME"
fi

export PATH="${FLUTTER_HOME}/bin:${PATH}"
flutter config --no-analytics
flutter pub get
flutter build web --release --dart-define="API_BASE_URL=${API_BASE_URL}"
