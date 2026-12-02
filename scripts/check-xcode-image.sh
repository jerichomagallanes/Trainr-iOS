#!/usr/bin/env bash
# Fails when GitHub offers a released Xcode newer than the one the macOS jobs
# run on. GitHub gives each Xcode major its own runner image and label
# (xcode-27, then xcode-28), so no runner moves to the next SDK by itself; this
# is what says it is time. A new image first appears as a preview carrying a
# beta, which App Store Connect will not take a build from, so only an image
# whose Xcode table lists a released version counts.
set -euo pipefail

used=$(grep -ho 'runs-on: xcode-[0-9]*' .github/workflows/*.yml | sed 's/.*xcode-//' | sort -u)
if [ "$(printf '%s\n' "$used" | grep -c .)" -ne 1 ]; then
  echo "::error::The macOS jobs should share one xcode-NN runner label; found '${used//$'\n'/, }'."
  exit 1
fi

images=$(gh api repos/actions/runner-images/contents/images/macos --jq '.[].name' |
  sed -n 's/^xcode-\([0-9][0-9]*\)-arm64-Readme\.md$/\1/p' | sort -n)
if [ -z "$images" ]; then
  echo "::error::Found no xcode-NN images in actions/runner-images; the layout may have changed."
  exit 1
fi

for major in $images; do
  [ "$major" -gt "$used" ] || continue
  readme=$(gh api -H 'Accept: application/vnd.github.raw' \
    "repos/actions/runner-images/contents/images/macos/xcode-$major-arm64-Readme.md")
  released=$(printf '%s\n' "$readme" | awk '/^### Xcode/{f=1;next} f&&/^#/{f=0} f' |
    grep -E "^\| *$major\.[0-9.]+" | grep -viE 'beta|\bRC\b|release.candidate' || true)
  if [ -n "$released" ]; then
    echo "::error::GitHub offers a released Xcode $major on the xcode-$major runner; the macOS jobs still run on xcode-$used. Move them to xcode-$major, and raise REQUIRED_IOS_SDK in scripts/select-xcode.sh once Apple requires the iOS $major SDK."
    exit 1
  fi
  echo "xcode-$major exists but carries only a beta or release candidate; nothing to do yet."
done
echo "The macOS jobs run on xcode-$used, the newest released Xcode GitHub offers."
