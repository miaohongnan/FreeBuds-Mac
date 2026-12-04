#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
BUILD="$ROOT/build"
TMP="$BUILD/.tmp"
APP="$BUILD/FreeBuds.app"
WIDGET="$APP/Contents/PlugIns/FreeBudsWidget.appex"

# 最低系统版本：macOS 12 Monterey（Intel Mac 与 Apple Silicon 都能覆盖）。
# 需要更高版本时用 MACOS_MIN=13.0 ./build.sh 覆盖。
MACOS_MIN="${MACOS_MIN:-12.0}"

# 架构：默认只编本机（Intel 上就是 x86_64，Apple Silicon 上就是 arm64）；
# 想要通用二进制用 ARCHS="universal" ./build.sh（同时出 arm64 + x86_64）。
ARCHS="${ARCHS:-$(uname -m)}"
if [ "$ARCHS" = "universal" ]; then
    ARCHS="arm64 x86_64"
fi

# Widget 扩展：手写 .appex 在 macOS 14+ 需要正常签名才不会被 ExtensionKit 挡掉，
# 所以默认不构建，需要时 ENABLE_WIDGET=1 ./build.sh。
ENABLE_WIDGET="${ENABLE_WIDGET:-0}"

echo "==> Target: macOS $MACOS_MIN, arch: $ARCHS"

echo "==> Cleaning"
rm -rf "$APP" "$TMP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$TMP"

APP_BINS=()
WIDGET_BINS=()

for arch in $ARCHS; do
    echo "==> Building app ($arch)"
    xcrun swiftc -O -target "$arch-apple-macosx$MACOS_MIN" \
        "$ROOT"/src/*.swift \
        -framework AppKit -framework SwiftUI -framework IOBluetooth -framework WidgetKit \
        -o "$TMP/FreeBuds-$arch"
    APP_BINS+=("$TMP/FreeBuds-$arch")

    if [ "$ENABLE_WIDGET" = "1" ]; then
        echo "==> Building widget extension ($arch)"
        xcrun swiftc -O -parse-as-library -target "$arch-apple-macosx$MACOS_MIN" \
            "$ROOT/widget/Widget.swift" \
            -framework WidgetKit -framework SwiftUI \
            -o "$TMP/FreeBudsWidget-$arch"
        WIDGET_BINS+=("$TMP/FreeBudsWidget-$arch")
    fi
done

echo "==> Linking (lipo)"
xcrun lipo -create "${APP_BINS[@]}" -output "$APP/Contents/MacOS/FreeBuds"

if [ "$ENABLE_WIDGET" = "1" ]; then
    mkdir -p "$WIDGET/Contents/MacOS" "$WIDGET/Contents/Resources"
    xcrun lipo -create "${WIDGET_BINS[@]}" -output "$WIDGET/Contents/MacOS/FreeBudsWidget"
fi

rm -rf "$TMP"

echo "==> Writing Info.plists"
cat > "$APP/Contents/Info.plist" <<PLIST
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
    <key>CFBundleShortVersionString</key><string>1.1.0</string>
    <key>CFBundleVersion</key><string>3</string>
    <key>LSMinimumSystemVersion</key><string>$MACOS_MIN</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSBluetoothAlwaysUsageDescription</key><string>连接 FreeBuds 耳机以读取电量、佩戴状态并控制降噪模式。</string>
    <key>NSBluetoothPeripheralUsageDescription</key><string>连接 FreeBuds 耳机以读取电量、佩戴状态并控制降噪模式。</string>
    <key>NSSupportsAutomaticTermination</key><false/>
    <key>NSSupportsSuddenTermination</key><false/>
</dict>
</plist>
PLIST

if [ "$ENABLE_WIDGET" = "1" ]; then
    cat > "$WIDGET/Contents/Info.plist" <<PLIST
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
    <key>CFBundleShortVersionString</key><string>1.1.0</string>
    <key>CFBundleVersion</key><string>3</string>
    <key>LSMinimumSystemVersion</key><string>$MACOS_MIN</string>
    <key>CFBundleSupportedPlatforms</key><array><string>MacOSX</string></array>
    <key>DTPlatformName</key><string>macosx</string>
    <key>UIDeviceFamily</key><array><integer>6</integer></array>
    <key>EXAppExtensionAttributes</key><dict><key>EXExtensionPointIdentifier</key><string>com.apple.widgetkit-extension</string></dict>
    <key>NSExtension</key>
    <dict>
        <key>NSExtensionPointIdentifier</key><string>com.apple.widgetkit-extension</string>
    </dict>
</dict>
</plist>
PLIST
fi

echo "==> Signing (ad-hoc)"
if [ -d "$WIDGET" ]; then
    codesign --force --entitlements "$ROOT/widget.entitlements" -s - "$WIDGET"
fi
codesign --force -s - "$APP"

echo "==> Done: $APP"
echo "    archs: $(xcrun lipo -archs "$APP/Contents/MacOS/FreeBuds")"
