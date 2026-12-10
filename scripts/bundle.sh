#!/usr/bin/env bash
# Builds "Simpler Mac.app" into ./build, with the Apps Menu app nested inside it at
# Contents/Helpers/Apps Menu.app. It installs nothing and launches nothing.
#
# Environment, all optional:
#   SIMPLER_MAC_VERSION           The version to show, such as 1.2.0. Defaults to the latest
#                                 v* tag, or 0.1 without one.
#   SIMPLER_MAC_FEED_URL          The Sparkle feed. Set by scripts/release.sh, together with
#   SIMPLER_MAC_PUBLIC_KEY        the public key that updates are signed with. A build
#                                 without these two never updates itself.
#   SIMPLER_MAC_SIGNING_IDENTITY  The signing identity. See "Sign" below for the default.
set -euo pipefail
cd "$(dirname "$0")/.."

# Use full Xcode for SwiftUI without changing the global xcode-select setting.
if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app ]]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

swift build -c release --arch arm64
BIN="$(swift build -c release --arch arm64 --show-bin-path)/simpler-mac"

# The file is named for the app, as a person sees it in Applications. It must stay
# "<CFBundleName>.app": copies from before the rename have another bundle ID and file name,
# and Sparkle finds the new app in an update by its CFBundleName.
APP="build/Simpler Mac.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Frameworks"
cp "$BIN" "$APP/Contents/MacOS/simpler-mac"

# Sparkle, the updater. SwiftPM builds it next to the binary but does not know about app
# bundles, so copy it in and tell the binary where to find it.
ditto "$(dirname "$BIN")/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
install_name_tool -add_rpath @executable_path/../Frameworks "$APP/Contents/MacOS/simpler-mac"

# SwiftPM writes the deployment target into the binary's SDK field. macOS reads that field
# to decide whether to run the app in a compatibility mode for older apps, so stamp the
# SDK the app was really built with.
MIN_OS=27.0
SDK_VERSION="$(xcrun --sdk macosx --show-sdk-version)"
xcrun vtool -set-build-version macos "$MIN_OS" "$SDK_VERSION" -replace \
  -output "$APP/Contents/MacOS/simpler-mac" "$APP/Contents/MacOS/simpler-mac"
STAMPED="$(xcrun vtool -show-build "$APP/Contents/MacOS/simpler-mac" | awk '$1 == "sdk" { print $2 }')"
if [[ "$STAMPED" != "$SDK_VERSION" ]]; then
  echo "error: the binary is stamped with SDK '$STAMPED', expected '$SDK_VERSION'" >&2
  exit 1
fi

# The app icon. actool compiles the Icon Composer file into Assets.car, which macOS draws
# with the system's glass, and AppIcon.icns, a flat copy for places that read only that.
# Info.plist names both below. This runs before signing, so the signature covers the icon.
# scripts/render-icon.sh redraws the icon's artwork.
#
# The paths are absolute because actool hands the work to a daemon, ibtoold, that outlives
# the command. The daemon resolves a relative path against the folder it was started in,
# which is another project's when that project's build started it. A relative path then
# fails, or compiles that project's icon into this app. On failure, show what actool said.
compile_icon() { # <name, as Resources/<name>.icon> <bundle>
  local name="$1" bundle="$2"
  mkdir -p "$bundle/Contents/Resources"
  local plist_dir log
  plist_dir="$(mktemp -d)"
  log="$plist_dir/actool.log"
  if ! xcrun actool "$PWD/Resources/$name.icon" --compile "$PWD/$bundle/Contents/Resources" \
    --platform macosx --minimum-deployment-target "$MIN_OS" --app-icon "$name" \
    --output-partial-info-plist "$plist_dir/icon.plist" --errors --warnings \
    --output-format human-readable-text >"$log" 2>&1; then
    cat "$log" >&2
    echo "error: actool failed to compile Resources/$name.icon" >&2
    exit 1
  fi
  rm -rf "$plist_dir"
  for f in Assets.car "$name.icns"; do
    if [[ ! -f "$bundle/Contents/Resources/$f" ]]; then
      echo "error: actool did not produce $f from Resources/$name.icon" >&2
      exit 1
    fi
  done
}
compile_icon AppIcon "$APP"

GIT_COMMIT="$(git rev-parse --short HEAD 2>/dev/null || echo unknown)"
if [[ -n "$(git status --porcelain 2>/dev/null)" ]]; then
  GIT_COMMIT="$GIT_COMMIT-dirty"
fi
# The version comes from the latest release tag. The build number is the number of commits,
# which only grows on main. Sparkle compares build numbers to find a newer build.
LATEST_TAG="$(git describe --tags --abbrev=0 --match 'v*' 2>/dev/null || true)"
VERSION="${SIMPLER_MAC_VERSION:-${LATEST_TAG#v}}"
VERSION="${VERSION:-0.1}"
BUILD_NUMBER="$(git rev-list --count HEAD 2>/dev/null || echo 1)"

UPDATER_KEYS=""
if [[ -n "${SIMPLER_MAC_FEED_URL:-}" && -n "${SIMPLER_MAC_PUBLIC_KEY:-}" ]]; then
  UPDATER_KEYS="<key>SUFeedURL</key><string>$SIMPLER_MAC_FEED_URL</string>
  <key>SUPublicEDKey</key><string>$SIMPLER_MAC_PUBLIC_KEY</string>
  <key>SUEnableAutomaticChecks</key><true/>
  <key>SUAutomaticallyUpdate</key><true/>"
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Simpler Mac</string>
  <key>CFBundleDisplayName</key><string>Simpler Mac</string>
  <key>CFBundleIdentifier</key><string>dev.lubelski.simpler-mac</string>
  <key>CFBundleExecutable</key><string>simpler-mac</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIconName</key><string>AppIcon</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
  <key>SimplerMacGitCommit</key><string>$GIT_COMMIT</string>
  <key>LSMinimumSystemVersion</key><string>$MIN_OS</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  $UPDATER_KEYS
</dict>
</plist>
PLIST

# The Apps Menu: a second, small app kept in the Dock, nested in this bundle so it updates with
# it. It is an LSUIElement app with its own bundle ID, and the same version, build and commit as
# Simpler Mac, which is how Simpler Mac tells a helper left running from an older copy to quit.
# Its icon is drawn by scripts/render-icon.sh into Resources/AppsMenuIcon.icon.
HELPER="$APP/Contents/Helpers/Apps Menu.app"
mkdir -p "$HELPER/Contents/MacOS"
cp "$(dirname "$BIN")/apps-menu" "$HELPER/Contents/MacOS/apps-menu"
xcrun vtool -set-build-version macos "$MIN_OS" "$SDK_VERSION" -replace \
  -output "$HELPER/Contents/MacOS/apps-menu" "$HELPER/Contents/MacOS/apps-menu"
compile_icon AppsMenuIcon "$HELPER"
cat > "$HELPER/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Apps Menu</string>
  <key>CFBundleDisplayName</key><string>Apps Menu</string>
  <key>CFBundleIdentifier</key><string>dev.lubelski.simpler-mac.apps-menu</string>
  <key>CFBundleExecutable</key><string>apps-menu</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleIconFile</key><string>AppsMenuIcon</string>
  <key>CFBundleIconName</key><string>AppsMenuIcon</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
  <key>SimplerMacGitCommit</key><string>$GIT_COMMIT</string>
  <key>LSMinimumSystemVersion</key><string>$MIN_OS</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

# Sign. The identity is the first of these that exists:
#   1. SIMPLER_MAC_SIGNING_IDENTITY, when it is set.
#   2. A Developer ID Application certificate in the keychain, so macOS on another Mac opens
#      the app and notarization accepts it.
#   3. This Mac's self-signed "simpler-mac development" certificate, if one was
#      made, so every build has the same identity and macOS keeps the Accessibility grant it
#      gave an earlier build. AGENTS.md says when to make one.
#   4. Ad hoc.
DEVELOPER_ID="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Developer ID Application/ { print $2; exit }')"
if [[ -n "${SIMPLER_MAC_SIGNING_IDENTITY:-}" ]]; then
  IDENTITY="$SIMPLER_MAC_SIGNING_IDENTITY"
elif [[ -n "$DEVELOPER_ID" ]]; then
  IDENTITY="$DEVELOPER_ID"
elif security find-certificate -c "simpler-mac development" >/dev/null 2>&1; then
  IDENTITY="simpler-mac development"
else
  IDENTITY="-"
fi
SIGN=(codesign --force --sign "$IDENTITY")
if [[ "$IDENTITY" == *"Developer ID Application"* ]]; then
  # Notarization needs the hardened runtime and a secure timestamp.
  SIGN+=(--options runtime --timestamp)
fi

# Sparkle's helpers are signed one at a time, innermost first, as its documentation says.
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
"${SIGN[@]}" "$SPARKLE/Versions/B/XPCServices/Installer.xpc"
"${SIGN[@]}" --preserve-metadata=entitlements "$SPARKLE/Versions/B/XPCServices/Downloader.xpc"
"${SIGN[@]}" "$SPARKLE/Versions/B/Autoupdate"
"${SIGN[@]}" "$SPARKLE/Versions/B/Updater.app"
"${SIGN[@]}" "$SPARKLE"
# The Apps Menu is nested code, so it is signed before the app that holds it, with the same
# identity and options: a release notarizes the whole bundle, the Apps Menu included. No
# entitlements: it reads a file and opens apps and web pages, which need none.
"${SIGN[@]}" "$HELPER"
# No entitlements. Accessibility access and event taps need none under the hardened runtime:
# the person allows them in System Settings, Privacy & Security, Accessibility. The app is
# not sandboxed, since a sandboxed app cannot use the Accessibility API on other apps.
"${SIGN[@]}" "$APP"
codesign --verify --deep --strict "$APP"
codesign --verify --strict "$HELPER"
if [[ "$IDENTITY" == *"Developer ID Application"* ]]; then
  # Notarization refuses nested code without the hardened runtime. Catch that here, not there.
  for code in "$APP" "$HELPER"; do
    details="$(codesign --display --verbose "$code" 2>&1)"
    if [[ "$details" != *"(runtime)"* ]]; then
      echo "error: $code is not signed with the hardened runtime" >&2
      exit 1
    fi
  done
fi
if [[ "$IDENTITY" == "-" ]]; then
  echo "Signed ad hoc. macOS forgets the Accessibility grant after each build."
else
  echo "Signed with \"$IDENTITY\""
fi
echo "Built $APP, version $VERSION ($BUILD_NUMBER), commit $GIT_COMMIT"
