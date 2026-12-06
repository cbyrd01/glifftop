#!/bin/sh
# Tests scripts/update-cask.sh with a stub gh on PATH and a local bare repository standing in
# for the tap: no network. The stub's `repo clone` clones that repository, so the script's own
# git commit and push run for real, locally.
set -u
cd "$(dirname "$0")/../.."
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
fail=0
old=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
new=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb

# Git here, the script's included, ignores the maintainer's own config (signing, hooks).
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

# The tap: one commit, the cask at version 0.1.0-alpha.1. Only the update case pushes, to a
# branch, so main stays as seeded for every case.
git init -q --bare -b main "$T/tap.git"
git init -q -b main "$T/seed"
mkdir "$T/seed/Casks"
cat >"$T/seed/Casks/glifftop.rb" <<EOF
cask "glifftop" do
  version "0.1.0-alpha.1"
  sha256 "$old"

  url "https://github.com/cbyrd01/glifftop/releases/download/v#{version}/Glifftop-#{version}.dmg"
  name "Glifftop"
end
EOF
git -C "$T/seed" add -A
git -C "$T/seed" commit -q -m seed
git -C "$T/seed" push -q "$T/tap.git" main

mkdir "$T/bin"
cat >"$T/bin/gh" <<'EOF'
#!/bin/sh
echo "gh $*" >>"$STUB_DIR/calls"
case "$1 $2" in
"auth status") exit "${STUB_AUTH_RC:-0}" ;;
"release view") echo "${STUB_DRAFT:-false}" ;;
"release download") printf '%s  %s\n' "$STUB_HASH" "${STUB_ASSET:-Glifftop-${3#v}.dmg}" ;;
"repo clone") git clone -q "$STUB_TAP" "$4" ;;
"pr list") printf '%s' "${STUB_OPEN_PR:-}" ;;
"pr create") echo "https://github.com/cbyrd01/homebrew-tap/pull/1" ;;
esac
EOF
chmod +x "$T/bin/gh"

run() {
    d=$(mktemp -d "$T/case.XXXXXX")
    : >"$d/calls"
    env STUB_DIR="$d" STUB_TAP="$T/tap.git" STUB_HASH="$new" PATH="$T/bin:/usr/bin:/bin" "$@" >"$d/output" 2>&1
    echo $? >"$d/rc"
}
script=scripts/update-cask.sh
expect() { case "$2" in *"$3"*) ;; *) echo "FAIL: $1: expected [$3] in: $2"; fail=1 ;; esac; }
refute() { case "$2" in *"$3"*) echo "FAIL: $1: unexpected [$3] in: $2"; fail=1 ;; esac; }
says() { expect "$1" "$(cat "$d/output")" "$2"; }
failed() { [ "$(cat "$d/rc")" != 0 ] || { echo "FAIL: $1: exited 0"; fail=1; }; }
passed() { [ "$(cat "$d/rc")" = 0 ] || { echo "FAIL: $1: exited $(cat "$d/rc"): $(cat "$d/output")"; fail=1; }; }
# The cask on the tap's branch $1, as pushed.
pushed() { git -C "$T/tap.git" show "$1:Casks/glifftop.rb" 2>/dev/null; }

run $script; failed "no argument"; says "no argument" "usage:"
run $script 0.1.0; failed "tag without v"; says "tag without v" "usage:"

run $script v0.1.0-alpha.2; passed "update"
cask=$(pushed glifftop-0.1.0-alpha.2)
expect "version updated" "$cask" 'version "0.1.0-alpha.2"'
expect "hash updated" "$cask" "sha256 \"$new\""
refute "old hash gone" "$cask" "$old"
expect "rest kept" "$cask" 'url "https://github.com/cbyrd01/glifftop/releases/download/v#{version}/Glifftop-#{version}.dmg"'
[ "$(git -C "$T/tap.git" rev-parse main)" = "$(git -C "$T/tap.git" rev-parse glifftop-0.1.0-alpha.2~1)" ] ||
    { echo "FAIL: update: the branch isn't one commit on main"; fail=1; }
expect "pull request on the tap" "$(cat "$d/calls")" "gh pr create --repo cbyrd01/homebrew-tap"
expect "release read from Glifftop's repo" "$(cat "$d/calls")" "--repo cbyrd01/glifftop"
says "pull request named" "https://github.com/cbyrd01/homebrew-tap/pull/1"

run STUB_AUTH_RC=1 $script v0.1.0-alpha.2; failed "gh signed out"; says "gh named" "gh auth login"
run STUB_DRAFT=true $script v0.1.0-alpha.2; failed "draft release"; says "draft named" "publish"
refute "no clone for a draft" "$(cat "$d/calls")" "repo clone"
run STUB_ASSET=Other.dmg $script v0.1.0-alpha.2; failed "no hash for the DMG"
says "DMG named" "Glifftop-0.1.0-alpha.2.dmg"
run STUB_HASH=xyz $script v0.1.0-alpha.2; failed "malformed hash"
run STUB_HASH=$old $script v0.1.0-alpha.1; passed "already current"; says "already current" "already"
refute "no pull request when current" "$(cat "$d/calls")" "pr create"
run $script v0.1.0-alpha.1; passed "same version, another hash"
expect "hash fixed" "$(pushed glifftop-0.1.0-alpha.1)" "sha256 \"$new\""

# A second run: an open pull request is named, and a branch pushed before is reused.
run STUB_OPEN_PR=https://github.com/cbyrd01/homebrew-tap/pull/7 $script v0.1.0-alpha.2
passed "pull request open"; says "open pull request named" "pull/7"
refute "no clone when a pull request is open" "$(cat "$d/calls")" "repo clone"
before=$(git -C "$T/tap.git" rev-parse glifftop-0.1.0-alpha.2)
run $script v0.1.0-alpha.2; passed "branch pushed before"
expect "pull request opened for it" "$(cat "$d/calls")" "gh pr create"
[ "$(git -C "$T/tap.git" rev-parse glifftop-0.1.0-alpha.2)" = "$before" ] ||
    { echo "FAIL: branch pushed before: the branch moved"; fail=1; }

[ "$fail" -eq 0 ] && echo "update-cask: all cases passed"
exit "$fail"
