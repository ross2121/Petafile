#!/bin/zsh
set -e
cd "$(dirname "$0")/.."
swift build -c release
APP=build/Petalfile.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Petalfile "$APP/Contents/MacOS/Petalfile"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Petalfile</string>
<key>CFBundleIdentifier</key><string>xyz.youval.petalfile</string>
<key>CFBundleExecutable</key><string>Petalfile</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSServices</key><array>
<dict>
<key>NSMenuItem</key><dict><key>default</key><string>Sort with Petalfile</string></dict>
<key>NSMessage</key><string>sortFiles</string>
<key>NSPortName</key><string>Petalfile</string>
<key>NSSendFileTypes</key><array><string>public.item</string></array>
</dict>
<dict>
<key>NSMenuItem</key><dict><key>default</key><string>Rename with Petalfile</string></dict>
<key>NSMessage</key><string>renameFiles</string>
<key>NSPortName</key><string>Petalfile</string>
<key>NSSendFileTypes</key><array><string>public.item</string></array>
</dict>
</array>
<key>NSFocusStatusUsageDescription</key><string>Petalfile stays quiet, with no sounds or notes at the notch, while you are in a Focus. Nothing leaves your Mac.</string>
<key>NSCalendarsFullAccessUsageDescription</key><string>Petalfile names photos after events like birthdays and trips in your Calendar. Nothing leaves your Mac.</string>
<key>NSContactsUsageDescription</key><string>Petalfile names photos after birthdays in your Contacts. Nothing leaves your Mac.</string>
<key>NSSpeechRecognitionUsageDescription</key><string>Petalfile reads recordings on your Mac to name and find them.</string>
<key>NSRemovableVolumesUsageDescription</key><string>Petalfile imports photos and videos from your camera card.</string>
<key>NSDesktopFolderUsageDescription</key><string>Petalfile reads and sorts files in folders you choose.</string>
<key>NSDownloadsFolderUsageDescription</key><string>Petalfile reads and sorts files in folders you choose.</string>
</dict></plist>
PLIST
codesign --force --sign - "$APP"
echo "$APP"
