#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
app="$work/root/Applications/Quorra.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$work/Q.iconset" "$work/components" dist
cp Info.plist "$app/Contents/"
cp icons/*.png "$app/Contents/Resources/"
for n in 16 32 128 256 512; do
  sips -z "$n" "$n" icons/quorra.png --out "$work/Q.iconset/icon_${n}x${n}.png" >/dev/null
  sips -z "$((2*n))" "$((2*n))" icons/quorra.png --out "$work/Q.iconset/icon_${n}x${n}@2x.png" >/dev/null
done
iconutil -c icns "$work/Q.iconset" -o "$app/Contents/Resources/Quorra.icns"
plutil -lint Info.plist
grep -Fq '"holdToTalk":true, "review":false, "autoPaste":true' Quorra.swift
grep -Fq 'press.selectItem(at:(defaults || holdMode) ? 1 : 0)' Quorra.swift
grep -Fq 'flow.selectItem(at:defaults ? 2' Quorra.swift
clang test_paste.c -o "$work/test"
"$work/test"
xcrun swiftc -swift-version 5 Punctuation.swift test_marks.swift -o "$work/marks"
"$work/marks"
cp Quorra.swift "$work/main.swift"
xcrun clang -target arm64-apple-macos13.0 -c Shortcuts.c -o "$work/Shortcuts.o"
xcrun swiftc -O -swift-version 5 -target arm64-apple-macos13.0 -import-objc-header Shortcuts.h "$work/main.swift" Punctuation.swift "$work/Shortcuts.o" -framework Carbon -framework Cocoa -framework Speech -framework AVFoundation -framework ApplicationServices -o "$app/Contents/MacOS/Quorra"
case "${1:-test}" in
  release)
    : "${APP_IDENTITY:?Developer ID Application}" "${PKG_IDENTITY:?Developer ID Installer}" "${NOTARY_PROFILE:?Keychain profile}"
    codesign --force --options runtime --entitlements Release.entitlements --timestamp --sign "$APP_IDENTITY" "$app"
    ;;
  test) codesign --force --sign - "$app" ;;
  *) exit 2 ;;
esac
codesign --verify --strict "$app"
pkgbuild --analyze --root "$work/root" "$work/list.plist"
/usr/libexec/PlistBuddy -c 'Set :0:BundleIsRelocatable false' "$work/list.plist"
pkgbuild --scripts scripts --root "$work/root" --component-plist "$work/list.plist" --identifier at.knockknock.quorra.prototype.pkg --version 0.8.0 --install-location / "$work/components/Quorra.pkg"
out=dist/Quorra-Mac-0.8.0.pkg
productbuild --resources resources --distribution Distribution.xml --package-path "$work/components" "$work/test.pkg"
if [[ "${1:-test}" == release ]]; then
  productsign --sign "$PKG_IDENTITY" --timestamp "$work/test.pkg" "$work/signed.pkg"
  pkgutil --check-signature "$work/signed.pkg"
  xcrun notarytool submit "$work/signed.pkg" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$work/signed.pkg"
  xcrun stapler validate "$work/signed.pkg"
  spctl --assess --type install -v "$work/signed.pkg"
  out=dist/Quorra-Mac-0.8.0-release.pkg
  mv "$work/signed.pkg" "$out"
else
  mv "$work/test.pkg" "$out"
fi
pkgutil --expand-full "$out" "$work/check"
binary=$(find "$work/check" -path '*/Quorra.app/Contents/MacOS/Quorra' -type f -print -quit)
cmp "$binary" "$app/Contents/MacOS/Quorra"
lipo "$binary" -verify_arch arm64
shasum -a 256 "$out"
