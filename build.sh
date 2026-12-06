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
#   3. Build tools      - first run only: cargo-bundle (+ protoc if missing). Warp's full
#                         bootstrap also installs Docker, gcloud, PowerShell etc., not needed here
#   4. Build            - script/chetan/run (AI features off, see SPEC.md)
#   5. Icon             - swaps in script/chetan/AppIcon.icns and re-signs the app
#   6. Settings         - first run only: copies all of ~/.warp to ~/.warp-oss, so config and
#                         looks match the official Warp; hotkey window on Cmd+Esc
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

# Cargo's built-in git client stalls on slow connections ("transfer too slow"); the system
# git copes much better with Warp's ~20 git dependencies.
export CARGO_NET_GIT_FETCH_WITH_CLI=true CARGO_HTTP_TIMEOUT=120 CARGO_NET_RETRY=5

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

step "3/7 Build tools"
if ! command -v cargo-bundle >/dev/null 2>&1; then
  ./script/install_cargo_bundle
fi
if ! command -v protoc >/dev/null 2>&1; then
  brew install protobuf   # crates/remote_server/build.rs generates code with prost-build
fi
echo "cargo-bundle and protoc present."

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
  if [[ -d "$HOME/.warp" ]]; then
    ditto "$HOME/.warp" "$FORK_CONFIG"   # everything: settings, keybindings, themes, workflows
  fi
  touch "$FORK_CONFIG/settings.toml"
  # - app_icon "default" shows the icon inside the app bundle (ours). Any other choice
  #   (e.g. "comets") replaces the Dock icon at runtime and would hide the custom icon.
  # - Hotkey window on Cmd+Esc: thumb + pinky, unused by macOS (Force Quit is Cmd+Opt+Esc),
  #   and different from the official Warp's Ctrl+` so both apps can run at once.
  python3 - "$FORK_CONFIG/settings.toml" <<'PYEOF'
import re, sys, tomllib
path = sys.argv[1]
text = open(path).read()
if re.search(r'(?m)^app_icon\s*=', text):
    text = re.sub(r'(?m)^app_icon\s*=.*$', 'app_icon = "default"', text)
hotkey = tomllib.loads(text).get("global_hotkey", {}).get("dedicated_window")
if hotkey and "settings" in hotkey:
    text = re.sub(r'(?m)^keybinding\s*=.*$', 'keybinding = "cmd-escape"', text)
    text = re.sub(r'(\[global_hotkey\.dedicated_window\]\s*\nenabled\s*=\s*)\w+', r'\1true', text)
else:
    text = text.rstrip("\n") + """

[global_hotkey]

[global_hotkey.dedicated_window]
enabled = true

[global_hotkey.dedicated_window.settings]
keybinding = "cmd-escape"
active_pin_position = "top"
hide_window_when_unfocused = true
pin_position_to_size_percentages = { top = { width = 100, height = 40 }, bottom = { width = 100, height = 30 }, left = { width = 40, height = 100 }, right = { width = 40, height = 100 } }
"""
tomllib.loads(text)  # refuse to write a broken file
open(path, "w").write(text)
PYEOF
  echo "Copied ~/.warp to $FORK_CONFIG (app icon: default, hotkey window: Cmd+Esc)."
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

- Quick terminal: Cmd+Esc (the official Warp keeps Ctrl+\`, so they don't clash).
- Turn the cursor trail off without rebuilding:
    launchctl setenv WARP_DISABLE_CURSOR_TRAIL 1   (then relaunch WarpOss)
- If the Dock still shows the old icon: killall Dock
EOF
