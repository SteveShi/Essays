---
version: alpha
name: Essays Design System
description: Unified design system for the Essays multiplatform SwiftUI Memos client (Liquid Glass native theme) and its multilingual atmospheric marketing website.
colors:
  primary: "#3A6A6F"
  primary-strong: "#254A4D"
  secondary: "#5A5248"
  tertiary: "#D08A2E"
  neutral: "#F6F0E7"
  surface: "#FBF9F6"
  surface-accent: "#EADFCE"
  on-surface: "#1C1B19"
  dark-surface: "#151516"
  dark-on-surface: "#F2F2F2"
  error: "#FF3B30"
typography:
  headline-display:
    fontFamily: "DM Serif Display, serif"
    fontSize: 56px
    fontWeight: 400
    lineHeight: 1.15
    letterSpacing: 0em
  headline-lg:
    fontFamily: "SF Pro, -apple-system, BlinkMacSystemFont, sans-serif"
    fontSize: 28px
    fontWeight: 600
    lineHeight: 1.25
  headline-md:
    fontFamily: "SF Pro, -apple-system, BlinkMacSystemFont, sans-serif"
    fontSize: 20px
    fontWeight: 600
    lineHeight: 1.3
  headline-sm:
    fontFamily: "SF Pro, -apple-system, BlinkMacSystemFont, sans-serif"
    fontSize: 17px
    fontWeight: 600
    lineHeight: 1.35
  body-lg:
    fontFamily: "IBM Plex Sans, LXGW WenKai, -apple-system, sans-serif"
    fontSize: 18px
    fontWeight: 400
    lineHeight: 1.6
  body-md:
    fontFamily: "SF Pro, -apple-system, BlinkMacSystemFont, sans-serif"
    fontSize: 14px
    fontWeight: 400
    lineHeight: 1.5
  body-sm:
    fontFamily: "SF Pro, -apple-system, BlinkMacSystemFont, sans-serif"
    fontSize: 13px
    fontWeight: 400
    lineHeight: 1.45
  label-lg:
    fontFamily: "SF Pro, -apple-system, BlinkMacSystemFont, sans-serif"
    fontSize: 14px
    fontWeight: 600
    lineHeight: 1.3
  label-md:
    fontFamily: "SF Pro Rounded, -apple-system, sans-serif"
    fontSize: 13px
    fontWeight: 500
    lineHeight: 1.25
  label-sm:
    fontFamily: "SF Pro, -apple-system, BlinkMacSystemFont, sans-serif"
    fontSize: 11px
    fontWeight: 500
    lineHeight: 1.2
  mono-body:
    fontFamily: "SF Mono, ui-monospace, Menlo, monospace"
    fontSize: 13px
    fontWeight: 400
    lineHeight: 1.5
  mono-caption:
    fontFamily: "SF Mono, ui-monospace, Menlo, monospace"
    fontSize: 11px
    fontWeight: 400
    lineHeight: 1.4
spacing:
  xs: 4px
  sm: 8px
  md: 12px
  standard: 16px
  lg: 20px
  xl: 24px
  huge: 32px
  section-gap: 64px
  sidebar-width: 260px
  sidebar-item-height: 36px
  memo-card-min-height: 80px
rounded:
  none: 0px
  sm: 6px
  md: 8px
  lg: 12px
  card: 14px
  media: 18px
  feature: 20px
  xl: 24px
  full: 999px
components:
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "#FFFFFF"
    typography: "{typography.label-md}"
    rounded: "{rounded.full}"
    padding: 12px
  button-secondary:
    backgroundColor: "{colors.neutral}"
    textColor: "{colors.primary-strong}"
    typography: "{typography.label-md}"
    rounded: "{rounded.full}"
    padding: 12px
  app-card:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.on-surface}"
    rounded: "{rounded.card}"
    padding: "{spacing.standard}"
  web-card-dark:
    backgroundColor: "{colors.dark-surface}"
    textColor: "{colors.dark-on-surface}"
    rounded: "{rounded.xl}"
    padding: "{spacing.xl}"
  tag-pill:
    backgroundColor: "{colors.surface-accent}"
    textColor: "{colors.primary-strong}"
    typography: "{typography.label-sm}"
    rounded: "{rounded.full}"
    padding: 6px
  sidebar-item:
    backgroundColor: "{colors.neutral}"
    textColor: "{colors.on-surface}"
    height: "{spacing.sidebar-item-height}"
    rounded: "{rounded.md}"
    padding: "{spacing.sm}"
---

# Essays Design System

## Overview

Essays is a quiet, focused, native multiplatform (macOS 15+ and iOS 17+) SwiftUI client for self-hosted Memos servers, paired with a calm atmospheric marketing website (`Website/`). The design language unites two complementary expressions of the same restrained writing-first identity:

- **Native App (`Theme/LiquidGlassTheme.swift`)**: Built on Apple HIG & Liquid Glass layering — **crisp, opaque semantic surfaces for content** (`ContentCardSurface`) paired with translucent floating surfaces strictly reserved for navigation/control chrome (`AdaptiveControlSurface`: native OS 26 `.glassEffect(.regular, in:)`, `.regularMaterial` fallback on macOS 15/iOS 17–18, and solid fallback when Reduce Transparency is enabled).
- **Multilingual Website (`Website/styles.css`, `Website/theme-modes.js`)**: An editorial, atmospheric showcase supporting 6 switchable ambient modes (`night`, `moonlight`, `day`, `sunny`, `rainy`, `snowy`) with keyboard shortcuts (`N`, `M`, `D`, `S`, `R`, `W`), subtle ambient overlays, and smooth `400ms` custom-property transitions.

## Colors

### Website Atmospheric Palettes (`Website/styles.css`)

The daytime default (**Day Mode**) pairs warm parchment neutrals with a deep slate-teal accent, ensuring high legibility and calm warmth:

- **Primary (`#3A6A6F`) & Primary Strong (`#254A4D`)**: Deep mineral teal used for primary CTA buttons, active language pills, and secondary button borders.
- **Neutral (`#F6F0E7`) & Surface Accent (`#EADFCE`)**: Warm paper-tone background gradient base.
- **Surface (`#FBF9F6`) & On-Surface (`#1C1B19`)**: Soft ivory cards carrying high-contrast charcoal ink, with **Secondary (`#5A5248`)** for muted captions and summaries.

Additional atmospheric modes adapt the full palette smoothly via registered CSS `@property` tokens:

- **Default Dark / Base (`:root`)**: `#0F0F10` background, `#151516` card, `#F2F2F2` ink, `#A0A0A0` muted, `#7AD6DC` / `#9EE8EC` cyan accent.
- **Night (`.mode-night`)**: `#0F0F10` background, `#151517` card, `#F1F1F2` ink, `#8AA0FF` / `#B7C2FF` periwinkle accent.
- **Moonlight (`.mode-moonlight`)**: `#0C1116` background, `#131C24` card, `#EEF4FF` ink, `#8BD0FF` / `#BFE8FF` ice-blue accent with twinkling starlight overlay.
- **Sunny (`.mode-sunny`)**: `#FFF5DC` background, `#FFF9EE` card, `#2B2418` ink, `#D08A2E` / `#A66512` amber accent.
- **Rainy (`.mode-rainy`)**: `#E6EEF2` background, `#F1F6F9` card, `#1B2A35` ink, `#3B6B8A` / `#2B4E66` steel-blue accent.
- **Snowy (`.mode-snowy`)**: `#F3F6FB` background, `#F8FBFF` card, `#1C2732` ink, `#5B8BC7` / `#3F6FA8` winter-blue accent.

### Native App Semantic Palette (`Theme/LiquidGlassTheme.swift`)

- Defers window chrome, text hierarchy, and separators to native AppKit/UIKit semantic colors (`Color.accentColor`, `.labelColor`, `.secondaryLabelColor`, `.tertiaryLabelColor`, `.separatorColor`, `.windowBackgroundColor`, `.controlBackgroundColor` / `.secondarySystemGroupedBackground`).
- **Status Colors**: System `green` (success), `orange` (warning), `red` (error), `blue` (info) — always paired with SF Symbols icons so status is never conveyed by color alone.
- **Content vs. Control Layer**: Content cards use crisp semantic backgrounds (`cardFill`) with subtle selection/hover accents and Increased Contrast border scaling; floating chrome (Quick Capture bar, detail comment bar) uses `AdaptiveControlSurface` honoring `accessibilityReduceTransparency`.
- **Tags & Pinned State**: Tag pills use `accent @ 14%` fill with `accent` foreground; pinned memos use system `orange` accents (`orange @ 12%` fill, `orange @ 35%` border).

## Typography

### Native App Scale (`ThemeTypography`)

Uses Apple semantic Dynamic Type text styles (`Font.largeTitle`, `.title`, `.title2`, `.title3`, `.headline`, `.body`, `.callout`, `.subheadline`, `.footnote`, `.caption`, `.caption2`, plus `.system(.callout/.caption, design: .monospaced)`) with `.monospacedDigit()` on counts and timestamps so typography scales cleanly across macOS and iOS Accessibility text sizes.

### Website Editorial Scale (`Website/styles.css`)

- **Display & Brand**: `DM Serif Display` (`28px` brand wordmark with `0.5px` tracking; fluid `clamp(32px, 4vw, 56px)` hero `h1`).
- **English UI & Copy**: `IBM Plex Sans` (`300`, `400`, `500`, `600`) with `18px` hero/story leads (`line-height: 1.6`) and `28px` section headers.
- **Simplified Chinese (`html[lang="zh-Hans"]`)**: Prioritizes `LXGW WenKai` before `IBM Plex Sans` for warm, literary Chinese prose legibility.

## Layout

### Native App Layout (`ThemeSpacing`)

- **macOS & iPadOS**: Three-pane `NavigationSplitView` (`SidebarView` using native `List(.sidebar)` at `200–280px` ideal `230px` → `MemoListView` at `320px+` ideal `380px` with native `.searchable` toolbar search → `MemoDetailView` at `420px+` with `700px` max editorial reading measure and `.safeAreaInset` comment bar), paired with an optional right-hand `.inspector` hosting the locale-aware calendar heatmap and tag cloud.
- **iPhone (Compact)**: Native four-tab `TabView` (`Timeline`, `Library`, `Attachments`, `Settings`) eliminating compact split-view double navigation.
- Built on a strict 4px base rhythm (`4px`, `8px`, `12px`, `16px`, `20px`, `24px`, `32px`), with `16px` standard card padding and `24px` section spacing.

### Website Layout (`Website/styles.css`)

- Full-viewport flex column (`.page`, `z-index: 2`) layered above fixed ambient canvas (`.shade-canvas`, `z-index: 0`) and weather overlays (`.atmosphere`, `z-index: 1`).
- Generous `8vw` horizontal gutters (`padding: 32px 8vw 80px`), `64px` vertical section rhythm, and fluid auto-fit CSS Grids (`minmax(280px, 1fr)` hero, `minmax(260px, 1fr)` alternating story cards, `minmax(220px, 1fr)` feature cards).
- Single responsive collapse breakpoint at `720px` stacking header and wrapping navigation.

## Elevation & Depth

- **Native App**: Clear separation of planes — content cards sit cleanly on semantic surfaces (`ContentCardSurface`, `0.5pt` hairline border, `1pt` on selection or Increased Contrast) without stacked drop shadows or glass blur; floating control bars use `AdaptiveControlSurface` (OS 26 `.glassEffect(.regular)` / `.regularMaterial` / opaque fallback under Reduce Transparency).
- **Website**: Content cards float cleanly over radial atmospheric backgrounds using soft, mode-tinted ambient drop shadows (`0 24px 60px`, opacity `0.12`–`0.20` in light modes and `0.45`–`0.60` in dark modes) and `0 20px 40px rgba(0, 0, 0, 0.25)` on app screenshots.

## Shapes

- **Native App Corners**: Continuous native Apple radii (`style: .continuous`) — native system button shapes (`.borderedProminent` + `.buttonBorderShape(.capsule)` for primary save actions), `12px` for content cards (`ContentCardSurface`), `14px`–`16px` for floating control surfaces (`AdaptiveControlSurface`), and `Capsule` (`999px`) for tags.
- **Website Corners**: Soft, generous editorial geometry — `24px` (`--radius`) for story, assistant, and download containers, `20px` for feature cards, `18px` for media previews, and full pills (`999px`) for CTA buttons, language toggles, and the mode switcher.

## Components

- **Buttons**:
  - *Native*: Standard SwiftUI button styles (`.borderedProminent`, `.bordered`, `.borderless`) with system `.controlSize` and full accessibility labels; destructive actions (`Delete`, `Sign Out`) require `.confirmationDialog`.
  - *Website (`.cta a`)*: Full pill (`999px`), `12px 20px` padding, `600` weight. Primary fills `--accent` with `#FFF` text; secondary uses transparent fill with `1px solid var(--accent-strong)`.
- **Cards**:
  - *Native (`ContentCardSurface`)*: Crisp semantic surface + hairline border highlighting selection/hover, full `.contextMenu` actions, and zero glass blur on readable content.
  - *Website (`.story-item`, `.feature`, `.assistant`, `.download`)*: Solid `--card` surface, `24px`–`32px` padding, alternating two-column media/copy layout in `.story-item`.
- **Mode Switcher & Language Pills**: Floating `999px` pill containers (`--card` at 85% mix, `1px` subtle ink border) housing uppercase mode buttons (`N M D S R W`) and active-accent language toggles.
- **Tags & Sidebar Rows**: Capsule tags (`accent @ 14%` fill) and native `List(.sidebar)` rows with `.badge(count)` and `.monospacedDigit()`.

## Do's and Don'ts

- **Do** use semantic SwiftUI / AppKit colors (`LiquidGlassTheme.colors`) in the app so macOS and iOS light/dark appearances stay native.
- **Do** register any new website theme mode in both `Website/styles.css` (`.mode-*`) and `Website/theme-modes.js` (`availableModes` / `keyModeMap`), maintaining WCAG AA text contrast between `--ink` / `--muted` and `--card` / `--bg`.
- **Do** keep `LXGW WenKai` active for `html[lang="zh-Hans"]` on the website and localize every visible app string in `Resources/Localizable.xcstrings`.
- **Don't** hardcode opaque light/dark hex colors inside SwiftUI views when a `LiquidGlassTheme` semantic token or `.ultraThinMaterial` applies.
- **Don't** introduce harsh, high-opacity drop shadows or sharp `0px` corners that clash with the Liquid Glass and soft-editorial surface hierarchy.
- **Don't** alter timing curves arbitrarily — keep native transitions anchored to `ThemeAnimation` (`0.15s` fast, `0.25s` standard, `0.35s` slow, spring `0.3 / 0.7`) and website theme cross-fades at `400ms ease`.
