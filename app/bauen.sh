#!/bin/zsh
# Baut den Rust-Kern und "Heft.app" in diesen Ordner. Nur Command Line Tools, kein Xcode, keine Installation.
# SDK 26.5: ab SDK 27 ist @State ein Makro, dessen Plugin den Command Line Tools fehlt.
set -e
cd "${0:a:h}"
export DEVELOPER_DIR=/Library/Developer/CommandLineTools
SDK=$DEVELOPER_DIR/SDKs/MacOSX26.5.sdk
APP="${0:a:h}/Heft.app"
A="$APP/Contents"
(cd kern && PATH="$HOME/.cargo/bin:$PATH" cargo build --release)
NEU=$(mktemp -d)
trap 'rm -rf "$NEU"' EXIT
swiftc -O -wmo -num-threads 8 -swift-version 5 -default-isolation MainActor -sdk "$SDK" -target arm64-apple-macos26.0 quelle/*.swift -o "$NEU/heft"
mkdir -p "$A/MacOS" "$A/Resources"
mv -f "$NEU/heft" "$A/MacOS/heft"
cp kern/target/release/heft-kern "$NEU/heft-kern" && mv -f "$NEU/heft-kern" "$A/MacOS/heft-kern"
rm -rf "$A/Resources/beispiel"; cp -R beispiel "$A/Resources/beispiel"
cp kern/standard.toml "$A/Resources/standard.toml"
mkdir -p "$A/Resources/bin" && cp bin/heft "$A/Resources/bin/heft" && chmod +x "$A/Resources/bin/heft"   # Terminal-Befehl, siehe quelle/Verknuepfung.swift
cp ressourcen/mermaid.min.js "$A/Resources/mermaid.min.js"   # Mermaid (MIT), offline gerendert, siehe THIRD_PARTY_LICENSES.md
cp THIRD_PARTY_LICENSES.md "$A/Resources/THIRD_PARTY_LICENSES.md"
PATH="$HOME/.cargo/bin:$PATH" python3 lizenzen.py "$A/Resources/THIRD_PARTY_CRATES.txt" >/dev/null   # Lizenztexte der gelinkten Rust-Pakete
cp symbol/Heft.icns "$A/Resources/Heft.icns"   # Rabe mit Federschnabel
cat > "$A/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.heft.app</string>
<key>CFBundleName</key><string>Heft</string>
<key>CFBundleIconFile</key><string>Heft</string>
<key>CFBundleExecutable</key><string>heft</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.3.2</string>
<key>CFBundleDevelopmentRegion</key><string>de</string>
<key>CFBundleLocalizations</key><array><string>de</string></array>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>CFBundleURLTypes</key><array><dict><key>CFBundleURLName</key><string>Heft-Link</string><key>CFBundleURLSchemes</key><array><string>heft</string></array></dict></array>
<key>CFBundleDocumentTypes</key><array><dict><key>CFBundleTypeName</key><string>Markdown</string><key>CFBundleTypeRole</key><string>Editor</string><key>LSHandlerRank</key><string>Default</string><key>LSItemContentTypes</key><array><string>net.daringfireball.markdown</string></array></dict><dict><key>CFBundleTypeName</key><string>Word-Dokument</string><key>CFBundleTypeRole</key><string>Viewer</string><key>LSHandlerRank</key><string>Alternate</string><key>LSItemContentTypes</key><array><string>org.openxmlformats.wordprocessingml.document</string></array></dict></array>
</dict></plist>
P
codesign -s - -f "$A/MacOS/heft-kern" 2>/dev/null
codesign -s - -f "$APP" 2>/dev/null
echo "gebaut: $APP"
# Installieren: neue Version nach /Applications (erst daneben kopieren, dann tauschen; eine laufende Heft-App läuft weiter). HEFT_NICHT_INSTALLIEREN=1 überspringt das.
if [[ -z "$HEFT_NICHT_INSTALLIEREN" ]]; then
  rm -rf /Applications/.Heft-neu.app && ditto "$APP" /Applications/.Heft-neu.app && rm -rf /Applications/Heft.app && mv /Applications/.Heft-neu.app /Applications/Heft.app \
    && /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f /Applications/Heft.app && echo "installiert: /Applications/Heft.app"
fi
