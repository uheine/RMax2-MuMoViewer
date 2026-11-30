#!/bin/zsh
# Archiviert RMax2 MuMoViewer und lädt den Build zu App Store Connect (TestFlight) hoch.
# Voraussetzung: App-Eintrag mit Bundle-ID com.uheine.RMax2MuMoViewer existiert in App Store Connect,
# und in Xcode ist ein Account des Teams RA75678CL9 angemeldet.
set -euo pipefail
cd "$(dirname "$0")/.."

xcodegen generate
ARCHIVE="build/RMax2MuMoViewer.xcarchive"
rm -rf "$ARCHIVE"

xcodebuild archive \
  -project RMax2MuMoViewer.xcodeproj \
  -scheme RMax2MuMoViewer \
  -configuration Release \
  -destination 'generic/platform=macOS' \
  -archivePath "$ARCHIVE" \
  -allowProvisioningUpdates

xcodebuild -exportArchive \
  -archivePath "$ARCHIVE" \
  -exportOptionsPlist scripts/ExportOptions.plist \
  -exportPath build/export \
  -allowProvisioningUpdates
