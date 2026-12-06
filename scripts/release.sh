#!/bin/sh
# Builds Glifftop for release: signed with the Developer ID, notarized and stapled, in a DMG that
# is itself signed, notarized and stapled. For a tag, it runs the gate first and drafts the
# GitHub release last.
#
#   scripts/release.sh --local          a release build to try on this Mac; no gate, no release
#   scripts/release.sh v0.1.0-alpha.1   the gate, the build, then a draft GitHub release
#
# A tag is v<MARKETING_VERSION> from Config/Shared.xcconfig, with an optional -suffix that makes
# the release a pre-release. The script never pushes: GitHub makes the tag, at HEAD, when the
# maintainer publishes the draft.
#
# Needs Xcode, gh for a tag, the Developer ID Application certificate in the keychain, and
# Config/release.local (git-ignored), read as text, never run:
#   TEAM_ID=<the Apple Developer team id>
#   NOTARY_PROFILE=<a profile saved by xcrun notarytool store-credentials>
# Output: .build/release/<version>/: Glifftop-<version>.dmg, or Glifftop-<tag without v>.dmg for a
# tag, and SHA256SUMS.
set -eu
cd "$(dirname "$0")/.."
config=Config/release.local
out_root=.build/release

die() { echo "release: $*" >&2 && exit 1; }
usage() { echo "usage: scripts/release.sh --local | v<version>[-suffix]" >&2 && exit 2; }
say() { echo "release: $*"; }

[ $# -eq 1 ] || usage
# A tag's suffix is dot-separated letters and digits, as semantic versioning's pre-release.
case $1 in
--local) tag= ;;
*) printf '%s\n' "$1" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z]+(\.[0-9A-Za-z]+)*)?$' || usage
   tag=$1 ;;
esac
version=$(sed -n 's/^MARKETING_VERSION = //p' Config/Shared.xcconfig)
[ "$(printf '%s\n' "$version" | wc -l)" -eq 1 ] && printf '%s\n' "$version" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' ||
    die "Config/Shared.xcconfig needs one MARKETING_VERSION, a version such as 0.1.0"
macos=$(sed -n 's/^MACOSX_DEPLOYMENT_TARGET = \([0-9]*\).*/\1/p' Config/Shared.xcconfig)
if [ -n "$tag" ]; then
    base=${tag#v}
    [ "${base%%-*}" = "$version" ] || die "tag $tag isn't for version $version (Config/Shared.xcconfig)"
fi

[ -f "$config" ] || die "no $config; see the top of scripts/release.sh"
setting() { sed -n "s/^$1=//p" "$config" | head -1; }
team=$(setting TEAM_ID)
profile=$(setting NOTARY_PROFILE)
[ -n "$team" ] && [ -n "$profile" ] || die "$config needs TEAM_ID= and NOTARY_PROFILE="
identity=$(security find-identity -v -p codesigning |
    sed -n "s/.*\"\(Developer ID Application: .* ($team)\)\".*/\1/p" | head -1)
[ -n "$identity" ] || die "no valid Developer ID Application identity for team $team in the keychain"

if [ -n "$tag" ]; then
    gh auth status >/dev/null 2>&1 || die "gh isn't signed in to GitHub (gh auth login)"
    [ -z "$(git status --porcelain)" ] || die "the tree has changes; a release is built from a clean main"
    git fetch --quiet origin main
    [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || die "HEAD isn't origin/main"
    remote=$(git ls-remote --tags origin "refs/tags/$tag") || die "couldn't read origin's tags"
    [ -z "$remote" ] || die "the tag $tag exists on origin"
    if gh release view "$tag" >/dev/null 2>&1; then die "a release $tag exists"; fi
    say "running the gate"
    scripts/test.sh || die "the gate failed"
fi

dir=$out_root/$version
rm -rf "$dir"
mkdir -p "$dir"
archive=$dir/Glifftop.xcarchive
app=$dir/export/Glifftop.app

say "archiving $version"
xcodebuild -quiet -project Glifftop.xcodeproj -scheme Glifftop -configuration Release \
    -destination 'generic/platform=macOS' -derivedDataPath "$out_root/derived" \
    -archivePath "$archive" archive

say "exporting with $identity"
cat >"$dir/ExportOptions.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key><string>developer-id</string>
    <key>teamID</key><string>$team</string>
    <key>signingStyle</key><string>manual</string>
    <key>signingCertificate</key><string>Developer ID Application</string>
    <key>destination</key><string>export</string>
</dict>
</plist>
EOF
xcodebuild -exportArchive -archivePath "$archive" -exportPath "$dir/export" \
    -exportOptionsPlist "$dir/ExportOptions.plist" -quiet

say "checking the signatures"
shipped=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
[ "$shipped" = "$version" ] || die "the app's version is $shipped, not $version"
codesign --verify --deep --strict "$app" || die "codesign --verify failed"
for code in "$app" "$app/Contents/Helpers/glifftop-askpass"; do
    name=${code##*/}
    info=$(codesign -dvv "$code" 2>&1)
    case $info in *"Authority=Developer ID Application: "*"($team)"*) ;; *) die "$name isn't signed with the Developer ID" ;; esac
    case $info in *"Timestamp="*) ;; *) die "$name has no secure timestamp" ;; esac
    flags=$(printf '%s\n' "$info" | sed -n 's/.*flags=0x[0-9a-f]*(\([^)]*\)).*/\1/p')
    case ,$flags, in *,runtime,*) ;; *) die "$name lacks the hardened runtime" ;; esac
    if codesign -d --entitlements - --xml "$code" 2>/dev/null | grep -q get-task-allow; then
        die "$name has the get-task-allow entitlement, which notarization refuses"
    fi
done

# Submits $1 to Apple's notary service and waits; anything but Accepted prints the log and stops.
notarize() {
    say "notarizing ${1##*/} (this takes a few minutes)"
    # notarytool may exit non-zero for a rejection too; its JSON still holds the verdict and id.
    result=$(xcrun notarytool submit "$1" --keychain-profile "$profile" --wait --output-format json) || true
    id=$(printf '%s' "$result" | plutil -extract id raw -o - - 2>/dev/null) ||
        die "notarytool couldn't submit ${1##*/}"
    status=$(printf '%s' "$result" | plutil -extract status raw -o - - 2>/dev/null) || status=unknown
    if [ "$status" != Accepted ]; then
        xcrun notarytool log "$id" --keychain-profile "$profile" >&2 || true
        die "the notary service answered $status for ${1##*/}"
    fi
}
# Gatekeeper's verdict on $1, with spctl's extra arguments after it.
gatekeeper() {
    target=$1
    shift
    verdict=$(spctl -a -vv "$@" "$target" 2>&1) || true
    case $verdict in *"source=Notarized Developer ID"*) ;; *) die "Gatekeeper refuses ${target##*/}: $verdict" ;; esac
}

ditto -c -k --keepParent "$app" "$dir/Glifftop-notarize.zip"
notarize "$dir/Glifftop-notarize.zip"
xcrun stapler staple "$app"
gatekeeper "$app"

say "making the disk image"
stage=$dir/dmg
mkdir "$stage"
ditto "$app" "$stage/Glifftop.app"
ln -s /Applications "$stage/Applications"
cp LICENSE NOTICE "$stage/"
# A tag's DMG carries its suffix, so two pre-releases of one version differ.
name=Glifftop-$version
[ -z "$tag" ] || name=Glifftop-${tag#v}
dmg=$dir/$name.dmg
hdiutil create -quiet -volname Glifftop -srcfolder "$stage" -fs APFS -format UDZO "$dmg"
codesign --sign "$identity" --timestamp "$dmg"
notarize "$dmg"
xcrun stapler staple "$dmg"
gatekeeper "$dmg" -t open --context context:primary-signature
(cd "$dir" && shasum -a 256 "$name.dmg" >SHA256SUMS)

if [ -n "$tag" ]; then
    case $tag in *-*) prerelease=--prerelease ;; *) prerelease= ;; esac
    say "drafting the GitHub release $tag"
    # $prerelease is one word or none.
    gh release create "$tag" --draft $prerelease --target "$(git rev-parse HEAD)" \
        --title "Glifftop ${tag#v}" --notes "Glifftop ${tag#v}, for macOS $macos.

Open $name.dmg and drag Glifftop to Applications. It is signed with a Developer ID
and notarized by Apple. SHA256SUMS holds the disk image's SHA-256." \
        "$dmg" "$dir/SHA256SUMS"
    say "drafted; read it on GitHub, then publish it there"
else
    say "built $dmg"
fi
