# MyNotch Design Direction

Design Read: Reading this as a macOS hardware utility product page and native SwiftUI interface for MacBook M3/M2/M1 owners and developers working with AI CLI agents, in a tactile anodized-hardware and OLED-bezel craft language, dial ENERGY 2 / RHYTHM 3 / MOTION 2.

Dial: ENERGY 2 / RHYTHM 3 / MOTION 2

## Identity & Motif

- **Product soul:** MyNotch lives inside the physical camera bezel of a MacBook. Unlike generic SaaS tools, it is anchored to a real piece of black glass and milled aluminum at the top edge of the display.
- **Identity motif:** The **Notch Bezel Curve** (concave top fillet flaring smoothly into the screen frame, paired with concentric rounded bottom corners). This silhouette recurs on the native app island, the live interactive MacBook bezel stage on the web page, and the hardware specification tabs.

## Palette & Measured Contrast (R-29: 2 core neutrals + 1 signal accent)

Why this palette: The app's official icon (`assets/icon-1024.png`) pairs anodized charcoal-black hardware with phosphor equalizer green, so both the native app and the website use warm aluminum/obsidian neutrals with one phosphor-green signal accent reserved strictly for the primary download CTA and active audio/timer indicators.

### Dark Theme ("Obsidian Screen", default for hardware notch context, paired with full Light Theme toggle)
- `--bg`: `#0C0D10` (deep display chassis)
- `--surface`: `#15171C` (elevated panel)
- `--ink`: `#F4F5F7` (`17.81:1` on `#0C0D10`, WCAG AAA)
- `--muted`: `#A3AAB8` (`7.68:1` on `#15171C`, `8.33:1` on `#0C0D10`, WCAG AAA)
- `--control-border`: `#6E7687` (`3.93:1` on `#15171C`, passes WCAG 1.4.11 3:1 non-text contrast)
- `--hairline`: `#262A34` (decorative non-interactive divider only)
- `--accent`: `#22C55E` (`7.87:1` on `#15171C`), CTA ink `#05140A` on `#22C55E` (`8.30:1`)
- `--danger-bg` / `--danger-ink`: `#2C1215` / `#FCA5A5` (`9.19:1`)

### Light Theme ("Anodized Silver")
- `--bg`: `#F5F4F0` (warm silver-paper tone, avoiding sterile pure white)
- `--surface`: `#FFFFFF`
- `--ink`: `#111318` (`16.88:1` on `#F5F4F0`)
- `--muted`: `#4A505C` (`7.36:1` on `#F5F4F0`, `8.10:1` on `#FFFFFF`)
- `--control-border`: `#6B707D` (`4.50:1` on `#F5F4F0`, `4.89:1` on `#FFFFFF`)
- `--hairline`: `#DCDAD3`
- `--accent`: `#15803D` (`5.02:1` against `#FFFFFF`), CTA ink `#FFFFFF` on `#15803D` (`5.02:1`)
- `--danger-bg` / `--danger-ink`: `#FEF2F2` / `#991B1B` (`7.60:1`)

## Typography (R-06)

- **UI & Headlines:** System Apple stack (`-apple-system, BlinkMacSystemFont, "SF Pro Display", "SF Pro Text", "Helvetica Neue", sans-serif`). Reason: MyNotch is a native macOS menu-bar utility, and rendering the site in Apple's native SF system grotesque makes the web simulator and typography match the user's actual Mac menu bar with zero external font render-blocking (R-40).
- **Code & Numerals:** `"SF Mono", ui-monospace, Menlo, monospace` used strictly for real shell commands (`curl`, `mynotch-sub`), SHA-256 checksums, and tabular countdown digits (`font-variant-numeric: tabular-nums`), never for headings.

## Border Radius Hierarchy (R-11)

- Notch hardware island: `22px` bottom corners with `8px` concave top bezel ears (hardware contour).
- Panels and interactive stage: `16px` outer frame, `10px` inner controls (concentric radius formula `R_outer - padding`).
- Buttons and form inputs: `8px` tactile macOS control radius (not pills, preserving clear distinction from status chips).
- Compact hardware chips inside the island simulator: `999px` capsule to match native SwiftUI `ChipsRow`.

## Section Rhythm & Decisions (RHYTHM 3, R-05, R-31)

1. **Top Bar:** Minimal product mark (real app icon + title), 3 real anchor links (`#stage`, `#capabilities`, `#subscriptions`, `#faq`), Light/Dark theme switch, and direct download button.
2. **Section 1 (Asymmetric Hero + Live Interactive MacBook Bezel Stage):** Split header above a full-width interactive MacBook M3 Pro top-bezel simulator where visitors switch island states (iPhone compact wings, expanded player + AirPods/Watch, Pomodoro timer, budget alert), toggle music playback, or pause continuous waveform motion (R-39).
3. **Section 2 (Editorial Specification Ledger):** Two-column asymmetric hardware specification rows separated by hairlines (not uniform 3-card grids or bento mosaics), pairing each capability group with exact macOS data sources (`SPBluetoothDataType`, `EventKit`, `Carbon HIToolbox`, `AppleScript`).
4. **Section 3 (Interactive `subscriptions.json` Builder & Agent CLI Bridge):** Functional two-pane configurator where users add/validate subscriptions, inspect Empty / Loading / Error states (R-27), preview how the notch badge renders, copy the exact `mynotch-sub` command for Claude Code / Codex / Gemini CLI, or download a real `subscriptions.json` file.
5. **Section 4 (Release Checksum Bar & Product-Specific macOS FAQ):** Measured `MyNotch.zip` version, byte size, SHA-256 hash, direct Vercel download + GitHub Releases link, followed by 3 native `<details>` questions specific to macOS Gatekeeper, Apple Watch Continuity limits, and menu-bar hit testing.
