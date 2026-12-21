#!/usr/bin/env bash
# Build a Super Tab release and, with --publish, put it on the internal release server (qmini0).
#
#   tools/release-macos.sh [--sign auto|developer-id|adhoc] [--version V] [--notes FILE] [--publish] [--skip-tests]
#                          [--allow-dirty] [--force]
#
# Steps:
#   1. Gate: committed tree (unless --allow-dirty) and the unit tests pass (unless --skip-tests).
#   2. Release build of "Super Tab.app" with a timestamp build number.
#   3. Signing:
#        developer-id  Developer ID + hardened runtime, notarised and stapled. Secrets come from the 1Password vault
#                      SuperTabRelease through a read-only service account (tools/op-secret.sh); nothing is stored here.
#        adhoc         ad hoc signature, like the Git Desk test builds. macOS asks the user to allow it once.
#        auto          developer-id when the service account can read the vault, else adhoc (default).
#   4. dist/<version>/: Super-Tab-<version>.zip, Super-Tab-<version>-arm64.dmg (universal binary), RELEASE.md.
#   5. --publish: release.sh on q-mini-0 (product super-tab, version = MARKETING_VERSION-build unless --version). See
#      https://q-mini-0.tail2f65ae.ts.net/RELEASING.md
#
# Items expected in the vault (created by tools/setup-release-secrets.sh, run by the owner on q14m):
#   "Developer ID Certificate"         document: the .p12 export of the Developer ID Application identity
#   "Developer ID Certificate Password" password item, field "password"
#   "App Store Connect API Key"        document: AuthKey_<id>.p8; fields "key_id", "issuer_id"
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tools/op-secret.sh
source "$root/tools/op-secret.sh"

sign_mode=auto notes="" publish=0 skip_tests=0 allow_dirty=0 force=0 version_override=""
while [ $# -gt 0 ]; do
  case "$1" in
    --sign) sign_mode="$2"; shift 2 ;;
    --notes) notes="$2"; shift 2 ;;
    --publish) publish=1; shift ;;
    --skip-tests) skip_tests=1; shift ;;
    --allow-dirty) allow_dirty=1; shift ;;
    --force) force=1; shift ;;
    --version) version_override="$2"; shift 2 ;;
    -h|--help) sed -n '2,24p' "$0"; exit 0 ;;
    *) echo "release-macos: unknown argument $1" >&2; exit 64 ;;
  esac
done
case "$sign_mode" in auto|developer-id|adhoc) ;; *) echo "release-macos: --sign auto|developer-id|adhoc" >&2; exit 64 ;; esac

project="$root/BetterCmdTab.xcodeproj"
marketing="$(sed -n 's/.*MARKETING_VERSION = \([0-9][0-9.]*\);/\1/p' "$project/project.pbxproj" | sort -u | grep -v '^1\.0$' | head -1)"
build_number="$(date -u +%Y%m%d%H%M)"
version="${version_override:-${marketing}-${build_number}}"
work="$root/build/release"
dist="$root/dist/$version"
log="$work/build.log"
mkdir -p "$work" "$dist"

step() { printf '\n== %s\n' "$*"; }

step "Gate"
if [ "$allow_dirty" = 0 ] && [ -n "$(git -C "$root" status --porcelain --untracked-files=normal)" ]; then
  echo "release-macos: the working tree has uncommitted changes (commit them, or pass --allow-dirty for a test build)" >&2
  exit 1
fi
commit="$(git -C "$root" rev-parse --short HEAD)"
if [ "$skip_tests" = 0 ]; then
  xcodebuild -project "$project" -scheme "BetterCmdTab Debug" -derivedDataPath "$work/dd-test" \
    CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= test >"$work/test.log" 2>&1 \
    || { grep -E "✘|error:" "$work/test.log" | grep -v linkd | head -20 >&2; echo "release-macos: tests failed ($work/test.log)" >&2; exit 1; }
  grep -E "Test run with" "$work/test.log" | tail -1
fi

if [ "$sign_mode" = auto ]; then
  if have_op_token && op_sa vault get "$SUPERTAB_OP_VAULT" >/dev/null 2>&1; then sign_mode=developer-id; else sign_mode=adhoc; fi
fi
echo "version $version, commit $commit, signing $sign_mode"

step "Build"
xcodebuild -project "$project" -scheme BetterCmdTab -configuration Release -derivedDataPath "$work/dd" \
  ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO \
  CURRENT_PROJECT_VERSION="$build_number" CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= \
  build >"$log" 2>&1 || { grep -E "error:" "$log" | head -20 >&2; echo "release-macos: build failed ($log)" >&2; exit 1; }
app="$dist/Super Tab.app"
rm -rf "$app"
ditto "$work/dd/Build/Products/Release/Super Tab.app" "$app"
lipo -archs "$app/Contents/MacOS/Super Tab"

entitlements="$root/BetterCmdTab/BetterCmdTab.entitlements"
if [ "$sign_mode" = developer-id ]; then
  step "Developer ID signing (1Password vault $SUPERTAB_OP_VAULT)"
  secrets="$(mktemp -d)"; chmod 700 "$secrets"
  keychain="$secrets/signing.keychain-db"
  kc_pass="$(uuidgen)"
  cleanup() {
    security delete-keychain "$keychain" >/dev/null 2>&1 || true
    rm -rf "$secrets"
  }
  trap cleanup EXIT
  op_secret_doc() { main document "$1" "$2"; }
  op_secret_doc "Developer ID Certificate" "$secrets/cert.p12"
  p12_pass="$(main read "op://$SUPERTAB_OP_VAULT/Developer ID Certificate Password/password")"
  security create-keychain -p "$kc_pass" "$keychain"
  security set-keychain-settings -lut 3600 "$keychain"
  security unlock-keychain -p "$kc_pass" "$keychain"
  security import "$secrets/cert.p12" -k "$keychain" -P "$p12_pass" -T /usr/bin/codesign >/dev/null
  security set-key-partition-list -S apple-tool:,apple: -s -k "$kc_pass" "$keychain" >/dev/null
  unset p12_pass
  identity="$(security find-identity -v -p codesigning "$keychain" | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)"
  [ -n "$identity" ] || { echo "release-macos: no Developer ID Application identity in the certificate" >&2; exit 1; }
  echo "identity: $identity"
  codesign --force --timestamp --options runtime --entitlements "$entitlements" \
    --keychain "$keychain" --sign "$identity" "$app"
  codesign --verify --strict --deep --verbose=2 "$app"

  step "Notarise"
  op_secret_doc "App Store Connect API Key" "$secrets/AuthKey.p8"
  key_id="$(main read "op://$SUPERTAB_OP_VAULT/App Store Connect API Key/key_id")"
  issuer="$(main read "op://$SUPERTAB_OP_VAULT/App Store Connect API Key/issuer_id")"
  ditto -c -k --keepParent "$app" "$secrets/notarize.zip"
  xcrun notarytool submit "$secrets/notarize.zip" --key "$secrets/AuthKey.p8" --key-id "$key_id" --issuer "$issuer" --wait
  xcrun stapler staple "$app"
  spctl --assess --type execute -vv "$app"
else
  step "Ad hoc signing"
  codesign --force --sign - --entitlements "$entitlements" "$app"
  codesign --verify --strict --verbose=2 "$app"
fi

step "Package"
name="Super-Tab-$version"
rm -f "$dist/$name.zip" "$dist/$name.dmg"
ditto -c -k --keepParent "$app" "$dist/$name.zip"
stage="$(mktemp -d)"
ditto "$app" "$stage/Super Tab.app"
ln -s /Applications "$stage/Applications"
if [ "$sign_mode" = adhoc ]; then cp "$root/tools/READ-ME-FIRST.txt" "$stage/READ ME FIRST.txt"; fi
hdiutil create -volname "Super Tab $marketing" -srcfolder "$stage" -ov -format UDZO "$dist/$name.dmg" >/dev/null
rm -rf "$stage"
if [ "$sign_mode" = developer-id ]; then
  codesign --force --timestamp --keychain "$keychain" --sign "$identity" "$dist/$name.dmg"
  xcrun notarytool submit "$dist/$name.dmg" --key "$secrets/AuthKey.p8" --key-id "$key_id" --issuer "$issuer" --wait
  xcrun stapler staple "$dist/$name.dmg"
fi

if [ -n "$notes" ]; then cp "$notes" "$dist/RELEASE.md"; else
  {
    echo "# Super Tab $version"
    echo
    echo "Commit \`$commit\`, signing: $sign_mode."
    echo
    echo "## Changes since the previous tag"
    git -C "$root" log --no-merges --format='- %s' "$(git -C "$root" describe --tags --abbrev=0 2>/dev/null || git -C "$root" rev-list --max-parents=0 HEAD | tail -1)..HEAD" | head -40
  } >"$dist/RELEASE.md"
fi
(cd "$dist" && shasum -a 256 "$name.zip" "$name.dmg")
echo "dist: $dist"

if [ "$publish" = 1 ]; then
  step "Publish to the release server"
  extra=(); [ "$force" = 1 ] && extra+=(--force)
  # The server names the zip and install script after the .app and its SHA256SUMS line does not take
  # spaces, so it gets a copy named SuperTab.app (the bundle, signature and display name are unchanged).
  pub="$(mktemp -d)"; ditto "$app" "$pub/SuperTab.app"
  curl -fsSL https://q-mini-0.tail2f65ae.ts.net/release.sh \
    | bash -s -- super-tab "$version" --notes "$dist/RELEASE.md" ${extra[@]+"${extra[@]}"} "$pub/SuperTab.app" "$dist/$name.dmg"
  rm -rf "$pub"
fi
