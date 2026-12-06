#!/bin/bash
#
# Build Chetan's Warp: macOS only, AI off, cursor trail, per-pane background images,
# custom icon. One command does everything, from a fresh machine to an installed app:
#
#   ./build.sh            optimised build (slow first time), installs and opens it
#   ./build.sh --debug    faster build for testing changes, runs from target/
#
# What it does, in order:
#   1. Metal toolchain  - installs it if missing (Xcode downloads it separately)
#   2. Shader check     - compiles shaders.metal on its own, so shader errors show up in
#                         seconds instead of after a long Rust build
#   3. Bootstrap        - first run only: Warp's setup script, minus the AI agent skills
#   4. Build            - script/chetan/run (AI features off, see SPEC.md)
#   5. Icon             - swaps in script/chetan/AppIcon.icns and re-signs the app
#   6. Settings         - first run only: copies ~/.warp settings and themes to ~/.warp-oss
#   7. Install          - copies the app to ~/Applications/WarpOss.app and opens it
#
# See SPEC.md for the why behind each step.
set -euo pipefail

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "This fork only builds on macOS." >&2
  exit 1
fi

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$REPO_ROOT"

PROFILE="release"
RUN_ARGS=(--release)
if [[ "${1:-}" == "--debug" ]]; then
  PROFILE="debug"
  RUN_ARGS=()
fi

SHADER_DIR="crates/warpui/src/platform/mac/rendering/metal/shaders"
ICON="script/chetan/AppIcon.icns"
INSTALL_DIR="$HOME/Applications"
FORK_CONFIG="$HOME/.warp-oss"

step() { printf '\n\033[1;35m==> %s\033[0m\n' "$1"; }

step "1/7 Metal toolchain"
if ! xcrun -sdk macosx metal --version >/dev/null 2>&1; then
  echo "Not installed. Downloading it (needed to compile Warp's GPU shaders)..."
  xcodebuild -downloadComponent MetalToolchain
fi
xcrun -sdk macosx metal --version | head -1

step "2/7 Checking the shaders compile"
SHADER_TMP="$(mktemp -d)"
trap 'rm -rf "$SHADER_TMP"' EXIT
xcrun -sdk macosx metal -c -I "$SHADER_DIR" "$SHADER_DIR/shaders.metal" -o "$SHADER_TMP/shaders.air"
echo "shaders.metal OK"

step "3/7 Bootstrap"
if command -v cargo-bundle >/dev/null 2>&1; then
  echo "Already bootstrapped (cargo-bundle found), skipping."
else
  echo "First run: installing build tools. This may ask for your password."
  ./script/bootstrap --skip-common-skills
fi

step "4/7 Building ($PROFILE). The first build takes a long time."
# ${arr[@]+...} because macOS ships bash 3.2, where an empty array trips `set -u`.
script/chetan/run --dont-open ${RUN_ARGS[@]+"${RUN_ARGS[@]}"}

TARGET_DIR="$(cargo metadata --no-deps --format-version 1 | jq -r .target_directory)"
APP="$TARGET_DIR/$PROFILE/bundle/osx/WarpOss.app"
if [[ ! -d "$APP" ]]; then
  echo "Build finished but $APP is missing." >&2
  exit 1
fi

step "5/7 Custom icon"
/bin/cp "$ICON" "$APP/Contents/Resources/AppIcon.icns"
plutil -replace CFBundleIconFile -string "AppIcon" "$APP/Contents/Info.plist"
# An adaptive-icon name (set for some channels) would take priority over the .icns.
plutil -remove CFBundleIconName "$APP/Contents/Info.plist" 2>/dev/null || true
# Changing the bundle breaks its signature, so sign again exactly like script/macos/run does.
SIGNING_CERT="$(security find-identity -p codesigning -v | grep "Apple Development" | awk '{print $2}' | head -1 || true)"
codesign --force --deep --options runtime --sign "${SIGNING_CERT:--}" "$APP" \
  --entitlements script/Debug-Entitlements.plist
echo "Icon set and app re-signed."

step "6/7 Settings and themes"
if [[ -f "$FORK_CONFIG/settings.toml" ]]; then
  echo "$FORK_CONFIG/settings.toml already exists, leaving your fork settings alone."
else
  mkdir -p "$FORK_CONFIG"
  for file in settings.toml keybindings.yaml; do
    if [[ -f "$HOME/.warp/$file" ]]; then
      /bin/cp "$HOME/.warp/$file" "$FORK_CONFIG/"
    fi
  done
  if [[ -d "$HOME/.warp/themes" ]]; then
    /bin/cp -R "$HOME/.warp/themes" "$FORK_CONFIG/"
  fi
  touch "$FORK_CONFIG/settings.toml"
  # "default" shows the icon inside the app bundle (ours). Any other choice (e.g. "comets")
  # replaces the Dock icon at runtime and would hide the custom icon.
  python3 - "$FORK_CONFIG/settings.toml" <<'EOF'
import re, sys
path = sys.argv[1]
text = open(path).read()
if re.search(r'(?m)^app_icon\s*=', text):
    text = re.sub(r'(?m)^app_icon\s*=.*$', 'app_icon = "default"', text)
open(path, "w").write(text)
EOF
  echo "Copied ~/.warp settings, keybindings and themes to $FORK_CONFIG (app icon set to default)."
fi

if [[ "$PROFILE" == "debug" ]]; then
  step "7/7 Opening the debug build (not installed)"
  open "$APP"
  exit 0
fi

step "7/7 Installing to $INSTALL_DIR"
mkdir -p "$INSTALL_DIR"
if pgrep -f "$INSTALL_DIR/WarpOss.app/Contents/MacOS" >/dev/null 2>&1; then
  echo "WarpOss is running. Quit it (Cmd+Q) and run ./build.sh again to replace it." >&2
  exit 1
fi
rm -rf "$INSTALL_DIR/WarpOss.app"
ditto "$APP" "$INSTALL_DIR/WarpOss.app"
# Nudge Finder and the Dock to pick up the new icon.
touch "$INSTALL_DIR/WarpOss.app"
open "$INSTALL_DIR/WarpOss.app"

cat <<EOF

Done: $INSTALL_DIR/WarpOss.app

- Quick terminal: Ctrl+\` (both apps register it if both have the hotkey window on; turn it
  off in one of them under Settings > Features > Keys).
- Turn the cursor trail off without rebuilding:
    launchctl setenv WARP_DISABLE_CURSOR_TRAIL 1   (then relaunch WarpOss)
- If the Dock still shows the old icon: killall Dock
EOF
