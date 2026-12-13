#!/usr/bin/env bash
# REL-0 signing spike: can an .xcarchive be exported for the App Store with
# nothing but an App Store Connect API key? Run it on a Mac with no Apple
# account in Xcode and no distribution certificate in the keychain.
#
# Usage:
#   ASC_KEY_ID=... ASC_ISSUER_ID=... spike/ios-export.sh App.xcarchive TEAM_ID [expected.entitlements]
#
# The exported app's entitlements are compared with the archived app's, or
# with the expected .entitlements file when given (an archive built with
# --no-codesign carries none of its own).
#
# The key file must be at ~/.appstoreconnect/private_keys/AuthKey_<ASC_KEY_ID>.p8.
# Prints what it found and exits non-zero on the first failed check.
set -euo pipefail

archive="${1:?archive path}"
team_id="${2:?team id}"
expected="${3:-}"
: "${ASC_KEY_ID:?}" "${ASC_ISSUER_ID:?}"
key="$HOME/.appstoreconnect/private_keys/AuthKey_${ASC_KEY_ID}.p8"
[[ -f "$key" ]] || { echo "missing $key" >&2; exit 1; }
[[ -d "$archive" ]] || { echo "missing $archive" >&2; exit 1; }

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

echo "== Distribution identities in the keychain before export"
security find-identity -v -p codesigning | grep -E "Apple Distribution|iPhone Distribution" || echo "  none"

cat > "$work/options.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>teamID</key><string>${team_id}</string>
  <key>signingStyle</key><string>automatic</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
</dict>
</plist>
PLIST

echo "== Exporting with the API key only"
xcodebuild -exportArchive \
  -archivePath "$archive" \
  -exportOptionsPlist "$work/options.plist" \
  -exportPath "$work/out" \
  -allowProvisioningUpdates \
  -authenticationKeyPath "$key" \
  -authenticationKeyID "$ASC_KEY_ID" \
  -authenticationKeyIssuerID "$ASC_ISSUER_ID"

ipa=$(ls "$work"/out/*.ipa)
echo "== Exported $(basename "$ipa")"

echo "== Entitlements: archive vs exported app"
app_in_archive=$(ls -d "$archive"/Products/Applications/*.app)
(cd "$work" && unzip -q "$ipa" -d ipa)
app_in_ipa=$(ls -d "$work"/ipa/Payload/*.app)
if [[ -n "$expected" ]]; then
  plutil -convert xml1 -o "$work/archive.plist" "$expected"
  echo "  (expected: $expected)"
else
  codesign -d --entitlements :- "$app_in_archive" 2>/dev/null | plutil -convert xml1 -o "$work/archive.plist" -
fi
codesign -d --entitlements :- "$app_in_ipa" 2>/dev/null | plutil -convert xml1 -o "$work/ipa.plist" -
# Compare in Ruby: plutil key paths split on dots, and most entitlement keys
# (com.apple.developer.*) contain dots.
ignored="application-identifier com.apple.developer.team-identifier get-task-allow"
# shellcheck disable=SC2016 # Ruby code, not shell expansions
if ! ruby -rjson -e '
  expected = JSON.parse(`plutil -convert json -o - #{ARGV[0]}`)
  actual = JSON.parse(`plutil -convert json -o - #{ARGV[1]}`)
  ignored = ARGV[2].split
  lost = []
  expected.each do |key, value|
    next if ignored.include?(key)
    if actual.key?(key)
      puts "  kept    #{key}#{actual[key] == value ? "" : " (value differs: #{actual[key].inspect})"}"
    else
      puts "  LOST    #{key}"
      lost << key
    end
  end
  exit(lost.empty? ? 0 : 1)
' "$work/archive.plist" "$work/ipa.plist" "$ignored"; then
  lost=1
fi
echo "  aps-environment: $(plutil -extract aps-environment raw -o - "$work/ipa.plist" 2>/dev/null || echo n/a)"

echo "== Signing identity of the exported app"
codesign -dvv "$app_in_ipa" 2>&1 | grep -E "^Authority=" | head -1

echo "== Distribution identities in the keychain after export"
security find-identity -v -p codesigning | grep -E "Apple Distribution|iPhone Distribution" || echo "  none (cloud-managed)"

[[ -z "${lost:-}" ]] || { echo "Entitlements were lost in export." >&2; exit 1; }
echo "OK: exported with the API key only."
