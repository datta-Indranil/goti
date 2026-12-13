#!/usr/bin/env bash
# One-time project setup on a developer machine with Flutter >= 3.47 (3.50 recommended).
#
#   tool/bootstrap.sh
#
# 1. Generates the Android / iOS / macOS / Windows platform folders (flutter create
#    never overwrites existing files such as lib/ or pubspec.yaml).
# 2. Applies GOTI's platform configuration (tool/configure_platforms.py).
# 3. Fetches packages, runs code generation, applies `dart fix` (const constructors etc.),
#    formats, analyzes and tests.
set -euo pipefail
cd "$(dirname "$0")/.."

flutter --version

flutter create \
  --project-name goti \
  --org app.goti \
  --platforms=android,ios,macos,windows \
  --no-pub \
  .

# flutter create adds a counter-app smoke test when none exists; it does not apply to GOTI.
if [ -f test/widget_test.dart ] && grep -q "Counter increments smoke test" test/widget_test.dart; then
  rm test/widget_test.dart
fi

python3 tool/configure_platforms.py

flutter pub get
dart run build_runner build --delete-conflicting-outputs
dart fix --apply
dart format lib test
flutter analyze
flutter test

echo
echo "Bootstrap complete. Run the app with:"
echo "  flutter run --dart-define-from-file=env/dev.json"
