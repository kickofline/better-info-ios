#!/usr/bin/env bash
# Archive, sign, verify and (with "upload") send to TestFlight.
#   scripts/release.sh          build and verify build/release/<build>/export/BetterINFO.ipa
#   scripts/release.sh upload   the same, then validate and upload
# App Store Connect settings come from $BETTERINFO_RELEASE_ENV: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH, APPLE_TEAM_ID.
set -euo pipefail
cd "$(dirname "$0")/.."
set -a; . "${BETTERINFO_RELEASE_ENV:?set this to your private settings file}"; set +a
ID=com.drewdettmer.betterinfo
BUILD="${BUILD_NUMBER:-$(date -u +%Y%m%d%H%M)}"
OUT="$PWD/build/release/$BUILD"; APP="$OUT/App.xcarchive/Products/Applications/BetterINFO.app"
die() { echo "release: $*" >&2; exit 1; }
[[ ! -e "$OUT" ]] || die "$OUT already exists"
mkdir -p "$OUT"
xcodegen generate --quiet
xcodebuild archive -quiet -project BetterINFO.xcodeproj -scheme BetterINFO -configuration Release -destination 'generic/platform=iOS' \
  -archivePath "$OUT/App.xcarchive" -derivedDataPath build/dd-release CURRENT_PROJECT_VERSION="$BUILD" DEVELOPMENT_TEAM="$APPLE_TEAM_ID"
cat > "$OUT/export.plist" <<P
<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict>
<key>method</key><string>app-store-connect</string><key>destination</key><string>export</string><key>teamID</key><string>$APPLE_TEAM_ID</string>
<key>signingStyle</key><string>manual</string><key>signingCertificate</key><string>Apple Distribution</string>
<key>provisioningProfiles</key><dict><key>$ID</key><string>Better INFO App Store</string><key>$ID.widgets</key><string>Better INFO Widgets App Store</string></dict>
<key>uploadSymbols</key><true/><key>manageAppVersionAndBuildNumber</key><false/></dict></plist>
P
xcodebuild -exportArchive -quiet -archivePath "$OUT/App.xcarchive" -exportPath "$OUT/export" -exportOptionsPlist "$OUT/export.plist"
IPA="$(ls "$OUT"/export/*.ipa)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT; unzip -q "$IPA" -d "$T"; A="$(ls -d "$T"/Payload/*.app)"
p() { /usr/libexec/PlistBuddy -c "Print :$1" "$A/Info.plist"; }
[[ "$(p CFBundleIdentifier)" == "$ID" && "$(p CFBundleVersion)" == "$BUILD" ]] || die "wrong bundle id or build number"
codesign --verify --deep --strict "$A"
W="$A/PlugIns/BetterINFOWidgets.appex"
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$W/Info.plist")" == "$BUILD" ]] || die "the widgets are missing or have another build number"
for part in "$A" "$W"; do
  [[ "$(codesign -dvv "$part" 2>&1)" == *"Authority=Apple Distribution"* ]] || die "$part is not signed for distribution"
  codesign -d --entitlements - --xml "$part" > "$T/ent.plist" 2>/dev/null
  [[ "$(/usr/libexec/PlistBuddy -c 'Print :get-task-allow' "$T/ent.plist")" == false ]] || die "get-task-allow must be false"
  # Without the shared group the widgets can't read anything the app saved.
  [[ "$(/usr/libexec/PlistBuddy -c 'Print :keychain-access-groups' "$T/ent.plist")" == *"$APPLE_TEAM_ID.$ID.shared"* ]] || die "$part can't reach the shared Keychain group"
  [[ "$(/usr/libexec/PlistBuddy -c 'Print :SharedKeychainGroup' "$part/Info.plist")" == "$APPLE_TEAM_ID.$ID.shared" ]] || die "$part names the wrong Keychain group"
done
if grep -aq 'localhost:4173' "$A/BetterINFO" "$W/BetterINFOWidgets"; then die "the release binary mentions the mock server"; fi
echo "release: $IPA ($(p CFBundleShortVersionString) build $BUILD) verified"
[[ "${1:-}" == upload ]] || exit 0
export API_PRIVATE_KEYS_DIR="$(dirname "$ASC_KEY_PATH")"
xcrun altool --validate-app -f "$IPA" -t ios --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID"
xcrun altool --upload-app -f "$IPA" -t ios --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID"
