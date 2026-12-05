# Product & Visual Judgment (`Cat Diary · Marmalade`)

Domain principles not checked by `scripts/check_repo_rules.py` or `RepoPolicyTests.swift`:

## Product & Copy Tone
- **Warm diary voice**: Write in gentle, plain cat-care diary prose across `zh-Hans`, `zh-Hant`, and `en` (use idiomatic Traditional Chinese and singular-safe English). Avoid corporate/casino copy, urgency pressure, or fake social proof (never show fake player counts, rarity percentages, or leaderboards).
- **Zero-reward sharing & local-only UGC**: Social sharing, keepsake exports, and visit links exist purely for affection—never attach coins, energy, XP, or items. Custom cat names stay local on-device: serverless friend visit links (`VisitCard` / URL parameters) must never carry custom cat names, while player-initiated exported room keepsake images may display them.
- **Equal-prominence optional ads**: Rewarded ads stay strictly optional with clear opt-out (`No thanks`).
- **Save safety**: Preserve backward compatibility with older saves (`cats[.xueqiu]` is the canonical adoption source of truth); on corrupt data or save failure, never silently wipe progress or award uncommitted rewards.

## Visual Craft ("Sunlit Washi & Cedar Sketchbook")
- **Room leads, chrome recedes**: Hand-painted rooms and living cats own the screen; keep HUD bars and cards compact, calm, and aligned to canvas bounds on wide iPads.
- **Color semantics**: `RoomTheme.coral` (persimmon) is the sole general-purpose primary CTA fill; `RoomTheme.mint` (sage) is reserved exclusively for completed/deliverable/owned states.
- **Ergonomics**: Enforce `44×44 pt` minimum hit targets on interactive controls (`WarmButtonStyle`, `SoftPaperButtonStyle`, or explicit `minWidth/minHeight: 44`), provide concise VoiceOver summaries for composite cards, and avoid nesting three bordered boxes inside one dock.
