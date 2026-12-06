#!/bin/sh
# Tests scripts/release.sh in a temporary copy of the parts of the repository it reads, with
# stub tools on PATH and a stub gate (scripts/test.sh): no build, no signing, no network. Each
# stub appends its command line to $STUB_DIR/calls. The version comes from the real
# Config/Shared.xcconfig.
set -u
cd "$(dirname "$0")/../.."
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
version=$(sed -n 's/^MARKETING_VERSION = //p' Config/Shared.xcconfig)
fail=0

repo=$T/repo
mkdir -p "$repo/scripts" "$repo/Config" "$T/bin"
cp scripts/release.sh "$repo/scripts/"
cp Config/Shared.xcconfig "$repo/Config/"
cp LICENSE NOTICE "$repo/"
printf 'TEAM_ID=TEAM123456\nNOTARY_PROFILE=test-profile\n' >"$repo/Config/release.local"

# Writes a stub that logs its command line, then runs the shell code $2.
stub() {
    printf '#!/bin/sh\necho "%s $*" >>"$STUB_DIR/calls"\n%s\n' "${1##*/}" "$2" >"$1"
    chmod +x "$1"
}
stub "$repo/scripts/test.sh" 'exit "${STUB_GATE_RC:-0}"'
stub "$T/bin/xcodebuild" '
val() { f=$1; shift; while [ $# -gt 0 ]; do [ "$1" = "$f" ] && { echo "$2"; return; }; shift; done; }
case " $* " in
*" archive "*)
    app=$(val -archivePath "$@")/Products/Applications/Glifftop.app
    mkdir -p "$app/Contents/Helpers"
    /usr/libexec/PlistBuddy -c "Add :CFBundleShortVersionString string ${STUB_VERSION:-'"$version"'}" \
        "$app/Contents/Info.plist" >/dev/null
    echo helper >"$app/Contents/Helpers/glifftop-askpass" ;;
*" -exportArchive "*)
    cat "$(val -exportOptionsPlist "$@")" >>"$STUB_DIR/calls"
    mkdir -p "$(val -exportPath "$@")"
    cp -R "$(val -archivePath "$@")/Products/Applications/Glifftop.app" "$(val -exportPath "$@")/" ;;
esac'
stub "$T/bin/codesign" '
case " $* " in
*" --verify "*) exit "${STUB_VERIFY_RC:-0}" ;;
*" --entitlements "*)
    printf "<plist><dict>%s</dict></plist>\n" \
        "$([ -n "${STUB_GET_TASK_ALLOW:-}" ] && echo "<key>com.apple.security.get-task-allow</key><true/>")" ;;
*" -dvv "*)
    echo "CodeDirectory v=20500 size=1 flags=${STUB_FLAGS:-0x10000(runtime)} hashes=1+1" >&2
    echo "Authority=Developer ID Application: TEST NAME (TEAM123456)" >&2
    echo "Timestamp=Dec 5, 2026 at 8:20:13 PM" >&2 ;;
esac'
stub "$T/bin/security" 'echo "  1) ABCDEF \"Developer ID Application: TEST NAME (${STUB_IDENTITY_TEAM:-TEAM123456})\""'
stub "$T/bin/xcrun" '
case "$1 $2" in
"notarytool submit")
    case "$3" in *.dmg) status=${STUB_DMG_STATUS:-Accepted} ;; *) status=${STUB_APP_STATUS:-Accepted} ;; esac
    printf "{\"id\":\"sub-1\",\"status\":\"%s\"}\n" "$status"
    [ "$status" = Accepted ] || exit "${STUB_REJECT_RC:-0}" ;;
"notarytool log") echo "notary log: the binary is not signed" ;;
esac'
stub "$T/bin/ditto" 'for last; do :; done; echo zip >"$last"'
stub "$T/bin/hdiutil" 'for last; do :; done; echo dmg >"$last"'
stub "$T/bin/spctl" 'echo "source=${STUB_SPCTL_SOURCE:-Notarized Developer ID}" >&2'
stub "$T/bin/git" '
case "$1" in
status) printf "%s" "${STUB_DIRTY:-}" ;;
rev-parse) [ "$2" = HEAD ] && echo 1111111 || echo "${STUB_ORIGIN:-1111111}" ;;
ls-remote) printf "%s" "${STUB_REMOTE_TAG:-}"; exit "${STUB_LS_REMOTE_RC:-0}" ;;
esac'
stub "$T/bin/gh" '
case "$1 $2" in
"release view") exit "${STUB_RELEASE_VIEW_RC:-1}" ;;
"auth status") exit "${STUB_AUTH_RC:-0}" ;;
esac'

# Runs the copy with extra environment ("VAR=value" words) and arguments; sets $d to the case's
# directory, holding calls, output and rc.
run() {
    d=$(mktemp -d "$T/case.XXXXXX")
    : >"$d/calls"
    rm -rf "$repo/.build"
    env STUB_DIR="$d" PATH="$T/bin:/usr/bin:/bin" "$@" >"$d/output" 2>&1
    echo $? >"$d/rc"
}
script=$repo/scripts/release.sh
expect() { case "$2" in *"$3"*) ;; *) echo "FAIL: $1: expected [$3] in: $2"; fail=1 ;; esac; }
refute() { case "$2" in *"$3"*) echo "FAIL: $1: unexpected [$3] in: $2"; fail=1 ;; esac; }
says() { expect "$1" "$(cat "$d/output")" "$2"; }
called() { expect "$1" "$(cat "$d/calls")" "$2"; }
not_called() { refute "$1" "$(cat "$d/calls")" "$2"; }
failed() { [ "$(cat "$d/rc")" != 0 ] || { echo "FAIL: $1: exited 0"; fail=1; }; }
passed() { [ "$(cat "$d/rc")" = 0 ] || { echo "FAIL: $1: exited $(cat "$d/rc"): $(cat "$d/output")"; fail=1; }; }
# The line number of the first call matching the pattern $1, or 0.
at() { awk -v p="$1" '$0 ~ p { print NR; found = 1; exit } END { if (!found) print 0 }' "$d/calls"; }
before() {
    a=$(at "$2") b=$(at "$3")
    [ "$a" -gt 0 ] && [ "$b" -gt "$a" ] || { echo "FAIL: $1: [$2] (line $a) not before [$3] (line $b)"; fail=1; }
}

# Usage and configuration.
run "$script"; failed "no argument"; says "no argument" "usage:"
run "$script" v0.1; failed "bad tag"; says "bad tag" "usage:"
mv "$repo/Config/release.local" "$T/release.local"
run "$script" --local; failed "no config"; says "no config names the file" "Config/release.local"
mv "$T/release.local" "$repo/Config/release.local"
run STUB_IDENTITY_TEAM=OTHER99999 "$script" --local; failed "no identity"
says "no identity named" "Developer ID Application"

# A local build, all the way.
run "$script" --local; passed "local"
called "export method" "<string>developer-id</string>"
called "export team" "<string>TEAM123456</string>"
called "notary profile" "--keychain-profile test-profile"
before "archive before export" "xcodebuild.* archive" "xcodebuild -exportArchive"
before "verify before notarizing" "codesign --verify" "notarytool submit"
before "app notarized before stapled" "notarytool submit .*\.zip" "stapler staple .*Glifftop.app"
before "app stapled before the DMG" "stapler staple .*Glifftop.app" "hdiutil create"
before "DMG signed before notarized" "codesign .*--timestamp.*\.dmg" "notarytool submit .*\.dmg"
before "DMG notarized before stapled" "notarytool submit .*\.dmg" "stapler staple .*\.dmg"
called "DMG signed by the identity" "Developer ID Application: TEST NAME (TEAM123456)"
not_called "no gate for local" "test.sh"
not_called "no release for local" "gh release create"
dir=$repo/.build/release/$version
[ -f "$dir/Glifftop-$version.dmg" ] || { echo "FAIL: local: no DMG"; fail=1; }
expect "sums name the DMG" "$(cat "$dir/SHA256SUMS" 2>/dev/null)" "Glifftop-$version.dmg"

# What stops a build.
run STUB_GET_TASK_ALLOW=1 "$script" --local; failed "get-task-allow"
says "get-task-allow named" "get-task-allow"
not_called "nothing notarized with get-task-allow" "notarytool submit"
run STUB_FLAGS=0x0 "$script" --local; failed "no hardened runtime"; says "runtime named" "runtime"
run STUB_VERIFY_RC=1 "$script" --local; failed "codesign verify fails"
run STUB_VERSION=9.9.9 "$script" --local; failed "version mismatch"; says "version named" "9.9.9"
run STUB_APP_STATUS=Invalid "$script" --local; failed "app notarization rejected"
says "notary log shown" "the binary is not signed"
run STUB_APP_STATUS=Invalid STUB_REJECT_RC=1 "$script" --local; failed "rejected, notarytool exits 1"
says "notary log shown when notarytool fails" "the binary is not signed"
says "verdict named" "Invalid"
not_called "no DMG after rejection" "hdiutil"
run STUB_DMG_STATUS=Invalid "$script" --local; failed "DMG notarization rejected"
run STUB_SPCTL_SOURCE="Unnotarized Developer ID" "$script" --local; failed "Gatekeeper rejects"

# A tag: checks, the gate, then a draft release.
tag=v$version-alpha.1
run "$script" "$tag"; passed "tag"
before "gate before archive" "test.sh" "xcodebuild.* archive"
called "draft pre-release" "gh release create $tag"
called "draft" "--draft"
called "pre-release for a suffix" "--prerelease"
called "target is HEAD" "--target 1111111"
called "assets named after the tag" "Glifftop-${tag#v}.dmg"
called "notes name the macOS" "for macOS $(sed -n 's/^MACOSX_DEPLOYMENT_TARGET = \([0-9]*\).*/\1/p' Config/Shared.xcconfig)."
run "$script" "v$version"; passed "plain tag"
not_called "no pre-release without a suffix" "--prerelease"
run "$script" "v$version-"; failed "empty suffix"; says "empty suffix" "usage:"
run "$script" "v$version-a..b"; failed "bad suffix"; says "bad suffix" "usage:"
run STUB_AUTH_RC=1 "$script" "$tag"; failed "gh signed out"; says "gh named" "gh"
not_called "no build when gh is signed out" "xcodebuild"
run STUB_LS_REMOTE_RC=1 "$script" "$tag"; failed "ls-remote fails"
not_called "no build when origin can't be read" "xcodebuild"
run "$script" v9.9.9-alpha.1; failed "tag for another version"; says "tag mismatch named" "$version"
run STUB_DIRTY=" M README.md" "$script" "$tag"; failed "dirty tree"
not_called "no build when dirty" "xcodebuild"
run STUB_ORIGIN=2222222 "$script" "$tag"; failed "not origin/main"; says "origin named" "origin/main"
run STUB_REMOTE_TAG="1111111	refs/tags/$tag" "$script" "$tag"; failed "tag exists"
run STUB_RELEASE_VIEW_RC=0 "$script" "$tag"; failed "release exists"
run STUB_GATE_RC=1 "$script" "$tag"; failed "gate fails"
not_called "no build after the gate fails" "xcodebuild"

# A malformed or doubled version stops it before anything runs.
cp Config/Shared.xcconfig "$repo/Config/"
echo "MARKETING_VERSION = 0.2.0" >>"$repo/Config/Shared.xcconfig"
run "$script" --local; failed "two versions"; says "two versions named" "MARKETING_VERSION"
cp Config/Shared.xcconfig "$repo/Config/"
sed -i '' 's/^MARKETING_VERSION = .*/MARKETING_VERSION = 1.0/' "$repo/Config/Shared.xcconfig"
run "$script" --local; failed "malformed version"; says "malformed version named" "MARKETING_VERSION"

[ "$fail" -eq 0 ] && echo "release: all cases passed"
exit "$fail"
