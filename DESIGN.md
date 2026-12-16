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
