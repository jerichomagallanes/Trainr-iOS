#!/usr/bin/env bash
# Selects the newest released Xcode on the runner, so every build uses the
# newest iOS SDK it can, and refuses to go on when that SDK is older than the
# one App Store Connect requires.
#
# Apple raises the floor once a year (ITMS-90725). From April 2027 an upload
# must be built with the iOS 27 SDK or later, which only Xcode 27 has, so
# REQUIRED_IOS_SDK below is that major. When Apple announces the next one, raise
# it here and move the macOS jobs to the matching xcode-NN runner label;
# check-xcode-image.sh fails the weekly check once GitHub offers that image.
#
# A runner image carries one Xcode major with several minors and the image
# default is not always the newest, so the newest is picked by its own version
# rather than taken from /Applications/Xcode.app. Betas and release candidates
# are skipped: App Store Connect does not accept what they build.
set -euo pipefail

REQUIRED_IOS_SDK=27

# Each released Xcode as "version path"; the symlinked aliases are skipped so
# every install is listed once.
released_xcodes() {
  local app version
  for app in "${XCODE_SEARCH_ROOT:-/Applications}"/Xcode_*.app; do
    [ -d "$app" ] && [ ! -L "$app" ] || continue
    case "$app" in
      *[Bb]eta* | *_RC* | *Release_Candidate*) continue ;;
    esac
    version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist" 2>/dev/null) || continue
    printf '%s %s\n' "$version" "$app"
  done
}

newest=$(released_xcodes | sort -t. -k1,1n -k2,2n -k3,3n | tail -1 | cut -d' ' -f2-)
if [ -z "$newest" ]; then
  echo "::error::No released Xcode found under /Applications on this runner."
  exit 1
fi

sudo xcode-select --switch "$newest/Contents/Developer"

sdk=$(xcrun --sdk iphoneos --show-sdk-version)
echo "Selected $(xcodebuild -version | head -1) at $newest, iOS SDK $sdk"
if [ "${sdk%%.*}" -lt "$REQUIRED_IOS_SDK" ]; then
  echo "::error::$newest has the iOS $sdk SDK; App Store Connect requires iOS $REQUIRED_IOS_SDK or later. Move the macOS jobs to a runner with a newer Xcode."
  exit 1
fi
echo "### Built with $(xcodebuild -version | head -1), iOS SDK $sdk" >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
