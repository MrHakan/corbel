# Sourced by the other scripts and handy for plain `swift build`:  source scripts/env.sh
# The macOS 27 SDK in the Command Line Tools ships SwiftUI without its macro plugin. Without Xcode, use the newest 26 SDK.
if [ -z "${SDKROOT:-}" ] && [[ "$(xcode-select -p)" == */CommandLineTools ]]; then
  sdk="$(ls -d /Library/Developer/CommandLineTools/SDKs/MacOSX26.*.sdk 2>/dev/null | sort -V | tail -1)"
  [ -n "$sdk" ] && export SDKROOT="$sdk"
fi
