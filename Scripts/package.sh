#!/bin/bash
# Called via Infisical only after the clean build and tests pass.
set -euo pipefail
umask 077
repo=${1:?Expected owner/repository}
assets=${2:?Expected output directory}
[[ "$repo" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]]
identity=${DSS_SIGNING_IDENTITY:?Expected a Developer ID certificate fingerprint}
seed=${DSS_SPARKLE_PRIVATE_KEY:?Missing update signing key}
notaryKey=${DSS_NOTARY_KEY_BASE64:?Missing notarization private key}
keyID=${DSS_NOTARY_KEY_ID:?Missing notarization key ID}
issuer=${DSS_NOTARY_ISSUER:?Missing notarization issuer}
unset DSS_SIGNING_IDENTITY DSS_SPARKLE_PRIVATE_KEY DSS_NOTARY_KEY_BASE64 DSS_NOTARY_KEY_ID DSS_NOTARY_ISSUER
[[ "$identity" =~ ^[0-9A-Fa-f]{40}$ ]]
tmp=$(mktemp -d)
trap 'rm -r "$tmp"' EXIT
app="$tmp/Direct Screen Sharing.app"
plist="$app/Contents/Info.plist"
archive=Direct-Screen-Sharing.zip
base="https://github.com/$repo/releases"
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
url="$base/download/v$version/$archive"
mkdir -p "$assets"
ditto --noextattr --norsrc "build/Direct Screen Sharing.app" "$app"
plutil -insert SUPublicEDKey -string "$(cat Release/PublicKey)" "$plist"
plutil -insert SUFeedURL -string "$base/latest/download/appcast.xml" "$plist"
bash Scripts/sign.sh "$app" "$identity"
codesign --verify --strict -R='anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13] exists' "$app"
pack() {
  ditto -c -k --keepParent --norsrc --noextattr "$app" "$1"
}
pack "$tmp/submit.zip"
printf '%s' "$notaryKey" | base64 -D > "$tmp/notary.p8"
unset notaryKey
credentials=(--key "$tmp/notary.p8" --key-id "$keyID" --issuer "$issuer")
xcrun notarytool submit "$tmp/submit.zip" "${credentials[@]}" \
  --wait --timeout 60m --output-format json > "$tmp/submission.json"
id=$(plutil -extract id raw "$tmp/submission.json")
status=$(plutil -extract status raw "$tmp/submission.json")
echo "Apple notarization $id $status"
if [[ "$status" != Accepted ]]; then
  xcrun notarytool log "$id" "${credentials[@]}"
  exit 1
fi
unlink "$tmp/notary.p8"
xcrun stapler staple -q "$app"
# A private build umask must not make the installed app or its ticket
# unreadable by a second login on the same Mac. Only the app is public.
chmod -R a+rX,go-w "$app"
xcrun stapler validate -q "$app"
syspolicy_check distribution "$app"
pack "$assets/$archive"
DSS_SPARKLE_PRIVATE_KEY="$seed" bash Scripts/appcast.sh "$assets" "$plist" "$url"
unset seed
build/Verify "$assets" "$url" Info.plist Release/PublicKey
