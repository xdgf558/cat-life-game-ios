#!/usr/bin/env python3
"""Unit tests for scripts/check_repo_rules.py covering every enforced rule."""
from __future__ import annotations

import plistlib
from pathlib import Path
import subprocess
import tempfile
import unittest

import check_repo_rules


def build_minimal_valid_repo(root: Path) -> None:
    (root / "CatGameCore" / "Sources" / "CatGameCore").mkdir(parents=True)
    (root / "CatLife" / "Views").mkdir(parents=True)
    (root / "CatLife" / "Localization").mkdir(parents=True)
    (root / "CatLife" / "Store").mkdir(parents=True)

    (root / "CatGameCore" / "Sources" / "CatGameCore" / "Core.swift").write_text(
        "import Foundation\npublic struct CoreModel {}\n", encoding="utf-8"
    )
    (root / "CatGameCore" / "Sources" / "CatGameCore" / "DiaryShareContent.swift").write_text(
        "import Foundation\npublic enum DiaryShareContent {\n    public static func title(in state: Int) -> String { \"ok\" }\n}\n",
        encoding="utf-8",
    )
    (root / "CatLife" / "Views" / "CoverView.swift").write_text(
        'import SwiftUI\nlet url = "https://github.com/xdgf558/cat-life-game-ios/blob/main/PRIVACY.md"\n',
        encoding="utf-8",
    )
    (root / "CatLife" / "Views" / "CardView.swift").write_text(
        "import SwiftUI\nstruct CardView: View {\n    var body: some View {\n        let _ = ImageRenderer(content: Text(\"x\").environment(\\.colorScheme, .light))\n        return Text(\"x\").font(RoomTheme.font(12)).shadow(color: .black, radius: 4, y: 2)\n    }\n}\n",
        encoding="utf-8",
    )
    (root / "CatLife" / "Views" / "AppRelease.swift").write_text(
        """import Foundation
struct AppRelease {
    static let history: [AppRelease] = [
        .init(build: 75, version: "1.1.0", date: "2026-12-03", isPublicRelease: true),
        .init(build: 13, version: "0.1.0", date: "2026-11-01"),
        .init(build: 12, version: "0.1.0", date: "2026-11-01"),
        .init(build: 11, version: "0.1.0", date: "2026-11-01"),
        .init(build: 10, version: "0.1.0", date: "2026-10-31")
    ]
}
""",
        encoding="utf-8",
    )
    (root / "CatLife" / "Store" / "Store.swift").write_text(
        "#if DEBUG\nlet m = MockRewardedAdService()\n#endif\n", encoding="utf-8"
    )
    strings = 'let dict = [\n    "greeting": "Hi %@ (%d)",\n    "release.75.title": "Title",\n    "release.75.body": "Body"\n]\n'
    for name in ("GameStrings+ZH.swift", "GameStrings+ZHT.swift", "GameStrings+EN.swift"):
        (root / "CatLife" / "Localization" / name).write_text(strings, encoding="utf-8")
    with (root / "CatLife" / "Info.plist").open("wb") as fh:
        plistlib.dump({"CFBundleShortVersionString": "1.1.0", "CFBundleVersion": "75"}, fh)
    (root / "PRIVACY.md").write_text("# Privacy\n", encoding="utf-8")


class RepoRulesTests(unittest.TestCase):
    def test_valid_fixture_passes_all_rules(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            build_minimal_valid_repo(root)
            self.assertEqual(check_repo_rules.run_all_checks(root), [])

    def test_catches_non_foundation_core_import(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            build_minimal_valid_repo(root)
            (root / "CatGameCore" / "Sources" / "CatGameCore" / "Bad.swift").write_text("import SwiftUI\n", encoding="utf-8")
            rules = {v.rule for v in check_repo_rules.run_all_checks(root)}
            self.assertIn("core-foundation-only", rules)

    def test_catches_view_io_and_network_apis(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            build_minimal_valid_repo(root)
            (root / "CatLife" / "Views" / "BadView.swift").write_text(
                "let _ = DiarySaveRepository()\nlet _ = URLSession.shared\n", encoding="utf-8"
            )
            rules = {v.rule for v in check_repo_rules.run_all_checks(root)}
            self.assertIn("views-no-persistence-io", rules)
            self.assertIn("offline-no-network", rules)

    def test_catches_unguarded_debug_hooks(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            build_minimal_valid_repo(root)
            (root / "CatLife" / "Store" / "Bad.swift").write_text("let s = MockRewardedAdService()\n", encoding="utf-8")
            rules = {v.rule for v in check_repo_rules.run_all_checks(root)}
            self.assertIn("debug-only-test-hooks", rules)

    def test_catches_release_reachable_debug_disjunctions_and_negations(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            build_minimal_valid_repo(root)
            (root / "CatLife" / "Store" / "BadOr.swift").write_text(
                "#if DEBUG || os(iOS)\nlet s = MockRewardedAdService()\n#endif\n",
                encoding="utf-8",
            )
            (root / "CatLife" / "Store" / "BadNegatedAnd.swift").write_text(
                "#if !(os(iOS) && DEBUG && os(macOS))\nlet s = MockRewardedAdService()\n#endif\n",
                encoding="utf-8",
            )
            (root / "CatLife" / "Store" / "BadNegatedDebug.swift").write_text(
                "#if !DEBUG\nlet s = MockRewardedAdService()\n#endif\n",
                encoding="utf-8",
            )
            (root / "CatLife" / "Store" / "GoodAnd.swift").write_text(
                "#if DEBUG && (os(iOS) || os(macOS))\nlet ok = MockRewardedAdService()\n#endif\n",
                encoding="utf-8",
            )
            violations = [v for v in check_repo_rules.run_all_checks(root) if v.rule == "debug-only-test-hooks"]
            self.assertEqual(
                sorted(v.path for v in violations),
                [
                    "CatLife/Store/BadNegatedAnd.swift",
                    "CatLife/Store/BadNegatedDebug.swift",
                    "CatLife/Store/BadOr.swift",
                ],
            )

    def test_catches_else_elseif_endif_with_leading_comments_code_and_fake_directives(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            build_minimal_valid_repo(root)
            # Valid Swift forms where `#else` / `#elseif` / `#endif` does not start at column 0:
            (root / "CatLife" / "Store" / "BadBlockCommentElse.swift").write_text(
                "#if DEBUG\nlet a = 1\n/* release */ #else\nlet s = MockRewardedAdService()\n#endif\n",
                encoding="utf-8",
            )
            (root / "CatLife" / "Store" / "BadMultilineCommentElse.swift").write_text(
                "#if DEBUG\n/* nested /* block */\ncomment */ #else\nlet s = MockRewardedAdService()\n#endif\n",
                encoding="utf-8",
            )
            (root / "CatLife" / "Store" / "BadSameLineCodeElse.swift").write_text(
                '#if DEBUG\nlet url = "https://example.com"; #else\nlet s = MockRewardedAdService()\n#endif\n',
                encoding="utf-8",
            )
            (root / "CatLife" / "Store" / "BadNoSemiCodeElse.swift").write_text(
                "#if DEBUG\nlet a = 1 #else\nlet s = MockRewardedAdService()\n#endif\n",
                encoding="utf-8",
            )
            (root / "CatLife" / "Store" / "BadBomElse.swift").write_text(
                "#if DEBUG\nlet a = 1\n\ufeff#else\nlet s = MockRewardedAdService()\n#endif\n",
                encoding="utf-8",
            )
            (root / "CatLife" / "Store" / "BadSameLineElseIf.swift").write_text(
                "#if DEBUG\nlet a = 1; #elseif os(iOS)\nlet s = MockRewardedAdService()\n#endif\n",
                encoding="utf-8",
            )
            (root / "CatLife" / "Store" / "BadSameLineEndIf.swift").write_text(
                "#if DEBUG\nlet a = 1; #endif\nlet s = MockRewardedAdService()\n",
                encoding="utf-8",
            )
            (root / "CatLife" / "Store" / "BadCodeBeforeIf.swift").write_text(
                "let s = MockRewardedAdService(); #if DEBUG\nlet ok = 1\n#endif\n",
                encoding="utf-8",
            )
            (root / "CatLife" / "Store" / "BadCommentedIf.swift").write_text(
                "/*\n#if DEBUG\n*/\nlet s = MockRewardedAdService()\n",
                encoding="utf-8",
            )
            (root / "CatLife" / "Store" / "BadStringIf.swift").write_text(
                'let doc = """\n#if DEBUG\n"""\nlet s = MockRewardedAdService()\n',
                encoding="utf-8",
            )
            (root / "CatLife" / "Store" / "BadElseWithCommentedIf.swift").write_text(
                "#if DEBUG\nlet a = 1\n#else // #if DEBUG\nlet s = MockRewardedAdService()\n#endif\n",
                encoding="utf-8",
            )
            (root / "CatLife" / "Store" / "BadNestedOuterElse.swift").write_text(
                "#if DEBUG\n#if os(iOS)\nlet ok1 = MockRewardedAdService()\n#else\nlet ok2 = MockRewardedAdService()\n#endif\n#else\nlet bad = MockRewardedAdService()\n#endif\n",
                encoding="utf-8",
            )
            # Regex literals containing `/*` or `#if DEBUG` must NOT swallow subsequent code:
            (root / "CatLife" / "Store" / "BadAfterBareRegexSlashStar.swift").write_text(
                "let r = /foo\\/*bar/\nlet s = MockRewardedAdService()\n",
                encoding="utf-8",
            )
            (root / "CatLife" / "Store" / "BadAfterExtendedRegexSlashStar.swift").write_text(
                "let r = #/foo/*bar/#\nlet s = MockRewardedAdService()\n",
                encoding="utf-8",
            )
            (root / "CatLife" / "Store" / "BadAfterMultilineRegex.swift").write_text(
                "let r = #/\n  foo/*bar\n  #if DEBUG\n/#\nlet s = MockRewardedAdService()\n",
                encoding="utf-8",
            )
            (root / "CatLife" / "Store" / "BadBareRegexQuoteBeforeElse.swift").write_text(
                '#if DEBUG\nlet r = /a"b/; #else\nlet s = MockRewardedAdService()\n#endif\n',
                encoding="utf-8",
            )
            # Valid DEBUG-only code that must NOT false-positive:
            (root / "CatLife" / "Store" / "GoodStringElseAndInlineComment.swift").write_text(
                '#if /* comment */ DEBUG\nlet label = "#else"\nlet raw = #"#endif"#\nlet ok = MockRewardedAdService()\n#endif\n',
                encoding="utf-8",
            )
            (root / "CatLife" / "Store" / "GoodNotDebugElse.swift").write_text(
                "#if !DEBUG\nlet prod = 1\n#else\nlet ok = MockRewardedAdService()\n#endif\n",
                encoding="utf-8",
            )
            (root / "CatLife" / "Store" / "GoodElseIfNotDebugElse.swift").write_text(
                "#if DEBUG\nlet a = 1\n#elseif !DEBUG\nlet prod = 2\n#else\nlet ok = MockRewardedAdService()\n#endif\n",
                encoding="utf-8",
            )
            violations = [v for v in check_repo_rules.run_all_checks(root) if v.rule == "debug-only-test-hooks"]
            self.assertEqual(
                sorted(v.path for v in violations),
                [
                    "CatLife/Store/BadAfterBareRegexSlashStar.swift",
                    "CatLife/Store/BadAfterExtendedRegexSlashStar.swift",
                    "CatLife/Store/BadAfterMultilineRegex.swift",
                    "CatLife/Store/BadBareRegexQuoteBeforeElse.swift",
                    "CatLife/Store/BadBlockCommentElse.swift",
                    "CatLife/Store/BadBomElse.swift",
                    "CatLife/Store/BadCodeBeforeIf.swift",
                    "CatLife/Store/BadCommentedIf.swift",
                    "CatLife/Store/BadElseWithCommentedIf.swift",
                    "CatLife/Store/BadMultilineCommentElse.swift",
                    "CatLife/Store/BadNestedOuterElse.swift",
                    "CatLife/Store/BadNoSemiCodeElse.swift",
                    "CatLife/Store/BadSameLineCodeElse.swift",
                    "CatLife/Store/BadSameLineElseIf.swift",
                    "CatLife/Store/BadSameLineEndIf.swift",
                    "CatLife/Store/BadStringIf.swift",
                ],
            )

    def test_catches_trilingual_format_and_key_mismatch(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            build_minimal_valid_repo(root)
            (root / "CatLife" / "Localization" / "GameStrings+EN.swift").write_text(
                'let dict = [\n    "greeting": "Hi %@",\n    "release.75.title": "Title",\n    "release.75.body": "Body"\n]\n', encoding="utf-8"
            )
            rules = {v.rule for v in check_repo_rules.run_all_checks(root)}
            self.assertIn("trilingual-parity", rules)

    def test_positional_format_specifiers_allow_reorder_and_catch_type_swap(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            build_minimal_valid_repo(root)
            # Valid reorder: arg 1 is %@, arg 2 is %d
            (root / "CatLife" / "Localization" / "GameStrings+EN.swift").write_text(
                'let dict = [\n    "greeting": "(%2$d) Hi %1$@",\n    "release.75.title": "Title",\n    "release.75.body": "Body"\n]\n',
                encoding="utf-8",
            )
            self.assertEqual(check_repo_rules.run_all_checks(root), [])

            # Invalid type swap: arg 1 becomes %d, arg 2 becomes %@
            (root / "CatLife" / "Localization" / "GameStrings+EN.swift").write_text(
                'let dict = [\n    "greeting": "(%1$d) Hi %2$@",\n    "release.75.title": "Title",\n    "release.75.body": "Body"\n]\n',
                encoding="utf-8",
            )
            rules = {v.rule for v in check_repo_rules.run_all_checks(root)}
            self.assertIn("trilingual-parity", rules)

            # Width/precision modifiers (`%02d`, `%.1f`) must be parsed, not skipped
            (root / "CatLife" / "Localization" / "GameStrings+EN.swift").write_text(
                'let dict = [\n    "greeting": "Hi %@ (%02d)",\n    "release.75.title": "Title",\n    "release.75.body": "Body"\n]\n',
                encoding="utf-8",
            )
            self.assertEqual(check_repo_rules.run_all_checks(root), [])

            (root / "CatLife" / "Localization" / "GameStrings+EN.swift").write_text(
                'let dict = [\n    "greeting": "Hi %@ (%.1f)",\n    "release.75.title": "Title",\n    "release.75.body": "Body"\n]\n',
                encoding="utf-8",
            )
            rules = {v.rule for v in check_repo_rules.run_all_checks(root)}
            self.assertIn("trilingual-parity", rules)

    def test_catches_design_violations(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            build_minimal_valid_repo(root)
            (root / "CatLife" / "Views" / "BadDesign.swift").write_text(
                """import SwiftUI
struct BadDesign: View {
    var body: some View {
        let _ = ImageRenderer(content: Text("a"))
        return Text("a")
            .background(.ultraThinMaterial)
            .shadow(color: .black, radius: 0, y: 2)
            .font(RoomTheme.font(9))
            .background(RoomTheme.rareBadgeFill).foregroundStyle(.white)
    }
}
""",
                encoding="utf-8",
            )
            rules = {v.rule for v in check_repo_rules.run_all_checks(root)}
            self.assertTrue(
                {
                    "design-no-system-blur",
                    "design-diffuse-shadows",
                    "design-11pt-floor",
                    "design-gold-takes-espresso",
                    "design-daylight-keepsake-export",
                }.issubset(rules)
            )

    def test_catches_share_reward_mutation_and_version_drift(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            build_minimal_valid_repo(root)
            (root / "CatGameCore" / "Sources" / "CatGameCore" / "DiaryShareContent.swift").write_text(
                "func share(state: inout DiaryGameState) { state.coins += 10 }\n", encoding="utf-8"
            )
            with (root / "CatLife" / "Info.plist").open("wb") as fh:
                plistlib.dump({"CFBundleShortVersionString": "1.2.0", "CFBundleVersion": "76"}, fh)
            (root / "PRIVACY.md").unlink()
            rules = {v.rule for v in check_repo_rules.run_all_checks(root)}
            self.assertIn("share-zero-reward-immutability", rules)
            self.assertIn("version-release-sync", rules)
            self.assertIn("privacy-url-target", rules)

    def test_catches_personal_path_and_udid_leaks_including_qa_docs(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            build_minimal_valid_repo(root)
            (root / "CatLife" / "Store" / "Leak.swift").write_text('let p = "/Users/alice/secret"\n', encoding="utf-8")
            (root / "QA").mkdir()
            (root / "QA" / "device-report.md").write_text(
                "Device: 00008110-001234567890ABCD\nPath: /Users/bob/Desktop/build\n",
                encoding="utf-8",
            )
            violations = [v for v in check_repo_rules.run_all_checks(root) if v.rule == "repo-sanitization"]
            paths = {v.path for v in violations}
            self.assertEqual(paths, {"CatLife/Store/Leak.swift", "QA/device-report.md"})
            self.assertGreaterEqual(len(violations), 3)

    def test_sanitization_respects_gitignore_for_local_build_logs(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            build_minimal_valid_repo(root)
            subprocess.run(["git", "-C", str(root), "init", "-q"], check=True)
            (root / ".gitignore").write_text("*.log\nlocal_out/\n", encoding="utf-8")
            (root / "build.log").write_text("/Users/alice/local-cache\n00008110-001234567890ABCD\n", encoding="utf-8")
            (root / "local_out").mkdir()
            (root / "local_out" / "trace.txt").write_text("/Users/alice/trace\n", encoding="utf-8")
            self.assertEqual(check_repo_rules.run_all_checks(root), [])

            # Unignored QA report is still caught even before git add.
            (root / "QA").mkdir()
            (root / "QA" / "summary.md").write_text("/Users/alice/leaked-in-qa\n", encoding="utf-8")
            violations = [v for v in check_repo_rules.run_all_checks(root) if v.rule == "repo-sanitization"]
            self.assertEqual([v.path for v in violations], ["QA/summary.md"])

    def test_catches_ablation_derived_a11y_and_card_rules(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            build_minimal_valid_repo(root)
            (root / "CatLife" / "Views" / "RoomCardViews.swift").write_text(
                """import SwiftUI
struct BadSummaryCardView: View {
    let dayCount = 12
    var body: some View {
        VStack {
            Image(systemName: "house.fill")
            Text("\\(dayCount)")
            Button("Share") {}
        }
        .accessibilityElement(children: .combine)
        .environment(\\.colorScheme, .light)
        .background(RoomTheme.paper)
    }
}
""",
                encoding="utf-8",
            )
            rules = {v.rule for v in check_repo_rules.run_all_checks(root)}
            self.assertTrue(
                {
                    "a11y-container-swallows-button",
                    "a11y-decorative-symbols-hidden",
                    "design-monospaced-digit-counters",
                    "design-daylight-keepsake-export",
                }.issubset(rules)
            )

    def test_accepts_compliant_card_and_a11y_hygiene(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            build_minimal_valid_repo(root)
            (root / "CatLife" / "Views" / "RoomCardViews.swift").write_text(
                """import SwiftUI
struct GoodSummaryCardView: View {
    let dayCount = 12
    var body: some View {
        VStack {
            VStack {
                Image(systemName: "house.fill")
                    .accessibilityHidden(true)
                Text("\\(dayCount)")
                    .monospacedDigit()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Summary")
            Button("Share") {}
            Button {
                print("copy")
            } label: {
                HStack {
                    Image(systemName: "link")
                    Text("Copy Link")
                }
            }
        }
        .background(RoomTheme.paper)
        .environment(\\.colorScheme, .light)
    }
}
""",
                encoding="utf-8",
            )
            self.assertEqual(check_repo_rules.run_all_checks(root), [])

    def test_catches_non_idiomatic_localization_copy(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            build_minimal_valid_repo(root)
            (root / "CatLife" / "Localization" / "GameStrings+ZH.swift").write_text(
                'let dict = [\n    "greeting": "共 %d 间房间",\n    "release.75.title": "T",\n    "release.75.body": "B"\n]\n',
                encoding="utf-8",
            )
            (root / "CatLife" / "Localization" / "GameStrings+ZHT.swift").write_text(
                'let dict = [\n    "greeting": "保存並導出 %d 間房間",\n    "release.75.title": "T",\n    "release.75.body": "B"\n]\n',
                encoding="utf-8",
            )
            (root / "CatLife" / "Localization" / "GameStrings+EN.swift").write_text(
                'let dict = [\n    "greeting": "%d Days Together",\n    "release.75.title": "T",\n    "release.75.body": "B"\n]\n',
                encoding="utf-8",
            )
            violations = [v for v in check_repo_rules.run_all_checks(root) if v.rule == "localization-idiomatic-copy"]
            paths = {v.path for v in violations}
            self.assertEqual(
                paths,
                {
                    "CatLife/Localization/GameStrings+ZH.swift",
                    "CatLife/Localization/GameStrings+ZHT.swift",
                    "CatLife/Localization/GameStrings+EN.swift",
                },
            )
            self.assertGreaterEqual(len(violations), 5)

    def test_catches_public_views_and_raw_room_lookup(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            build_minimal_valid_repo(root)
            (root / "CatLife" / "Views" / "LeakedPublic.swift").write_text(
                """import SwiftUI
public struct LeakedPublicView: View {
    public init() {}
    public var body: some View {
        Text(GameStrings.t("room.\\(room.rawValue)"))
    }
}
""",
                encoding="utf-8",
            )
            rules = {v.rule for v in check_repo_rules.run_all_checks(root)}
            self.assertIn("views-no-public-modifier", rules)
            self.assertIn("views-use-gamestrings-helpers", rules)


if __name__ == "__main__":
    unittest.main()
