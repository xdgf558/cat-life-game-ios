# Product

<!-- impeccable:product-schema 1 -->

## Platform

ios

## Users

Everyday cat lovers and cozy casual players on iPhone and iPad—often playing one-handed during short daytime breaks or winding down in bed at night (frequently with iOS Dark Mode or larger Dynamic Type enabled). Their core job is checking in on their cats, crafting toys and meals in a calm workshop, decorating four small rooms, and collecting keepsake Polaroid memories without competitive pressure or timer stress.

## Product Purpose

《养猫日记本 · 小橘与雪球》 (*Cat Diary · Marmalade*) is an offline-first single-player cat companionship and merge-crafting diary game. Players gather and merge cloth, food, wood, and garden items in a hand-painted workshop to fulfill neighborhood commissions, bring handmade toys and warm meals home to Xiaoju and adopted stray Xueqiu, arrange seasonal room furniture, and fill a personal illustrated photo diary. Success means feeling genuine warmth when opening the diary each day—never obligation, grind, or manipulativedark patterns.

## Positioning

A fully local, zero-account, zero-IAP storybook cat diary where two cats live autonomously across four sunlit/rainy/nighttime watercolor rooms, remember shared days, bring back seasonal outing treasures, and leave illustrated Polaroids and first-person home notes that players share purely out of affection rather than reward incentives.

## Operating Context

- Native SwiftUI iOS / iPadOS app (`iOS 17.0+`, `Swift 6.0` strict concurrency) backed by deterministic pure-Swift `CatGameCore` state and atomic local JSON persistence (`DiarySaveRepository`).
- Two primary sibling scenes—**Home (`HomeView`)** and **Workshop (`WorkshopView`)**—connected as two sides of one daily routine, supported by focused modal sheets (**Diary**, **Furniture Shop**, **Order Detail**, **Entrance Basket**, **Festival Stamp Card**, **Settings**, **Cat Rename**) and celebratory Polaroid/story overlays.
- Trilingual support (`zh-Hans`, `zh-Hant`, `en`) switchable live in-app or following system locale.

## Capabilities and Constraints

- **No backend, account, login, or cloud save**: 100% of save data stays on device (`schemaVersion = 5` backward-compatible migrations).
- **Zero-reward social sharing & zero cross-device free-text UGC**: Sharing Polaroids, home notes, or future room visit links never grants coins, energy, items, XP, or unlocks; custom cat nicknames stay strictly local to the player's device and locally rendered images.
- **Fair optional rewarded ads**: Google AdMob rewarded video offers are strictly optional, frequency-capped, newbie-guarded, and equal-prominence (`Watch` vs `No thanks`).
- **Scene geometry**: Hand-painted `13:6` room and workshop illustrations (`bg_livingroom`, `bg_bedroom`, `bg_entrance`, `bg_balcony`, `bg_workshop`) with realtime `day` / `night` / `rain` lighting variants.

## Brand Commitments

- **Title & characters**: 《养猫日记本 · 小橘与雪球》 (*Cat Diary · Marmalade*); resident orange tabby **小橘 (Marmalade)** and white stray-turned-resident **雪球 (Snowball)**, customizable with local player nicknames.
- **Confirmed art assets**: Hand-painted watercolor room backgrounds, multi-stage cat sprites, 34 furniture pieces, merge items, Polaroid frames, and neighborhood customer portraits (`阿健`, `便利店奶奶`, `宠物店店员`).
- **Voice**: Warm, plainspoken, observant diary prose—never corporate, gamified-casino, or pushy.

## Evidence on Hand

- Hydrated runtime catalog of 301 verified visual and audio assets (`CatLife/Assets.xcassets`, `CatLife/Audio`), validated by `scripts/check_runtime_assets.py`.
- Deterministic core engine and save test suite (`CatGameCoreTests`), store integration suite (`CatLifeTests`), and XCUITest Simulator suite (`CatLifeUITests`).
- No fabricated player counts, rarity percentages, reviews, or server-side leaderboards may ever appear in UI copy.

## Product Principles

1. **The cat room leads; chrome recedes.** Hand-painted rooms and living cats own the screen; HUD and docks stay compact, calm, and cohesive rather than stacking competing floating widgets.
2. **Every action speaks plain diary language.** Guide new players in the language of caring for a cat—never internal level numbers, hidden gestures, or system jargon.
3. **First-class native iOS citizenship.** Honor safe areas, `44×44 pt` touch targets, Dynamic Type scaling (`11 pt` floor), VoiceOver across all interactive surfaces (including the 6×7 merge board), Reduce Motion, and both Light and Dark system appearances.
4. **Warmth without manipulation.** Celebrations, keepsakes, and optional ads stay gentle, unhurried, and respectful of player autonomy.

## Accessibility & Inclusion

- WCAG AA contrast (`≥4.5:1` for body/labels, `≥3:1` for large display text) across both **Sunlit Washi (Light)** and **Warm Cedar Lamp (Dark)** appearances.
- Dynamic Type scaling via `UIFontMetrics` with an `11 pt` minimum floor and layout-safe upper bounds on fixed HUD bars.
- Minimum `44×44 pt` hit targets on all interactive controls, full VoiceOver labels/hints across Home and the 42-cell Workshop board, and Reduce Motion alternatives for continuous animations.
