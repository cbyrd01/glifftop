#!/bin/sh
# Opens a pull request on the Homebrew tap (cbyrd01/homebrew-tap) that moves its glifftop cask to
# a published release: the version, and the disk image's SHA-256 from the release's own
# SHA256SUMS. Run it after publishing the release (CONTRIBUTING.md, "Releasing").
#
#   scripts/update-cask.sh v0.1.0-alpha.2
#
# It clones the tap into a temporary directory, pushes a branch glifftop-<version> there and
# opens the pull request; the tap's main changes only when the maintainer merges it. Needs gh,
# signed in.
set -eu
app=cbyrd01/glifftop
tap=cbyrd01/homebrew-tap

die() { echo "update-cask: $*" >&2 && exit 1; }
usage() { echo "usage: scripts/update-cask.sh v<version>[-suffix]" >&2 && exit 2; }

[ $# -eq 1 ] || usage
# A tag's suffix is dot-separated letters and digits, as semantic versioning's pre-release.
printf '%s\n' "$1" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z]+(\.[0-9A-Za-z]+)*)?$' || usage
tag=$1
version=${tag#v}
dmg=Glifftop-$version.dmg
branch=glifftop-$version

gh auth status >/dev/null 2>&1 || die "gh isn't signed in to GitHub (gh auth login)"
[ "$(gh release view "$tag" --repo "$app" --json isDraft --jq .isDraft)" = false ] ||
    die "$tag is a draft or doesn't exist; publish it first"
sums=$(gh release download "$tag" --repo "$app" --pattern SHA256SUMS --output -)
hash=$(printf '%s\n' "$sums" | awk -v f="$dmg" '$2 == f { print $1 }')
printf '%s\n' "$hash" | grep -Eq '^[0-9a-f]{64}$' || die "no SHA-256 for $dmg in $tag's SHA256SUMS"

open=$(gh pr list --repo "$tap" --head "$branch" --state open --json url --jq '.[0].url // empty')
if [ -n "$open" ]; then
    echo "update-cask: a pull request for $version is already open: $open"
    exit 0
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
gh repo clone "$tap" "$work/tap" -- --quiet
cask=$work/tap/Casks/glifftop.rb
version_line="  version \"$version\""
hash_line="  sha256 \"$hash\""
if grep -qxF "$version_line" "$cask" && grep -qxF "$hash_line" "$cask"; then
    echo "update-cask: the cask is already at $version"
    exit 0
fi
# A branch left by an earlier run whose pull request never opened is used as it is.
if git -C "$work/tap" ls-remote --exit-code --heads origin "$branch" >/dev/null; then
    echo "update-cask: using the branch $branch pushed before"
else
    sed -i '' -e "s/^  version \".*\"$/$version_line/" -e "s/^  sha256 \".*\"$/$hash_line/" "$cask"
    grep -qxF "$hash_line" "$cask" && grep -qxF "$version_line" "$cask" ||
        die "the cask's version and sha256 lines aren't where this script expects them"
    git -C "$work/tap" switch --quiet -c "$branch"
    git -C "$work/tap" commit --quiet -am "glifftop $version"
    git -C "$work/tap" push --quiet origin "$branch"
fi
gh pr create --repo "$tap" --head "$branch" --base main --title "glifftop $version" \
    --body "Glifftop $version: https://github.com/$app/releases/tag/$tag"
