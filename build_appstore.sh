#!/bin/zsh
# Builds the Mac App Store copy of InnerVoice: sandboxed, compiled with -D MAC_APP_STORE
# (no updater, no innervoice command or links, no ToolHUD or ShortcutsLens; see
# `Distribution` in System/AppInfo.swift), with a privacy manifest and the Info.plist keys
# App Store Connect checks. The DMG build (build.sh, release.sh) is unchanged.
#
# Usage: ./build_appstore.sh          .build/appstore/InnerVoice.pkg, ready for Transporter
#        ./build_appstore.sh --local  .build/appstore/InnerVoice.app only, signed for this Mac
#                                     (Apple Development or ad hoc) to try the sandbox; no
#                                     iCloud entitlements, so settings sync is off in it
#
# A store build needs, once (developer.apple.com › Certificates, Identifiers & Profiles):
#   - certificates "Apple Distribution" and "Mac Installer Distribution" in the keychain
#     (or set APP_SIGN_IDENTITY / PKG_SIGN_IDENTITY);
#   - the App ID com.smanke.InnerVoice with iCloud on and the container
#     iCloud.com.smanke.InnerVoice;
#   - a Mac App Store provisioning profile for it, saved as
#     Resources/AppStore/embedded.provisionprofile (not committed).
# BUILD_NUMBER sets CFBundleVersion (default: the date); each upload needs a higher one.
set -euo pipefail
here=${0:A:h}
local_build=false
[[ " $* " == *" --local "* ]] && local_build=true
store="$here/Resources/AppStore"
app="$here/.build/appstore/InnerVoice.app"
pkg="$here/.build/appstore/InnerVoice.pkg"

find_identity() {
  security find-identity -v ${=2:-} 2>/dev/null | grep -m1 -o "\"$1: [^\"]*\"" | tr -d '"' || true
}

# Check what signing needs before the long build.
if $local_build; then
  app_identity="${APP_SIGN_IDENTITY:-$(find_identity "Apple Development" "-p codesigning")}"
  [[ -n "$app_identity" ]] || app_identity=-
else
  app_identity="${APP_SIGN_IDENTITY:-$(find_identity "Apple Distribution" "-p codesigning")}"
  [[ -n "$app_identity" ]] || app_identity="$(find_identity "3rd Party Mac Developer Application" "-p codesigning")"
  pkg_identity="${PKG_SIGN_IDENTITY:-$(find_identity "Mac Installer Distribution")}"
  [[ -n "$pkg_identity" ]] || pkg_identity="$(find_identity "3rd Party Mac Developer Installer")"
  missing=()
  [[ -n "$app_identity" ]] || missing+=("an Apple Distribution certificate")
  [[ -n "$pkg_identity" ]] || missing+=("a Mac Installer Distribution certificate")
  [[ -f "$store/embedded.provisionprofile" ]] || missing+=("Resources/AppStore/embedded.provisionprofile (a Mac App Store profile for com.smanke.InnerVoice)")
  if (( ${#missing} )); then
    echo "Can't make a store build yet. Missing:"; printf '  - %s\n' "${missing[@]}"
    echo "See the top of build_appstore.sh. ./build_appstore.sh --local builds a copy to try on this Mac."
    exit 1
  fi
fi

INNERVOICE_APPSTORE=1 "$here/build.sh"

# Info.plist: the keys Xcode adds and App Store Connect checks, export compliance (HTTPS
# only, which is exempt), and no innervoice:// links (the store copy has no agent CLI).
plist="$app/Contents/Info.plist"
pb() { /usr/libexec/PlistBuddy -c "$1" "$plist"; }
pb "Delete :CFBundleURLTypes"
pb "Add :ITSAppUsesNonExemptEncryption bool false"
pb "Add :CFBundleSupportedPlatforms array"
pb "Add :CFBundleSupportedPlatforms:0 string MacOSX"
sdk_version=$(xcrun --sdk macosx --show-sdk-version)
sdk_build=$(xcrun --sdk macosx --show-sdk-build-version)
xcode_version=$(xcodebuild -version | awk 'NR==1 {print $2}')
xcode_build=$(xcodebuild -version | awk 'NR==2 {print $3}')
# "27.2" → "2720", "27.2.1" → "2721", as Xcode writes DTXcode.
xcode_number=$(echo "$xcode_version" | awk -F. '{printf "%d%d%d", $1, $2, ($3 == "" ? 0 : $3)}')
pb "Add :DTPlatformName string macosx"
pb "Add :DTPlatformVersion string $sdk_version"
pb "Add :DTPlatformBuild string $sdk_build"
pb "Add :DTSDKName string macosx$sdk_version"
pb "Add :DTSDKBuild string $sdk_build"
pb "Add :DTXcode string $xcode_number"
pb "Add :DTXcodeBuild string $xcode_build"
pb "Add :DTCompiler string com.apple.compilers.llvm.clang.1_0"
pb "Add :BuildMachineOSBuild string $(sw_vers -buildVersion)"
plutil -lint "$plist" >/dev/null

cp "$store/PrivacyInfo.xcprivacy" "$app/Contents/Resources/PrivacyInfo.xcprivacy"

entitlements="$store/InnerVoice.entitlements"
if $local_build; then
  # Without a profile, only unrestricted entitlements: the sandbox and its permissions.
  entitlements=$(mktemp -t InnerVoice-local)
  trap 'rm -f "$entitlements"' EXIT
  cp "$store/InnerVoice.entitlements" "$entitlements"
  for key in com.apple.application-identifier com.apple.developer.team-identifier \
      com.apple.developer.icloud-container-identifiers com.apple.developer.ubiquity-container-identifiers \
      com.apple.developer.icloud-services com.apple.developer.icloud-container-environment; do
    /usr/libexec/PlistBuddy -c "Delete :$key" "$entitlements"
  done
else
  cp "$store/embedded.provisionprofile" "$app/Contents/embedded.provisionprofile"
fi

ts=(--timestamp); [[ "$app_identity" == "-" ]] && ts=()
codesign --force --options runtime $ts --sign "$app_identity" "$app/Contents/Frameworks/llama.framework"
codesign --force --options runtime $ts --identifier com.smanke.InnerVoice \
  --entitlements "$entitlements" --sign "$app_identity" "$app"
codesign --verify --deep --strict "$app"
codesign -d --entitlements - --xml "$app" 2>/dev/null | plutil -extract 'com\.apple\.security\.app-sandbox' raw - | grep -qx true \
  || { echo "build failed: the app isn't sandboxed"; exit 1; }
echo "signed $app ($app_identity, sandboxed)"

if $local_build; then
  echo "Try it: open \"$app\" (its data lives in ~/Library/Containers/com.smanke.InnerVoice)"
  exit 0
fi

rm -f "$pkg"
productbuild --component "$app" /Applications --sign "$pkg_identity" "$pkg"
echo "built $pkg ($pkg_identity)"
echo "Upload it to App Store Connect with Apple's Transporter app."
