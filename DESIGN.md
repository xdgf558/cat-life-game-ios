---
name: "养猫日记本 · 小橘与雪球 (Cat Diary · Marmalade)"
description: "Sunlit Washi & Cedar Sketchbook design system for native iOS & iPadOS"
colors:
  persimmon-cta: "#c64c1a"
  persimmon-ink: "#b34214"
  persimmon-dark-ink: "#f49a64"
  persimmon-pale: "#fcead9"
  sage-deliver: "#28815e"
  sage-ink: "#1b6347"
  sage-pale: "#e3f4eb"
  amber-gold: "#be7d16"
  rare-gold-fill: "#f2c14e"
  rare-gold-ink: "#523620"
  festive-berry: "#a83d47"
  festive-pine: "#387551"
  washi-paper: "#fffaf2"
  straw-cream: "#f5e9d6"
  warm-ivory: "#fef8ec"
  recessed-linen: "#ede0ca"
  cedar-border: "#dec09b"
  walnut-deep: "#866241"
  espresso-ink: "#4e3524"
  roasted-secondary: "#6e503c"
  hearth-dark-bg: "#211914"
  cedar-dark-paper: "#2d231c"
  ivory-dark-ink: "#f6ece0"
  sand-dark-secondary: "#d4beaa"
typography:
  display:
    fontFamily: "SF Pro Rounded, -apple-system, system-ui, sans-serif"
    fontSize: "26px"
    fontWeight: 900
    lineHeight: 1.15
  headline:
    fontFamily: "SF Pro Rounded, -apple-system, system-ui, sans-serif"
    fontSize: "18px"
    fontWeight: 800
    lineHeight: 1.25
  title:
    fontFamily: "SF Pro Rounded, -apple-system, system-ui, sans-serif"
    fontSize: "15.5px"
    fontWeight: 800
    lineHeight: 1.3
  body:
    fontFamily: "SF Pro Rounded, -apple-system, system-ui, sans-serif"
    fontSize: "14px"
    fontWeight: 500
    lineHeight: 1.45
  label:
    fontFamily: "SF Pro Rounded, -apple-system, system-ui, sans-serif"
    fontSize: "11px"
    fontWeight: 800
    lineHeight: 1.2
rounded:
  tile: "10px"
  control: "13px"
  card: "15px"
  dock: "22px"
  panel: "24px"
spacing:
  xs: "4px"
  sm: "8px"
  md: "12px"
  lg: "16px"
  xl: "24px"
components:
  button-primary:
    backgroundColor: "{colors.persimmon-cta}"
    textColor: "#ffffff"
    typography: "{typography.title}"
    rounded: "{rounded.card}"
    padding: "11px 16px"
    height: "44px"
  button-secondary:
    backgroundColor: "{colors.washi-paper}"
    textColor: "{colors.espresso-ink}"
    typography: "{typography.title}"
    rounded: "{rounded.card}"
    padding: "10px 14px"
    height: "44px"
  button-deliver:
    backgroundColor: "{colors.sage-deliver}"
    textColor: "#ffffff"
    typography: "{typography.label}"
    rounded: "999px"
    padding: "8px 12px"
    height: "44px"
  chip-filter:
    backgroundColor: "{colors.washi-paper}"
    textColor: "{colors.espresso-ink}"
    typography: "{typography.label}"
    rounded: "999px"
    padding: "6px 13px"
    height: "44px"
  chip-filter-active:
    backgroundColor: "{colors.rare-gold-fill}"
    textColor: "{colors.rare-gold-ink}"
    typography: "{typography.label}"
    rounded: "999px"
    padding: "6px 13px"
    height: "44px"
  card-washi:
    backgroundColor: "{colors.washi-paper}"
    textColor: "{colors.espresso-ink}"
    rounded: "{rounded.card}"
    padding: "14px"
  input-rename:
    backgroundColor: "{colors.straw-cream}"
    textColor: "{colors.espresso-ink}"
    typography: "{typography.title}"
    rounded: "{rounded.control}"
    padding: "12px 14px"
    height: "46px"
---

# Design System: 养猫日记本 · 小橘与雪球 (Cat Diary · Marmalade)

## Overview

**Creative North Star: "Sunlit Washi & Cedar Sketchbook"**

《养猫日记本 · 小橘与雪球》 frames an autonomous cat home and merge-crafting workbench inside a tactile, handwritten diary. Rather than floating translucent SaaS glass pills or arcade-style block buttons over hand-painted watercolors, the interface behaves like physical cotton-washi stationery, warm cedar wood trim, and Polaroid photo stock resting beside sunlit rooms. The hand-painted 13:6 rooms and living cats always command the viewport; chrome stays compact, calm, and anchored to safe edges so the artwork breathes.

Every surface supports both daytime and bedside play through dual-appearance semantic tokens: **Sunlit Washi** in Light Mode (unbleached cotton paper, straw cream, roasted espresso ink) and **Warm Cedar Lamp** in Dark Mode (hearth walnut, lamp-lit cedar, warm ivory ink), while physical keepsakes exported for sharing (Polaroid postcards, companion reports, festival letters) stay anchored to daylight cream paper. We explicitly reject cold gray system blurs (`.ultraThinMaterial` over warm illustrations), zero-blur neobrutalist block shadows, multi-layer nested card borders, and sub-11pt micro-labels.

**Key Characteristics:**
- Tactile cotton-washi and cedar wood surfaces (`WarmGlassBackground`, `PaperCard`, `recessedLinen` grooves) that stay warm and legible in both Light and Dark appearances.
- Single primary action hue (Roasted Persimmon) paired with Sage Leaf strictly for completed or deliverable states.
- Hand-painted icon continuity across scene transitions (`ui_diary`, `ui_shop`, `gen_toolbox`, `ui_home`) and live cat portrait medallions in the Home HUD.
- Strict native iOS ergonomics: `44×44 pt` minimum touch targets, native SwiftUI `Font.TextStyle` Dynamic Type scaling with an `11 pt` floor, inset-grouped `List` settings, and full VoiceOver coverage across all 42 merge cells.

## Colors

The palette pairs unbleached paper and cedar neutrals with sun-baked botanical pigments tuned so every text and button pair clears WCAG AA (`≥4.5:1`) in both Light and Dark Mode.

### Primary
- **Roasted Persimmon CTA** (`{colors.persimmon-cta}`): Sole primary interactive fill for primary CTAs (`去工作台`, `回家`, `收进日记本`, `保存`, affordable shop purchases, and active room/diary tabs) paired with crisp white labels.
- **Persimmon Ink** (`{colors.persimmon-ink}` in Light / `{colors.persimmon-dark-ink}` in Dark): Foreground accent text and icon tint on paper or cream surfaces (`完成` toolbar buttons, progress counts, rename pencil, decorate badge).
- **Sun-Bleached Persimmon Wash** (`{colors.persimmon-pale}`): Soft medallion and chip backdrop behind Xiaoju's portrait and pinned order targets.

### Secondary
- **Sage Leaf Deliver** (`{colors.sage-deliver}`): Reserved exclusively for positive completion—deliverable neighbor orders (`交单`), Xueqiu's level pill, and fulfilled checkmarks.
- **Deep Moss Ink** (`{colors.sage-ink}`): Foreground label tint on **Pale Sage Wash** (`{colors.sage-pale}`) for owned furniture and completed daily wishes.

### Tertiary
- **Amber Honey Gold** (`{colors.amber-gold}`): Coin iconography, XP bar warm highlight, and tutorial focus rings.
- **Keepsake Gold Foil & Espresso Stamp** (`{colors.rare-gold-fill}` paired with `{colors.rare-gold-ink}`): High-contrast (`6.69:1`) badge pair for `✦ 稀有瞬间` capsules, active filter chips, album star tiers, and lucky craft tags.
- **Winter Berry & Pine** (`{colors.festive-berry}` / `{colors.festive-pine}`): Seasonal accents confined to Christmas stamp cards, festive Polaroid borders, and holiday neighbor strips.

### Neutral
- **Cotton Washi Paper** (`{colors.washi-paper}` in Light / `{colors.cedar-dark-paper}` in Dark): Primary card, list row, and craft well surface.
- **Straw Cream** (`{colors.straw-cream}` in Light / `{colors.hearth-dark-bg}` in Dark): Sheet backdrop behind grouped lists, photo grids, and shop sections.
- **Warm Ivory Dock** (`{colors.warm-ivory}`): Opaque floating HUD and dock stock (`WarmGlassBackground`).
- **Recessed Linen Groove** (`{colors.recessed-linen}`): Unbordered inset tray well for Home toys/meals, progress tracks, and secondary chips.
- **Cedar Trim & Deep Walnut** (`{colors.cedar-border}` / `{colors.walnut-deep}`): Hairline wood-grain borders (`1–1.2 pt`) and non-usable item level badges.
- **Roasted Espresso & Muted Bark** (`{colors.espresso-ink}` / `{colors.roasted-secondary}` in Light; `{colors.ivory-dark-ink}` / `{colors.sand-dark-secondary}` in Dark): Primary and secondary typography across all UI surfaces.

### Named Rules
**The One Primary Accent Rule.** Roasted Persimmon (`RoomTheme.coral`) is the only general-purpose CTA fill; Sage (`RoomTheme.mint`) appears only when an order is ready to deliver or an item is already owned/completed.

**The Gold-Takes-Espresso Rule.** Never place white text on gold or amber fills (`rareBadgeFill`, `gold`); always pair gold capsules and active filter chips with `rareBadgeInk` (`#523620`) so small badges maintain `≥6:1` contrast.

**The Daylight Keepsake Export Rule.** Exported shareable keepsakes (`PolaroidPostcardView`, `FestivalCardPosterView`, and offscreen `CompanionReportPosterView`) pin `.environment(\.colorScheme, .light)` so shared images always look like physical cream paper even when the device is in Dark Mode.

## Typography

**Display Font:** SF Pro Rounded (`.system(..., design: .rounded)`)
**Body Font:** SF Pro Rounded (`.system(..., design: .rounded)`)

**Character:** Warm, friendly rounded terminals echo hand-lettered diary ink while retaining native San Francisco legibility across Simplified Chinese, Traditional Chinese, and English, scaled dynamically through SwiftUI `Font.system(_:design:weight:)` text styles (`DynamicTypeSize`-aware).

### Hierarchy
- **Display** (Black 900, 26pt, `.title1` metrics, max `1.25×`): Cover lockup and major milestone headings.
- **Headline** (Heavy 800, 18pt, `.headline` metrics, max `1.35×`): Celebration modal titles, customer order sheet headers, and cat rename headers.
- **Title** (Heavy 800, 15.5pt, `.subheadline` metrics, max `1.35×`): Primary button labels, settings list row titles, and section headers.
- **Body** (Medium 500, 14pt, `.body` metrics, max `1.45×`): Diary photo captions, neighbor serialized stories, and privacy prose.
- **Control & Badge** (Heavy 800, 12.5pt / 11pt floor, `.footnote` / `.caption2` metrics): HUD pills, room tabs, dock labels, merge level indicators, and tabular counters (`.monospacedDigit()`).

### Named Rules
**The 11pt Floor Rule.** No user-facing UI text, badge, tab count, or merge tile level indicator may drop below `11 pt` (`RoomTheme.font` clamps every base size to `max(11, baseSize)`).

**The Tabular Counter Rule.** Every live counter—coins, energy, countdown timers, character counts, and collection progress (`12/38`)—uses `.monospacedDigit()` so digits never jitter during gameplay.

## Layout

Both primary scenes (**Home** and **Workshop**) frame `13:6` hand-painted illustrations inside `SceneCanvasLayout` while respecting safe-area insets on iPhone and iPad:
- **Canvas-Aligned Chrome on Wide Screens:** On iPad and landscape viewports, floating HUD bars, banners, room switchers, and docks cap their width (`max(420–430pt, frame.width)`) so controls stay anchored over the room/workbench rather than stretching edge-to-edge across letterbox wings.
- **Workshop Art Preservation:** `WorkshopView` groups the energy/coin HUD and order/inspector strip at the top safe edge (`safeTop + 23` and `safeTop + 48 + headerHeight / 2`) so the painted arched window, potted ivy, and hanging scissors remain visible above the `6×7` merge mat, while the unified 6-slot cedar craft dock sits cleanly inside `safeBottom` below the mat.
- **First-Viewport Diary Grid:** `DiarySheetView` uses a single compact progress header and 44pt segmented tab bar so two full rows of Polaroid cards appear immediately without scrolling.
- **Native Grouped Settings:** `SettingsSheetView` and its language picker use native SwiftUI `List` (`.listStyle(.insetGrouped)`) with `RoomTheme.paper` row backgrounds over `RoomTheme.cream`.

## Elevation & Depth

Depth comes from warm tonal paper layering (`cream` → `warmIvory` → `recessedLinen` → `paper`) reinforced by soft, diffuse ambient shadows—never cold gray glass blur or hard zero-blur arcade drop blocks.

### Shadow Vocabulary
- **Floating Dock & HUD** (`shadow(color: .black.opacity(0.14), radius: 10, y: 4)`): Lifts `WarmGlassBackground` bars gently off the painted room canvas.
- **Tactile CTA Lift** (`shadow(color: coralShadow.opacity(0.36), radius: 8, y: 3.5)`): Soft warm persimmon cast under `WarmButtonStyle` and `homeWorkshopButton`, compressing to `radius: 2, y: 1` on press.
- **Paper Card Rest** (`shadow(color: .black.opacity(0.06), radius: 6, y: 2)`): Subtle separation for shop cards, Polaroids, and audio cards.
- **Celebration Modal** (`shadow(color: .black.opacity(0.22), radius: 18, y: 8)`): Deep diffuse elevation behind `WatercolorPanelBackground` overlays.

### Named Rules
**The Diffuse Shadow Rule.** Every shadow carries a soft blur (`radius ≥ 2`); `radius: 0` hard block shadows are banned across buttons, tabs, and cards.

**The Single-Groove Nesting Limit.** A floating dock (`WarmGlassBackground`) may hold one recessed unbordered linen groove (`recessedLinen`) and clean item tiles—never three stacked bordered boxes inside one another.

## Shapes

All rectangular containers use Apple's continuous superellipse (`RoundedRectangle(cornerRadius: ..., style: .continuous)`) stepped strictly by hierarchy:
- ** Celebration Panels:** `24 pt` (`RoomTheme.Radius.panel`) with an inner dashed stitching border (`[5, 4]`).
- **Floating Docks & Bars:** `22 pt` (`RoomTheme.Radius.dock`).
- **Cards & Primary Buttons:** `15 pt` (`RoomTheme.Radius.card`).
- **Inputs & Recessed Wells:** `13 pt` (`RoomTheme.Radius.control`).
- **Polaroids & Merge Tiles:** `9–10 pt` (`RoomTheme.Radius.tile`), with unlocked Polaroids alternating a gentle `±1.1°` scrapbook tilt and `WashiTapeStrip` (`-2.2°`) accents on pinned notes.
- **Pills & Counters:** Full `Capsule()` for compact status tags, room tabs, and filter chips.

## Components

### Buttons
- **Shape:** Continuous rounded rectangle (`15 pt` radius) for primary/secondary actions; `Capsule()` for inline order/shop actions; minimum `44×44 pt` hit area on every interactive control.
- **Primary (`WarmButtonStyle`):** `{colors.persimmon-cta}` fill, `#ffffff` text, `1.1 pt` inner white highlight (`28%` opacity), diffuse persimmon shadow, and `0.985` spring press scale.
- **Secondary (`SoftPaperButtonStyle`):** `{colors.washi-paper}` fill, `{colors.espresso-ink}` text, `{colors.cedar-border}` (`1.2 pt`) stroke.
- **Scene Bridge CTAs:** `homeWorkshopButton` pairs hand-painted `gen_toolbox` with `{colors.persimmon-cta}`; `workshopHomeButton` pairs hand-painted `ui_home` with `{colors.persimmon-pale}` and `{colors.persimmon-cta}` ring.

### Chips
- **Style:** Unselected chips use `{colors.washi-paper}` with `{colors.cedar-border}` stroke; active filter chips use `{colors.rare-gold-fill}` with `{colors.rare-gold-ink}` text (`44 pt` hit height around a `34 pt` visual pill).

### Cards / Containers
- **Corner Style:** Continuous `15–18 pt` radius.
- **Background:** `{colors.washi-paper}` for standard cards, `{colors.polaroidPaper}` for unlocked diary Polaroids, `{colors.festive-paper}` for Christmas event cards.
- **Border:** `1 pt` `{colors.cedar-border}` (`65%` opacity)—never bright `#ffffff` outlines that glare in Dark Mode.

### Inputs / Fields
- **Style:** `{colors.straw-cream}` inset field (`14 pt` continuous radius) with `{colors.cedar-border}` stroke, live grapheme-safe counter (`0/10`), and explicit `Save` + `Restore Default` button pair.

### Navigation
- **Home HUD:** Live cat portrait medallion (`homeCatStatusPill`) with tap-to-switch + explicit `44×44 pt` `homeRenameCatButton` when two cats live at home, paired with `44 pt` coins capsule and `44×44 pt` settings gear.
- **Bottom Docks:** Symmetrical cedar-washi docks on both Home (Diary, Shop, Recessed Toy/Food Tray, Workshop Box) and Workshop (Diary, 4 Craft Generators, Home).
- **Sheets:** Native `NavigationStack` inline titles with `RoomTheme.coralDeep` trailing `Done`/`Close` actions.

### Polaroid & Craft Surfaces
- **Merge Mat (`6×7`):** Uses physical daylight linen tiles (`matTileLight`, `matTileAlt`, `matSelectedFill`, `matMergeFill`) inside `bg_workshop` across OS appearances, with `11 pt` circular level badges and full localized VoiceOver row/column/item/target announcements (`boardCell_0`..`boardCell_41`).

## Do's and Don'ts

### Do:
- **Do** use adaptive `RoomTheme` tokens (`paper`, `cream`, `warmIvory`, `recessedLinen`, `ink`, `secondary`, `coral`, `coralDeep`) so every screen works natively in both Light and Dark Mode.
- **Do** enforce a `44×44 pt` minimum tappable area (`.frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())`) on icon buttons, close buttons, wishlist hearts, and filter chips.
- **Do** route all typography through `RoomTheme.font(_:weight:relativeTo:maxScale:)` so Dynamic Type scales smoothly without ever dropping below `11 pt`.
- **Do** guide new players in plain cat-care language (`去工作台做件小玩具或热猫饭带回家吧`) and keep `homeWorkshopButton` highlighted across all Workshop tutorial steps (`.gather`, `.merge`, `.bringHome`).

### Don't:
- **Don't** use `.ultraThinMaterial` over painted rooms or hardcode `Color.white` backgrounds behind adaptive `RoomTheme.ink` text.
- **Don't** use `radius: 0` hard block shadows or stack three nested bordered containers inside a dock.
- **Don't** hide primary features like cat renaming behind undocumented long-press-only gestures when two cats are present.
- **Don't** attach coins, energy, items, or gameplay rewards to any share, postcard export, or room visit interaction.
