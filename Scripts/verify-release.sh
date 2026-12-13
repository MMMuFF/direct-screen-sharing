#!/bin/bash
# No developer credentials. Verify the exact ZIP users will receive.
set -euo pipefail
repo=${1:?Expected owner/repository}
assets=${2:?Expected release files}
tmp=$(mktemp -d)
trap 'rm -r "$tmp"' EXIT
app="$tmp/Direct Screen Sharing.app"
info="$app/Contents/Info.plist"
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
base="https://github.com/$repo/releases"
archive=Direct-Screen-Sharing.zip
build/Verify "$assets" "$base/download/v$version/$archive" Info.plist Release/PublicKey
ditto -x -k "$assets/$archive" "$tmp"
codesign --verify --deep --strict "$app"
codesign --verify -R='anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13] exists' "$app"
xcrun stapler validate -q "$app"
for key in CFBundleIdentifier CFBundleVersion CFBundleShortVersionString LSMinimumSystemVersion \
  SUEnableAutomaticChecks SUAutomaticallyUpdate SUVerifyUpdateBeforeExtraction SURequireSignedFeed \
  SUSignedFeedFailureExpirationInterval SUSendsSystemProfile SUScheduledCheckInterval; do
  sourceValue=$(plutil -extract "$key" raw Info.plist)
  packageValue=$(plutil -extract "$key" raw "$info")
  [[ "$sourceValue" == "$packageValue" ]] || { echo "Mismatched $key"; exit 1; }
done
[[ $(plutil -extract SUPublicEDKey raw "$info") == "$(cat Release/PublicKey)" ]]
[[ $(plutil -extract SUFeedURL raw "$info") == "$base/latest/download/appcast.xml" ]]
echo "Verified Developer ID, notarization, release metadata and future update settings."
