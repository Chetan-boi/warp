# Chetan's Warp fork — spec and status

This is a personal fork of [warpdotdev/Warp](https://github.com/warpdotdev/Warp)
(AGPL-3.0). Branch: `chetan/macos-shaders`. `main` is untouched upstream.

**If you are a new Claude session picking this up:** read this whole file
first. Do the "Status" checklist top to bottom. Never run `cargo` / the build
unless Chetan says it's build day.

---

## 1. What Chetan wants, and why

| Want | Why |
|---|---|
| **Keep Warp as the daily terminal** | He likes Warp's blocks, red failed-block tint, completions with descriptions, and the input editor. Ghostty can't do these (Ghostty blocks are still only a discussion upstream: ghostty-org/ghostty#7607). |
| **Ghostty-style cursor shaders**, starting with his cursor trail | He uses a custom mauve trail in Ghostty (`~/.config/ghostty/shaders/cursor_trail.glsl`) and misses it in Warp. Upstream request: warpdotdev/Warp#7959 (only "triaged", not ready-to-spec). |
| **Per-pane background images** | In Warp, the theme background image spans the whole window across split panes. In Ghostty each split pane draws its own copy of the image, fitted to that pane. He wants Ghostty's behaviour. |
| **No AI at all** | Warp pushes AI everywhere (agent mode, AI context menus, cloud agents, voice input). He finds it noise. |
| **macOS only** | It's the only machine he uses, and he wants shorter compile times. |
| **Quick terminal (drop-down on a hotkey)** | *Already built into Warp:* Settings → Features → Keys → Global hotkey → "Dedicated hotkey window". No fork work needed. |

Rules Chetan set:
- Prefer **switching things off** over deleting code (fewer merge conflicts with upstream).
- Don't build until he says so.

---

## 2. Status

- [x] Shallow clone into `~/Projects/.Others/Warp`, branch `chetan/macos-shaders`
- [x] Git LFS disabled for this repo only (see §6). Checkout is complete.
- [x] AI switched off (§3). No code deleted.
- [x] macOS-only: investigated, nothing worth deleting (§4)
- [ ] **Build day 1:** first build with `script/chetan/run` and fix whatever breaks (§5)
- [ ] Cursor trail shader in Metal (§7)
- [ ] Per-pane background image (§8)
- [ ] Later: decide whether to also propose either feature upstream (needs his own hand-written spec, see §10)

---

## 3. AI: how it is switched off

Warp's AI is behind **cargo features** in `app/Cargo.toml` (300 features,
212 on by default). Each feature only adds a runtime flag in
`app/src/features.rs` (`#[cfg(feature = "agent_mode")] FeatureFlag::AgentMode`).
So turning a feature off **can't break compilation**: the code still
compiles, it just never runs. It also **does not speed up builds**.

What this fork does:

1. **`script/chetan/ai-denylist.txt`**: 140 AI/cloud-agent features, grouped
   with comments. `?` marks ones that might not be AI-only. Delete a line to
   switch that feature back on.
2. **`script/chetan/features.py`**: prints Warp's `default` features minus the
   denylist (currently 72 kept, 140 off). New upstream features stay **on**
   automatically. It warns if a denylist name no longer exists.
   `python3 script/chetan/features.py --report` shows what's on and off.
3. **`script/chetan/run`**: replaces `./script/run`. It:
   - refuses anything but macOS,
   - builds the OSS channel (`warp-oss`, bundle `WarpOss.app`, its own data
     folder, so it never touches the official Warp install),
   - passes `--no-default-features` plus our list,
   - leaves out `gui`, which only enables `voice_input` (AI voice prompts).
     That one *does* shrink the build, dropping `cpal`, `hound` and `rubato`,
   - skips installing Warp's "common skills" (AI agent skill files).
4. **`app/src/settings/ai.rs`**: the master switch `is_any_ai_enabled`
   ("If false, all AI features are disabled") now defaults to `false`.
   Upstream test `ai_autodetection_defaults_to_opt_in` in
   `app/src/settings/ai_tests.rs` was updated to expect `false`.
   - Note: `app/src/settings/onboarding.rs` sets it to `true` when a user
     signs in with a Warp account. Using the fork **without signing in** keeps
     AI off. If you do sign in, turn it off again in Settings → AI.

Still compiled but unused: the crates `ai`, `ai_types`, `computer_use`,
`computer_use_mcp`, `mcp`, `input_classifier`, `natural_language_detection`,
`warp_multi_agent_client` and others. Removing them would mean editing
hundreds of call sites, which is exactly what Chetan wanted to avoid.

---

## 4. macOS only: why nothing was deleted

Checked 6 Dec 2026:
- Windows/Linux code is behind `#[cfg(target_os = ...)]` /
  `[target.'cfg(...)'.dependencies]`, so it is **already skipped** when building
  on macOS. Deleting it would save **no** compile time and cause merge conflicts.
- `wgpu` (the Linux/Windows renderer) is `optional` in `crates/warpui/Cargo.toml`
  and only enabled by `experimental-wgpu-renderer`, which nothing turns on. On
  macOS, Warp renders with **Metal** only
  (`crates/warpui/src/platform/mac/rendering/renderer.rs:43-54`).
- `script/chetan/run` refuses to run on non-macOS, so the fork is macOS-only
  in practice.
- Real compile-time savings, from biggest to smallest:
  1. dropping `gui`/`voice_input` (done),
  2. a lighter dev profile (try `CARGO_PROFILE_DEV_DEBUG=line-tables-only` on build day),
  3. incremental builds after the first one.

---

## 5. Build day: step by step (NOT done yet)

Machine facts (6 Dec 2026): full Xcode is installed and `xcrun --find metal`
works, which is needed because `crates/warpui/build.rs` compiles
`shaders.metal` with `xcrun metal`. `cargo-bundle` is **not** installed.

1. `cd ~/Projects/.Others/Warp`. `rust-toolchain.toml` pins **1.100.1**, so the
   first `cargo` command downloads that toolchain (~1.5 GB). Expected.
2. Bootstrap, *without* the AI skills:
   `./script/bootstrap --skip-common-skills`.
   Read `script/macos/bootstrap` first: it runs `brew install` (jq,
   shellcheck, sentry-cli, clang-format, create-dmg…) and may ask for sudo to
   `xcode-select`. Xcode is already selected, so that step should be a no-op.
3. `script/chetan/run --dont-open`. The first build will be long (tens of minutes).
4. Fix anything that breaks. If a denylisted feature turns out to be needed,
   remove its line from `ai-denylist.txt` rather than editing Rust code.
5. Launch `WarpOss.app` (path printed by the script, under
   `target/debug/bundle/osx/`). Check: no AI entry points, blocks work,
   completions work.
6. Optional: `./script/presubmit` (fmt, clippy, tests).

**Never** build with `--features release_bundle`: it turns on
`RELEASE_FLAGS` (`crates/warp_features/src/lib.rs:1123`), including
**Autoupdate**, which would replace the fork with official Warp.

---

## 6. Repo setup notes

- Cloned with `git clone --depth 1` (shallow) on 6 Dec 2026, at upstream commit
  `46ce2b2` "Bump Rust toolchain from 1.94.0 to 1.100.1 (#17082)".
- Warp uses **Git LFS** only for `*.pdb` (Windows debug files) and
  `crates/input_classifier/models/**` (an AI model). `git-lfs` isn't installed
  and isn't needed. The repo-local config sets `filter.lfs.*` to empty and
  `filter.lfs.required=false`, so those files stay as small pointer files.
- Upstream has an accidental "LOCAL VERIFICATION ONLY (never commit)" block in
  `crates/warpui/build.rs:81-87` that writes an empty metallib when
  `WARP_LOCAL_SKIP_METAL` is set. Never set that variable, or Warp gets no shaders.

---

## 7. Feature: cursor trail shader (Metal)

### How Warp draws a frame today
- `crates/warpui/build.rs` compiles `metal/shaders/shaders.metal` to
  `shaders.metallib` at **build time** (`xcrun metal` + `xcrun metallib`), and
  bindgens `shader_types.h` to Rust (allowlist: `Uniforms`, `PerRectUniforms`).
- `crates/warpui/src/platform/mac/rendering/metal/renderer.rs`:
  - `:38` metallib embedded with `include_bytes!`, `:176-177` loaded
  - three pipelines (rects, images, glyphs) at `:180-223`, made by `create_pipeline` `:260-283`
  - **one render pass per frame** straight into `drawable.texture()`:
    `RenderPass::new` `:50-66`, `Frame::draw` `:333-375`, present/commit in `finish_with_capture` `:74-105`
  - `Renderer::render` `:285-305`, called from the trait impl `:1057-1100`
  - `resize` at `:1102` is currently a no-op
- Frames are requested by `warp_update_layer` (`platform/mac/window.rs:1391-1449`)
  and `setNeedsDisplayAsync` (`window.rs:1187-1208`).

### Where the cursor is
- Terminal grid: `render_cursor`, `app/src/terminal/grid_renderer.rs:2413-2477`.
  Already caches its rect as `terminal_view:cursor_{id}` (`:2441-2444`).
- Input editor (where most typing happens): `draw_cursors`, `app/src/editor/view/element.rs:820-855`.
- Rich editor: `crates/editor/src/render/element/paint.rs:277-320`.
- The renderer only receives a `Scene` (`crates/warpui_core/src/scene.rs:18-27`),
  which knows nothing about the cursor today.

### Plan (version A: Chetan's trail, hard-coded, macOS only)
1. **Scene → cursor:** add `cursor: Option<RectF>` to `Scene` plus a setter.
   The three cursor painters above set it, **only for the focused view**.
   Convert to device pixels with `scene.scale_factor()`, as renderer.rs `:350` does.
2. **Remember movement:** in the Metal `Renderer` struct (`:152-155`) keep
   `cursor`, `prev_cursor` and `cursor_changed_at: Instant`. When the rect
   changes: prev = old, cursor = new, changed_at = now.
3. **Render to a texture first:** when the effect is on, point `RenderPass` at
   a cached offscreen BGRA8 texture the size of the drawable (recreate it when
   the size changes) and run `Frame::draw` unchanged.
4. **Post pass:** a second encoder on the same command buffer targets
   `drawable.texture()` with a new pipeline (**blending off**) that draws one
   fullscreen triangle using the shader below.
5. **Keep animating:** while `now - cursor_changed_at < 0.18 s`, keep
   requesting redraws, or the trail freezes mid-way (Warp only redraws when
   something changes).
6. Add `PostUniforms` to `shader_types.h` and to the bindgen allowlist in `build.rs`.

### The shader (port of the Ghostty GLSL, untested)
```metal
// in shader_types.h
typedef struct {
    vector_float2 resolution;        // drawable size, device pixels
    float time;                      // seconds since renderer start
    float cursor_changed_at;         // same clock
    vector_float4 cursor;            // x, y (top-left, y DOWN), w, h  (device px)
    vector_float4 prev_cursor;
} PostUniforms;

// in shaders.metal
struct PostOut { float4 position [[position]]; float2 uv; };

vertex PostOut post_vertex(uint vid [[vertex_id]]) {
    float2 p = float2((vid << 1) & 2, vid & 2);       // one big triangle
    PostOut o;
    o.position = float4(p * 2.0 - 1.0, 0.0, 1.0);
    o.uv = float2(p.x, 1.0 - p.y);                   // texture y goes down
    return o;
}

static float2 cursor_center(float4 c) { return c.xy + c.zw * 0.5; }

fragment float4 post_fragment(PostOut in [[stage_in]],
                              texture2d<float> scene [[texture(0)]],
                              constant PostUniforms &u [[buffer(0)]]) {
    constexpr sampler s(filter::nearest);
    float4 color = scene.sample(s, in.uv);

    const float DURATION = 0.18;                      // seconds
    const float3 TRAIL = float3(0.796, 0.651, 0.969); // mauve #cba6f7
    float age = u.time - u.cursor_changed_at;
    if (age > DURATION) return color;

    float2 from = cursor_center(u.prev_cursor), to = cursor_center(u.cursor);
    if (distance(from, to) < u.cursor.w * 1.5) return color;   // just typing

    float2 p = in.uv * u.resolution;
    float2 pa = p - from, ba = to - from;
    float t = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-4), 0.0, 1.0);
    float d = length(pa - ba * t);
    float progress = age / DURATION;
    if (t < progress) return color;                   // tail shrinks into cursor

    float width = u.cursor.w * 0.45 * t;              // thin at old spot, thick at new
    float inside = 1.0 - smoothstep(width - 1.0, width + 1.0, d);
    color.rgb = mix(color.rgb, TRAIL, inside * (1.0 - progress) * 0.6);
    return color;
}
```

### Version B (only if going upstream)
User-loadable GLSL files like Ghostty: translate GLSL → MSL/WGSL at runtime
(e.g. with naga), a setting to pick the file, error handling for broken
shaders, both renderers. Days of work, and goes through #7959's spec process.

---

## 8. Feature: per-pane background image

### Today
- The theme YAML (`~/.warp/themes/*.yaml`, `background_image.path` / `opacity`)
  is parsed in `crates/warp_core/src/ui/theme/mod.rs` (`Image` `:21-31`, path
  resolution `:64-80`, `WarpTheme.background_image` `:596`, getter `:648-650`).
- Drawn **once per window** in `Workspace::render`
  (`app/src/workspace/view.rs:26935`): an `Image::new(...).cover()` under the
  whole workspace in a `Stack` (`:28039-28057`).
- The darkening overlay is also window-wide: `Container::with_background(get_terminal_background_fill)`
  at `view.rs:26963,26974`, opacity from `app/src/workspace/util.rs:387-410`
  (`(100 - img.opacity) * ratio`).
- Pane layout: `PaneGroup::render` `app/src/pane_group/mod.rs:8325-8343`,
  tree `pane_group/tree.rs:516-521` (leaf `:720-741`, branch `Flex` `:1056-1092`),
  each leaf is a `PaneView` (`app/src/pane_group/pane/view/mod.rs`,
  `render` at `:381`, wraps a `Container` in `SavePosition(pane_id.position_id())`).

### Plan
1. In `PaneView::render`, wrap the pane's content in a `Stack`:
   `Image::new(theme.background_image().source(), …).cover()` with the theme
   opacity, then the overlay fill (`get_terminal_background_fill`), then the
   content. Each pane's own `Flex` size then drives its own cover fit, which
   gives Ghostty's behaviour.
2. Remove the window-level image (`view.rs:28039-28057`) and the panel-wide
   overlay (`:26963,26974`) so they don't stack twice. Areas outside panes
   (tab bar, side panels) get a plain fill instead.
3. Ideally behind a setting ("background image: per window / per pane"),
   default per pane in this fork.

---

## 9. Every change in this fork (keep this list current)

| File | Change | Why |
|---|---|---|
| `SPEC.md` | new | This document |
| `script/chetan/ai-denylist.txt` | new | AI features to switch off |
| `script/chetan/features.py` | new | default features minus denylist |
| `script/chetan/run` | new | macOS-only, AI-free build launcher |
| `app/src/settings/ai.rs` | `is_any_ai_enabled` default `true` → `false` | master AI switch off |
| `app/src/settings/ai_tests.rs` | one assert flipped | keep the test suite green |
| `.git/config` (local only, not committed) | `filter.lfs.*` emptied | no git-lfs needed |

Only the two `.rs` edits touch upstream files, so pulling upstream should rarely conflict.

---

## 10. Keeping up with upstream, licence, contributing

- **Updating:** `git fetch --depth 1 origin main`, then `git rebase origin/main`
  on this branch. Shallow history makes rebases awkward. If it complains,
  `git fetch --unshallow` once (bigger download).
- After updating, run `python3 script/chetan/features.py --report` and read
  the warnings: renamed AI features need their denylist lines updated, and
  **new** AI features need adding.
- **Licence:** AGPL-3.0. Fine for personal use. If the fork is ever published
  or shared as an app, the source (with these changes) must be published too,
  under AGPL.
- **Upstream (#7959):** Warp's process is issue, then `ready-to-spec`, then a
  spec PR (`specs/…/product.md` + `tech.md`), then code. Chetan plans to
  comment after 10 Dec asking `@oss-maintainers` for ready-to-spec. That
  comment and spec should be in his own words. This fork is AI-built and is
  not something to submit as his own work.
