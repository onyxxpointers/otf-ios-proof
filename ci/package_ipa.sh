#!/bin/bash
# usage: package_ipa.sh <scheme> <output.ipa>
# Archives unsigned, then ad-hoc signs inner bundles first so a re-signer finds the
# entitlements it has to carry over.
set -euo pipefail
scheme=$1
out=$PWD/$2
xcodebuild archive -project OtfProof.xcodeproj -scheme "$scheme" -destination "generic/platform=iOS" \
  -archivePath "build/$scheme.xcarchive" CODE_SIGNING_ALLOWED=NO CODE_SIGN_IDENTITY="" \
  CURRENT_PROJECT_VERSION="${GITHUB_RUN_NUMBER:-1}" -quiet
rm -rf stage && mkdir -p stage/Payload "$(dirname "$out")"
cp -R "build/$scheme.xcarchive/Products/Applications/$scheme.app" stage/Payload/
app=stage/Payload/$scheme.app

entitlements_for() {
  case $1 in
    OtfProof.app) echo OtfProof/OtfProof.entitlements ;;
    OtfProofWidget.appex) echo OtfProofWidget/OtfProofWidget.entitlements ;;
    OtfSpike.app) echo OtfSpike/OtfSpike.entitlements ;;
    OtfSpikeWidget.appex) echo OtfSpikeWidget/Widget.entitlements ;;
    *) echo "no entitlements known for $1" >&2; return 1 ;;
  esac
}
sign() {
  local ents
  ents=$(entitlements_for "$(basename "$1")")
  codesign --force --sign - --generate-entitlement-der --entitlements "$ents" "$1"
}
find "$app" -depth \( -name "*.framework" -o -name "*.dylib" \) -print0 | xargs -0 -r -n1 codesign --force --sign -
for appex in "$app"/PlugIns/*.appex; do sign "$appex"; done
sign "$app"

(cd stage && zip -qry "$out" Payload)

# Check the finished archive, not the build folder, with both codesign and our own parser.
rm -rf check && mkdir check && unzip -q "$out" -d check
codesign --verify --deep --strict "check/Payload/$scheme.app"
for b in "check/Payload/$scheme.app" "check/Payload/$scheme.app"/PlugIns/*.appex; do
  echo "== $(basename "$b")"
  codesign -d --entitlements - --xml "$b" 2>/dev/null | plutil -convert xml1 -o - -
done
python3 -I ci/verify_ipa.py "$out"
