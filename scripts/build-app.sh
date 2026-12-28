#!/bin/zsh
# Builds build/EdgePad.app. With a "Local Code Signing" certificate in the keychain (or the one named
# in SIGN_IDENTITY) macOS keeps the permissions between builds; without it the signature is ad hoc.
set -e
cd "${0:A:h}/.."
swift build -c release --product EdgePad
APP=build/EdgePad.app
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# A new file instead of overwriting: changing the binary of a running app makes macOS kill it.
rm -f "$APP/Contents/MacOS/EdgePad"
cp "$(swift build -c release --show-bin-path)/EdgePad" "$APP/Contents/MacOS/EdgePad"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>dev.jugo.edgepad</string>
<key>CFBundleName</key><string>EdgePad</string>
<key>CFBundleExecutable</key><string>EdgePad</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.1</string>
<key>CFBundleVersion</key><string>2</string>
<key>CFBundleDevelopmentRegion</key><string>es</string>
<key>LSMinimumSystemVersion</key><string>14.4</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
if [[ -z "$SIGN_IDENTITY" ]]; then
  SIGN_IDENTITY=-
  # Without -v: a self-signed certificate signs fine even though it is not a trusted one.
  if security find-identity -p codesigning | grep -q '"Local Code Signing"'; then SIGN_IDENTITY="Local Code Signing"; fi
fi
codesign --force --sign "$SIGN_IDENTITY" "$APP"
[[ "$SIGN_IDENTITY" == - ]] && echo "Signed ad hoc: macOS will ask for the permissions again" || echo "Signed with $SIGN_IDENTITY"
echo "Built $APP"
