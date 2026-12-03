#!/usr/bin/env bash
set -euo pipefail
umask 077

: "${WREADER_DISTRIBUTION_P12_BASE64:?Missing the W Reader signing identity}"
: "${WREADER_PROFILE_BASE64:?Missing the W Reader provisioning profile}"
: "${APP_STORE_CONNECT_API_KEY_JSON:?Missing the App Store Connect upload key}"
: "${BUILD_NUMBER:?Missing the internal build number}"

work=$(mktemp -d "${RUNNER_TEMP}/wreader-sign.XXXXXX")
keychain="$work/signing.keychain-db"
profile_path=
cleanup() {
  security delete-keychain "$keychain" >/dev/null 2>&1 || true
  if [[ -n "$profile_path" ]]; then rm -f "$profile_path"; fi
  rm -rf "$work"
}
trap cleanup EXIT

printf '%s' "$WREADER_DISTRIBUTION_P12_BASE64" | base64 -D > "$work/distribution.p12"
printf '%s' "$WREADER_PROFILE_BASE64" | base64 -D > "$work/profile.mobileprovision"
security cms -D -i "$work/profile.mobileprovision" > "$work/profile.plist"
team=QJ63494GZJ
bundle=com.blw.wreader.ios
profile_uuid=$(/usr/libexec/PlistBuddy -c 'Print UUID' "$work/profile.plist")
[[ $(/usr/libexec/PlistBuddy -c 'Print Entitlements:application-identifier' "$work/profile.plist") == "$team.$bundle" ]]
[[ $(/usr/libexec/PlistBuddy -c 'Print Entitlements:get-task-allow' "$work/profile.plist") == false ]]
profile_dir="$HOME/Library/MobileDevice/Provisioning Profiles"
mkdir -p "$profile_dir"
profile_path="$profile_dir/$profile_uuid.mobileprovision"
cp "$work/profile.mobileprovision" "$profile_path"

keychain_password=$(openssl rand -hex 24)
security create-keychain -p "$keychain_password" "$keychain"
security set-keychain-settings -lut 3600 "$keychain"
security unlock-keychain -p "$keychain_password" "$keychain"
security import "$work/distribution.p12" -k "$keychain" -P '' -T /usr/bin/codesign -T /usr/bin/security
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$keychain_password" "$keychain" >/dev/null
security list-keychains -d user -s "$keychain" "$HOME/Library/Keychains/login.keychain-db"
security find-identity -v -p codesigning "$keychain" | grep -q 'Apple Distribution:'

python3 - "$work" "$profile_uuid" "$team" "$bundle" <<'PY'
import json, os, pathlib, plistlib, sys
work, profile, team, bundle = sys.argv[1:]
directory = pathlib.Path(work)
api = json.loads(os.environ["APP_STORE_CONNECT_API_KEY_JSON"])
(directory / "upload.p8").write_text(api["key"])
(directory / "issuer").write_text(api["issuer_id"])
(directory / "key-id").write_text(api["key_id"])
options = dict(method="app-store-connect", destination="upload", teamID=team,
               signingStyle="manual", signingCertificate="Apple Distribution",
               provisioningProfiles={bundle: profile}, uploadSymbols=True,
               manageAppVersionAndBuildNumber=False, testFlightInternalTestingOnly=True)
(directory / "export.plist").write_bytes(plistlib.dumps(options))
PY
unset WREADER_DISTRIBUTION_P12_BASE64 WREADER_PROFILE_BASE64 APP_STORE_CONNECT_API_KEY_JSON

xcodebuild archive -project ios/WReader.xcodeproj -scheme WReader -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$work/WReader.xcarchive" \
  DEVELOPMENT_TEAM="$team" CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="Apple Distribution" \
  PROVISIONING_PROFILE_SPECIFIER="$profile_uuid" CURRENT_PROJECT_VERSION="$BUILD_NUMBER"
app="$work/WReader.xcarchive/Products/Applications/WReader.app"
codesign --verify --deep --strict "$app"
[[ $(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Info.plist") == "$bundle" ]]
[[ $(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' "$app/Info.plist") == "$BUILD_NUMBER" ]]
xcodebuild -exportArchive -archivePath "$work/WReader.xcarchive" -exportPath "$work/output" \
  -exportOptionsPlist "$work/export.plist" -authenticationKeyPath "$work/upload.p8" \
  -authenticationKeyID "$(cat "$work/key-id")" -authenticationKeyIssuerID "$(cat "$work/issuer")"
