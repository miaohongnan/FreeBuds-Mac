#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
BUILD="$ROOT/build"
APP="$BUILD/FreeBuds.app"
WIDGET="$APP/Contents/PlugIns/FreeBudsWidget.appex"
SDK_TARGET="arm64-apple-macosx14.0"

echo "==> Cleaning"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$WIDGET/Contents/MacOS" "$WIDGET/Contents/Resources"

echo "==> Building app"
xcrun swiftc -O -target "$SDK_TARGET" \
    "$ROOT"/src/*.swift \
    -framework AppKit -framework SwiftUI -framework IOBluetooth -framework WidgetKit \
    -o "$APP/Contents/MacOS/FreeBuds"

echo "==> Building widget extension"
xcrun swiftc -O -parse-as-library -target "$SDK_TARGET" \
    "$ROOT/widget/Widget.swift" \
    -framework WidgetKit -framework SwiftUI \
    -o "$WIDGET/Contents/MacOS/FreeBudsWidget"

echo "==> Writing Info.plists"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>zh_CN</string>
    <key>CFBundleExecutable</key><string>FreeBuds</string>
    <key>CFBundleIdentifier</key><string>com.local.freebuds</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleName</key><string>FreeBuds</string>
    <key>CFBundleDisplayName</key><string>FreeBuds</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0.1</string>
    <key>CFBundleVersion</key><string>2</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSBluetoothAlwaysUsageDescription</key><string>连接 FreeBuds 耳机以读取电量、佩戴状态并控制降噪模式。</string>
    <key>NSBluetoothPeripheralUsageDescription</key><string>连接 FreeBuds 耳机以读取电量、佩戴状态并控制降噪模式。</string>
    <key>NSSupportsAutomaticTermination</key><false/>
    <key>NSSupportsSuddenTermination</key><false/>
</dict>
</plist>
PLIST

cat > "$WIDGET/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>zh_CN</string>
    <key>CFBundleExecutable</key><string>FreeBudsWidget</string>
    <key>CFBundleIdentifier</key><string>com.local.freebuds.widget</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleName</key><string>FreeBudsWidget</string>
    <key>CFBundleDisplayName</key><string>FreeBuds 耳机</string>
    <key>CFBundlePackageType</key><string>XPC!</string>
    <key>CFBundleShortVersionString</key><string>1.0.1</string>
    <key>CFBundleVersion</key><string>2</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>CFBundleSupportedPlatforms</key><array><string>MacOSX</string></array>
<key>DTPlatformName</key><string>macosx</string>
<key>DTPlatformVersion</key><string>27.0</string>
<key>UIDeviceFamily</key><array><integer>6</integer></array>
<key>EXAppExtensionAttributes</key><dict><key>EXExtensionPointIdentifier</key><string>com.apple.widgetkit-extension</string></dict>
<key>NSExtension</key>
    <dict>
        <key>NSExtensionPointIdentifier</key><string>com.apple.widgetkit-extension</string>
    </dict>
</dict>
</plist>
PLIST

echo "==> Signing (ad-hoc)"
codesign --force --entitlements "$ROOT/widget.entitlements" -s - "$WIDGET"
codesign --force -s - "$APP"

echo "==> Done: $APP"
