#!/bin/bash
# Generates the Xcode project and builds "Coupon Clipper.app" into mac/build/.
# Needs Xcode (not only the Command Line Tools) and XcodeGen (brew install xcodegen).
set -euo pipefail
cd "$(dirname "$0")"
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
config="${1:-Release}"
mkdir -p build
xcodegen generate --quiet
if ! xcodebuild -project CouponClipper.xcodeproj -scheme CouponClipper -configuration "$config" \
  -derivedDataPath build/dd -quiet build > build/log.txt 2>&1; then
  grep -E "error" build/log.txt | sort -u | head -40
  exit 1
fi
rm -rf "build/Coupon Clipper.app"
cp -R "build/dd/Build/Products/$config/Coupon Clipper.app" "build/Coupon Clipper.app"
echo "built mac/build/Coupon Clipper.app"
if [ "${1:-}" = "--install" ] || [ "${2:-}" = "--install" ]; then
  rm -rf "/Applications/Coupon Clipper.app"
  cp -R "build/Coupon Clipper.app" /Applications/
  echo "installed /Applications/Coupon Clipper.app"
fi
