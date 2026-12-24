# MyNotch Design Direction (v2: Raycast-Grade macOS Craft)

Design Read: Reading this as a flagship macOS hardware utility product page for MacBook Apple Silicon owners and AI-agent power users, in an obsidian anodized-aluminum and choreographed live-UI language inspired by raycast.com, dial ENERGY 3 / RHYTHM 3 / MOTION 3.

Dial: ENERGY 3 / RHYTHM 3 / MOTION 3

## Why v1 Read as Sterile ("Нейрослоп") and How v2 Fixes It

1. **v1 flaw (Sterile Default):** Flat `#15171c` rectangles with thick `1.5px` grey wireframe borders, a cramped two-column hero, static specification paragraphs instead of live product motion, and a bureaucratic form instead of guided onboarding.
2. **v2 fix (Raycast-inspired craft anchored to real MyNotch features):**
   - **Obsidian depth + 1px top specular catchlights:** `#07080a` canvas, `#111214` to `#0c0d0f` directional surfaces, subtle perimeter hairlines, and `inset 0 1px 0 rgba(255,255,255,0.18)` top glass highlights.
   - **Beveled brushed-silver primary Mac CTA:** High-contrast `#eaebed` to `#ffffff` tactile button (`14.75:1` ink contrast) with inner top specular highlight, dark outer bezel ring, Apple glyph, and `12px` monospace OS requirement sub-caption + inline Terminal install modal.
   - **Show, don't lecture:** A `1100px` framed macOS desktop stage with an animated cursor, live macOS notifications, and a floating 5-icon glass Dock that auto-plays 5 real MyNotch workflows (iPhone 16 Pro Max music wings, AirPods/Watch battery sync, AI agent running `mynotch-sub`, Pomodoro/Calendar/Downloads, and smooth corner-handle resizing without overlap).
   - **Tactile 3D Hardware Keyboard:** Physical dark keycaps (`⌥`, `⌘`, `N`, `Space`) that depress on click or real keyboard input to demonstrate zero-permission `Carbon HIToolbox` shortcuts.
   - **60-Second Guided Onboarding & 1-Click Profile Generator:** Interactive 3-step setup flow where users pick their theme, hotkey, budget, and AI subscriptions with 1-click toggles and download a ready-to-import `mynotch-backup.json`.

## Palette & Measured Contrast (WCAG AA / AAA Verified via `contrast-check.py`)

### Dark Theme ("Obsidian Ray", default)
- `--bg`: `#07080A`
- `--surface`: `#111214` / `--surface-deep`: `#0C0D0F`
- `--ink`: `#F4F4F6` (`18.24:1` on `#07080A`)
- `--ink-default`: `#A5A7AC` (`8.32:1` on `#07080A`, `7.79:1` on `#111214`)
- `--ink-muted`: `#8C8F96` (`5.79:1` on `#111214`, passes 4.5:1 normal text)
- `--control-rim`: `#696C73` (`3.56:1` on `#111214`, `3.38:1` `#626469` on `#07080A`, passes WCAG 1.4.11 3:1 non-text contrast)
- `--cta-bg` / `--cta-ink`: `#EAEBED` / `#18191B` (`14.75:1`)
- `--signal-green`: `#59D499` (`10.46:1` on `#0C0D0F`)
- `--signal-coral`: `#FF7A6B` (`7.64:1` on `#0C0D0F`)

### Light Theme ("Silver Unibody", full toggle)
- `--bg`: `#F4F4F6`
- `--surface`: `#FFFFFF`
- `--ink`: `#0C0D0F` (`17.70:1` on `#F4F4F6`)
- `--ink-default`: `#45484F` (`9.16:1` on `#FFFFFF`)
- `--ink-muted`: `#575B63` (`6.20:1` on `#F4F4F6`)
- `--control-rim`: `#6D717A` (`4.89:1` on `#FFFFFF`)
- `--cta-bg` / `--cta-ink`: `#16171A` / `#F4F4F6` (`16.32:1`)

## Dose Caps & Purpose Statements (Group 2 Purpose-Gate)

- **Glassmorphism (R-10, max 2 elements):** Applied strictly to (1) `.floating-nav` and (2) `.macos-dock` to separate floating OS chrome from underlying content. All cards and stages remain opaque.
- **Glow & Light Rays (R-13, max 2 focal elements):** Applied strictly to (1) `#hero-rays` diagonal refractive canvas feathered into `#07080a` to frame the primary download CTA, and (2) active illuminated 3D shortcut keys / album waveform inside the simulated hardware.
- **Motion (R-19, R-39, MOTION 3):** Auto-cycling 5-scene macOS showcase with animated cursor, progress bar, explicit `Пауза демо` button, and full `@media (prefers-reduced-motion: reduce)` pause compliance.
- **Typography (R-06):** Apple system UI / Inter grotesque (`-0.03em` tight display tracking on `h1`) paired with `"SF Mono", ui-monospace` strictly for `FIG_01..04` blueprint tags, shell commands, keycodes, and tabular timers.

---

## Native macOS Dynamic Island Interior (v0.9.3 Anti-Slop Architecture)

Design Read: Reading this as a native macOS hardware-anchored Dynamic Island utility surface for MacBook Apple Silicon power users, in a calm anodized-obsidian and precision telemetry language, dial ENERGY 2 / RHYTHM 2 / MOTION 2.

Dial (In-App Island HUD): ENERGY 2 / RHYTHM 2 / MOTION 2

### Why Pre-v0.9.3 Island Interior Read as Slop and How v0.9.3 Fixes It
- **Previous flaw:** 14 heterogeneous items (quick tools, running localhost TCP ports, passive Bluetooth keyboard/mouse/AirPods sensors, Calendar, and Pomodoro) were dumped into one `AdaptiveFlowLayout` of identical `Capsule()` pills with 13 neon accent icons, no hover feedback, localized port commas (`:4,310`), and a missing `macwindow.split.2x1` glyph.
- **v0.9.3 3-Layer Visual Hierarchy (R-05, R-11, R-14, R-31):**
  1. **Layer 1: Two-Row Quick Tools Dock (`10pt` outer dock, `7pt` cells):** Balanced 2-row grid (`4 + 3` equal-width cells for the 7 tools: `Поиск`, `Окна`, `Полка`, `Буфер`, `Зеркало`, `Система`, `Процессы`). Monochrome `#C4C7CE` icons at rest (`10.49:1` contrast) and `#E6E8EC` labels (`14.48:1` contrast), tactile hover surface (`white 0.13` + `#6E737D` rim `>= 3:1`), pointing-hand cursor, and **one deliberate focal accent** (`m.accentColor` `1.25pt` border + tinted icon) strictly on the currently open tool drawer.
  2. **Layer 2: Technical Runtime & Localhost Ports Strip (`6.5pt` rectangular tiles):** Two-column technical strip separating live dev servers (`Node`, `syncthing`), active mic calls, AI agents, and active downloads from passive sensors. Ports render verbatim without thousands separators (`:4310`, `:8384`) in tabular monospace tags.
  3. **Layer 3: Quiet Telemetry & Focus Bar (borderless at rest, `5.5pt` hover pill):** Hairline-separated passive status strip for Bluetooth peripherals (merging AirPods + Case into one concise readout), API quotas, Calendar, and Pomodoro. Icons stay `#B0B6C2` (`>= 5.84:1` across Classic, Graphite, Midnight, and Emerald themes), lighting up with `#FFB340` amber (`10.01:1`) + warning glyph only on real low-battery/permission warnings, or `m.accentColor` when Pomodoro is actively counting down.

### Calibrated Surface Themes & Accent System (v0.9.4, `contrast-check.py` Verified)
- **4 Surface Themes (`IslandTheme`, R-21, R-25, R-34):** Each non-classic theme blends from a dark notch-anchoring top edge into a visibly distinct anodized body with matching dock/cell surfaces and `>= 4.41:1` non-text borders:
  - `classic` (`Чёрный (вырез)`): `#000000` body, `#181A20` cells, `#6E737D` rim (`4.41:1`).
  - `graphite` (`Графит`): `#0D0F14` -> `#1E222D` body, `#282D3B` cells, `#838A99` rim (`4.58:1`).
  - `midnight` (`Полночь`): `#081020` -> `#122344` body, `#1A2F59` cells, `#7498D6` rim (`5.34:1`).
  - `emerald` (`Изумруд`): `#071611` -> `#0F2E24` body, `#173C30` cells, `#67B396` rim (`5.89:1`).
- **7 Calibrated Accents (`IslandAccent`, R-01, R-29, R-34):** Luminous dark-surface tokens (`green #3AE36B`, `blue #66B5FF`, `orange #FFA63E`, `pink #FF78BA`, `purple #C88EFF`, `red #FF7575`, `white #F4F4F6`) pass `>= 4.67:1` AA foreground contrast on every theme cell and `>= 8.05:1` AAA contrast with `#000000` ink on filled pills, paired with Light-Mode-adaptive Settings tokens (`>= 4.95:1` on `#E6E7EC` / `#FFFFFF`).
- **Deliberate Focal Accent Placement (One Deliberate Accent, R-13, R-31):** Accent color drives the top ambient shoulder light, bottom specular capsule catchlight, 1pt dock top hairline, hovered/active tool border & glyph, monospace `:port` dev badges, and the bottom equalizer signature mark, while resting tool and sensor glyphs remain calm monochrome (`#C4C7CE` / `#B0B6C2`).

---

## Spatial Workspace Capsule Architecture (v1.0.0)

Design Read: Reading this as a flagship native macOS Dynamic Island workspace suite for MacBook creators and AI developers, in an anodized-obsidian and optical liquid-glass hardware language, dial ENERGY 2 / RHYTHM 2 / MOTION 2.

- **4 Focused Workspaces + Floating Capsule Mode Bar (`IslandWorkspace`, `ModeBarStyle`, R-05, R-14, R-31):** Instead of stacking every module simultaneously on one tall canvas, expanded MyNotch divides into 4 single-purpose workspaces (`Пульт`, `Буфер`, `Студия`, `Агенты`) plus quick search (`⌥Space`). An active workspace icon springs open into a labeled accent pill inside a `6pt`-detached floating capsule bar below the island (or integrated inside the bottom rim via user setting).
- **5th Surface Theme `Liquid Glass` (`NSVisualEffectView` `.hudWindow`, R-10, R-25):** Preserves a solid `#000000` top camera collar (`0..34pt`) to blend with the physical MacBook notch while refracting the desktop beneath a calibrated dark scrim (`#0A0D14` @ `0.86..0.90`, worst-case `#23252C` over a pure `#FFFFFF` wallpaper, passing `>= 5.87:1` across all 7 accents and `>= 7.52:1` muted ink).
- **Studio Papers & Full-Screen Music Stage (`TypewriterPaper`, `MusicStageStyle`, R-13, R-19, R-25):**
  - `Noir` (`#ECEEF2` on `#0E1014`, `16.39:1`), `Graphite` (`#F0F2F7` on `#1A1E28`, `14.88:1`), and `Warm Cream` (`#1C1915` on `#F2EAD9`, `14.63:1`) with a cursor-tracking triangular spotlight cone and mechanical bottom carriage slider.
  - Full-screen `Music Stage` expands from the notch on explicit user click (`Stage`), driving perimeter screen glow and synchronized `.lrc` kinetic typography directly from real `CoreAudio Process Tap + Accelerate vDSP` beat/RMS levels (`Esc` dismisses immediately).
- **Collapsed `Live Activity Edge Glow` (Snowtop-safe `Height <= 36pt`):** A single `1.5pt` bottom rim thread lights up on the collapsed notch strictly while a background timer, download, teleprompter, or AI agent is active, keeping collapsed window height `<= 36pt <= 60pt`.
