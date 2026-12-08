import XCTest
import SwiftUI
import UIKit
@testable import CatLife
@testable import CatGameCore

/// Executable policy tests replacing prose rules previously duplicated across
/// AGENTS.md, DESIGN.md, PRODUCT.md, and .impeccable/design.json.
@MainActor
final class RepoPolicyTests: XCTestCase {
    private func resolvedRGB(_ color: Color, style: UIUserInterfaceStyle) -> (CGFloat, CGFloat, CGFloat) {
        let traits = UITraitCollection(userInterfaceStyle: style)
        let uiColor = UIColor(color).resolvedColor(with: traits)
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        XCTAssertTrue(uiColor.getRed(&r, green: &g, blue: &b, alpha: &a))
        return (r, g, b)
    }

    private func relativeLuminance(_ rgb: (CGFloat, CGFloat, CGFloat)) -> Double {
        func linear(_ component: CGFloat) -> Double {
            let v = Double(component)
            return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(rgb.0) + 0.7152 * linear(rgb.1) + 0.0722 * linear(rgb.2)
    }

    private func contrastRatio(fg: Color, bg: Color, style: UIUserInterfaceStyle) -> Double {
        let l1 = relativeLuminance(resolvedRGB(fg, style: style))
        let l2 = relativeLuminance(resolvedRGB(bg, style: style))
        let lighter = max(l1, l2)
        let darker = min(l1, l2)
        return (lighter + 0.05) / (darker + 0.05)
    }

    func testRoomThemeContrastMeetsWCAGAAInLightAndDark() {
        let aaPairs: [(String, Color, Color, Double)] = [
            ("ink/paper", RoomTheme.ink, RoomTheme.paper, 4.5),
            ("ink/cream", RoomTheme.ink, RoomTheme.cream, 4.5),
            ("ink/warmIvory", RoomTheme.ink, RoomTheme.warmIvory, 4.5),
            ("ink/recessedLinen", RoomTheme.ink, RoomTheme.recessedLinen, 4.5),
            ("secondary/paper", RoomTheme.secondary, RoomTheme.paper, 4.5),
            ("secondary/cream", RoomTheme.secondary, RoomTheme.cream, 4.5),
            ("secondary/warmIvory", RoomTheme.secondary, RoomTheme.warmIvory, 4.5),
            ("secondary/recessedLinen", RoomTheme.secondary, RoomTheme.recessedLinen, 4.5),
            ("white/coral", .white, RoomTheme.coral, 4.5),
            ("white/mint", .white, RoomTheme.mint, 4.5),
            ("coralDeep/paper", RoomTheme.coralDeep, RoomTheme.paper, 4.5),
            ("coralDeep/cream", RoomTheme.coralDeep, RoomTheme.cream, 4.5),
            ("coralDeep/paleCoral", RoomTheme.coralDeep, RoomTheme.paleCoral, 4.5),
            ("darkMint/paper", RoomTheme.darkMint, RoomTheme.paper, 4.5),
            ("darkMint/cream", RoomTheme.darkMint, RoomTheme.cream, 4.5),
            ("darkMint/paleMint", RoomTheme.darkMint, RoomTheme.paleMint, 4.5),
            ("rareBadgeInk/rareBadgeFill", RoomTheme.rareBadgeInk, RoomTheme.rareBadgeFill, 6.0),
        ]

        for style in [UIUserInterfaceStyle.light, .dark] {
            let label = style == .dark ? "dark" : "light"
            for (name, fg, bg, minimum) in aaPairs {
                let ratio = contrastRatio(fg: fg, bg: bg, style: style)
                XCTAssertGreaterThanOrEqual(
                    ratio,
                    minimum,
                    "\(name) in \(label) mode contrast \(String(format: "%.2f", ratio)):1 fell below \(minimum):1"
                )
            }

            // Verify LiquidGlassLensIndicator's composited top/bottom shade over RoomTheme.coral keeps WCAG AA >= 4.5:1
            let isDark = style == .dark
            for alpha in [
                LiquidGlassLensIndicator.depthTopShadeOpacity(isDark: isDark),
                LiquidGlassLensIndicator.depthBottomShadeOpacity(isDark: isDark)
            ] {
                let uiBase = UIColor(RoomTheme.coral).resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
                var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
                uiBase.getRed(&r, green: &g, blue: &b, alpha: &a)
                let shaded = Color(red: Double(r) * (1 - alpha), green: Double(g) * (1 - alpha), blue: Double(b) * (1 - alpha))
                let ratio = contrastRatio(fg: .white, bg: shaded, style: style)
                XCTAssertGreaterThanOrEqual(
                    ratio,
                    4.5,
                    "LiquidGlassLensIndicator white/shaded-coral in \(label) mode fell below 4.5:1 (\(String(format: "%.2f", ratio)):1)"
                )
            }
        }
    }

    func testRoomThemeFontEnforcesElevenPointFloor() {
        XCTAssertEqual(RoomTheme.font(6, weight: .bold), RoomTheme.font(11, weight: .bold))
        XCTAssertEqual(RoomTheme.font(9.5, weight: .heavy), RoomTheme.font(11, weight: .heavy))
        XCTAssertEqual(RoomTheme.font(10.9, weight: .medium), RoomTheme.font(11, weight: .medium))
    }

    func testTrilingualFormatSpecifiersMatchAcrossAllLanguages() throws {
        let regex = try NSRegularExpression(
            pattern: #"%(?:(\d+)\$)?[-+#0]*(?:(\*)|\d+)?(?:\.(?:(\*)|\d+))?((?:hh|h|ll|l|q|L|z|t|j)?[@dDuUxXoOfeEgGcCsSpaAF])"#
        )

        func specs(in value: String) -> [String] {
            let cleaned = value.replacingOccurrences(of: "%%", with: "")
            let ns = cleaned as NSString
            let matches = regex.matches(in: cleaned, range: NSRange(location: 0, length: ns.length))
            guard !matches.isEmpty else { return [] }
            let hasPositional = matches.contains { $0.range(at: 1).location != NSNotFound }
            if !hasPositional {
                var out: [String] = []
                for match in matches {
                    if match.range(at: 2).location != NSNotFound { out.append("%d") }
                    if match.range(at: 3).location != NSNotFound { out.append("%d") }
                    out.append("%" + ns.substring(with: match.range(at: 4)))
                }
                return out
            }
            var slots: [Int: String] = [:]
            var seq = 1
            for match in matches {
                if match.range(at: 2).location != NSNotFound { slots[seq] = "%d"; seq += 1 }
                if match.range(at: 3).location != NSNotFound { slots[seq] = "%d"; seq += 1 }
                let conv = "%" + ns.substring(with: match.range(at: 4))
                let idx: Int
                if match.range(at: 1).location != NSNotFound,
                   let parsed = Int(ns.substring(with: match.range(at: 1))) {
                    guard parsed > 0 else { return ["INVALID_POS_\(parsed):\(conv)"] }
                    idx = parsed
                } else {
                    idx = seq
                    seq += 1
                }
                if let existing = slots[idx], existing != conv {
                    return ["CONFLICT_POS_\(idx):\(existing)!=\(conv)"]
                }
                slots[idx] = conv
            }
            let maxIdx = slots.keys.max() ?? 0
            return (1...maxIdx).map { slots[$0] ?? "MISSING" }
        }

        let zh = GameStrings.chinese
        let zht = GameStrings.traditionalChinese
        let en = GameStrings.english
        XCTAssertEqual(Set(zh.keys), Set(zht.keys))
        XCTAssertEqual(Set(zh.keys), Set(en.keys))

        for key in zh.keys.sorted() {
            let sZH = specs(in: zh[key] ?? "")
            let sZHT = specs(in: zht[key] ?? "")
            let sEN = specs(in: en[key] ?? "")
            XCTAssertEqual(sZH, sZHT, "Format specifiers diverged between zh-Hans and zh-Hant for \(key)")
            XCTAssertEqual(sZH, sEN, "Format specifiers diverged between zh-Hans and en for \(key)")
        }
    }

    func testShareContentGenerationNeverMutatesGameState() {
        let state = DiaryGameState.fresh(now: 1_764_600_000_000)
        let snapshot = state

        _ = DiaryShareContent.collagePhotoIDs(in: state)
        _ = DiaryShareContent.roomForFurnitureShare(.windowCushion, in: state)
        _ = DiaryShareContent.noteFirstPersonBody("今天小橘在你脚边睡着了。", language: .simplifiedChinese)
        _ = DiaryShareContent.noteShareTitle(noteBody: "在我脚边睡着了。", catName: "小橘", language: .simplifiedChinese)

        XCTAssertEqual(state, snapshot)
    }

    func testAppReleaseHistoryMatchesInfoPlistAndPreservesLegacyVersions() {
        XCTAssertEqual(AppRelease.history.first?.version, AppVersion.current.version)
        XCTAssertEqual(AppRelease.history.first?.build, AppVersion.current.buildNumber)

        for pair in zip(AppRelease.history, AppRelease.history.dropFirst()) {
            XCTAssertGreaterThan(pair.0.build, pair.1.build, "AppRelease.history must be strictly descending")
        }

        let byBuild = Dictionary(uniqueKeysWithValues: AppRelease.history.map { ($0.build, $0.version) })
        for legacyBuild in 10...13 {
            XCTAssertEqual(byBuild[legacyBuild], "0.1.0", "Legacy build \(legacyBuild) must remain 0.1.0")
        }

        for release in AppRelease.recent {
            for suffix in ["title", "body"] {
                let key = "release.\(release.build).\(suffix)"
                XCTAssertNotNil(GameStrings.chinese[key], "Missing zh-Hans release notes for \(key)")
                XCTAssertNotNil(GameStrings.traditionalChinese[key], "Missing zh-Hant release notes for \(key)")
                XCTAssertNotNil(GameStrings.english[key], "Missing en release notes for \(key)")
            }
        }
    }

    func testPrivacyPolicyURLPointsToTrackedPrivacyDoc() {
        XCTAssertEqual(
            PrivacySummaryView.policyURL.absoluteString,
            "https://github.com/xdgf558/cat-life-game-ios/blob/main/PRIVACY.md"
        )
    }

    func testLocalizationDictionariesAvoidMechanicalZHTAndSingularPluralBugs() throws {
        for (key, value) in GameStrings.traditionalChinese {
            XCTAssertFalse(value.contains("導出"), "ZHT key \(key) should use 匯出 instead of 導出")
            XCTAssertFalse(value.contains("保存"), "ZHT key \(key) should use 儲存 instead of 保存")
            XCTAssertFalse(value.contains("間房間"), "ZHT key \(key) has redundant classifier 間房間")
        }
        for (key, value) in GameStrings.chinese {
            XCTAssertFalse(value.contains("间房间"), "ZH key \(key) has redundant classifier 间房间")
        }
        let singularUnsafeDays = try NSRegularExpression(pattern: #"(?<!/\s)%d\s+Days\b"#)
        for (key, value) in GameStrings.english {
            let range = NSRange(location: 0, length: (value as NSString).length)
            XCTAssertNil(
                singularUnsafeDays.firstMatch(in: value, range: range),
                "EN key \(key) ('\(value)') reads '1 Days' on day 1; use singular-safe phrasing"
            )
        }
    }
}
