import Foundation

/// Pure content helpers for social sharing upgrades (v1.2.0 M2 / PR A).
/// Zero reward side effects and zero persistence changes.
public enum DiaryShareContent {
    public static func isRarePhoto(_ photo: PhotoDef) -> Bool {
        photo.isRare
    }

    public static func isRarePhoto(id: String) -> Bool {
        DiaryCatalog.photoDef(id)?.isRare == true
    }

    /// If `photoID` is a first-furniture photo (`photo_furn_*`), returns the corresponding `FurnitureID`.
    public static func firstFurnitureID(forPhotoID id: String) -> FurnitureID? {
        guard let def = DiaryCatalog.photoDef(id),
              case .firstFurniture(let furnitureID) = def.trigger else {
            return nil
        }
        return furnitureID
    }

    /// Resolves the room to showcase when sharing a furniture photo: its currently placed room, or its catalog default room if stored.
    public static func roomForFurnitureShare(_ furnitureID: FurnitureID, in state: DiaryGameState) -> RoomID {
        if let placed = state.home.layout.first(where: { $0.id == furnitureID }) {
            return placed.room
        }
        return DiaryCatalog.furnitureDef(furnitureID)?.room ?? .livingroom
    }

    /// Returns up to `limit` most recently collected core diary photo IDs (excluding extra, Treasure Album, and festival photos).
    public static func collagePhotoIDs(in state: DiaryGameState, limit: Int = 4) -> [String] {
        guard limit > 0 else { return [] }
        let coreIDs = Set(DiaryCatalog.photos.map(\.id))
        var seen: Set<String> = []
        var orderedCore: [String] = []
        for id in state.diary.photos where coreIDs.contains(id) {
            if seen.insert(id).inserted {
                orderedCore.append(id)
            }
        }
        return Array(orderedCore.suffix(limit))
    }

    /// Converts an unpersonalized second-person offline note body into first-person
    /// BEFORE any custom cat name is interpolated (so nicknames containing "你" or "You" are never altered).
    public static func noteFirstPersonBody(_ rawNote: String, language: GameLanguage) -> String {
        switch language {
        case .simplifiedChinese:
            var body = rawNote
                .replacingOccurrences(of: "你们", with: "我们")
                .replacingOccurrences(of: "你", with: "我")
                .replacingOccurrences(of: "您", with: "我")
                .replacingOccurrences(of: "决定今天不出远门", with: "决定不出远门")
            if body.hasPrefix("今天") {
                body.removeFirst(2)
            } else if body.hasPrefix("阿健托它带话：") {
                body = "帮阿健带话：" + body.dropFirst("阿健托它带话：".count)
            } else if body.hasPrefix("窗外路灯亮着，它窝在") {
                body = "窝在窗外路灯的" + body.dropFirst("窗外路灯亮着，它窝在".count)
            }
            return body

        case .traditionalChinese:
            var body = rawNote
                .replacingOccurrences(of: "你們", with: "我們")
                .replacingOccurrences(of: "妳們", with: "我們")
                .replacingOccurrences(of: "你", with: "我")
                .replacingOccurrences(of: "妳", with: "我")
                .replacingOccurrences(of: "您", with: "我")
                .replacingOccurrences(of: "決定今天不出遠門", with: "決定不出遠門")
            if body.hasPrefix("今天") {
                body.removeFirst(2)
            } else if body.hasPrefix("阿健托牠帶話：") {
                body = "幫阿健帶話：" + body.dropFirst("阿健托牠帶話：".count)
            } else if body.hasPrefix("阿健託牠帶話：") {
                body = "幫阿健帶話：" + body.dropFirst("阿健託牠帶話：".count)
            } else if body.hasPrefix("窗外路燈亮著，牠窩在") {
                body = "窩在窗外路燈的" + body.dropFirst("窗外路燈亮著，牠窩在".count)
            }
            return body

        case .english:
            return convertEnglishNoteBody(rawNote)
        }
    }

    /// Wraps an already-first-person note body with the localized first-person share prefix and cat name.
    public static func noteShareTitle(noteBody: String, catName: String, language: GameLanguage) -> String {
        switch language {
        case .simplifiedChinese, .traditionalChinese:
            return "我家\(catName)今天\(noteBody)"
        case .english:
            return "Today \(catName) \(noteBody)"
        }
    }

    private static let englishReplacements: [(pattern: NSRegularExpression, template: String)] = {
        let rules: [(String, String)] = [
            (#"\bwhile\s+you\s+were\b"#, "while I was"),
            (#"\byou\s+were\b"#, "I was"),
            (#"\byou\s+are\b"#, "I am"),
            (#"\byou['’]re\b"#, "I'm"),
            (#"\byou['’]ve\b"#, "I've"),
            (#"\byou['’]d\b"#, "I'd"),
            (#"\byou['’]ll\b"#, "I'll"),
            (#"\byourself\b"#, "myself"),
            (#"\byourselves\b"#, "ourselves"),
            (#"\byours\b"#, "mine"),
            (#"\byour\b"#, "my"),
            (
                #"\b(for|to|with|at|on|around|near|behind|beside|after|before|without|about|from|by|toward|towards|into|onto|upon|against|between|among|over|under)\s+you\b"#,
                "$1 me"
            ),
            (
                #"\b(saw|see|sees|seeing|heard|hear|hears|missed|miss|found|find|watched|watch|followed|follow|nudged|nudge|licked|lick|greeted|greet|woke|wake|called|call|poked|poke|tapped|tap|let|lets|made|make|help|helped|told|tell|ask|asked|gave|give|brought|bring|sent|send|left|leave|show|showed)\s+you\b"#,
                "$1 me"
            ),
            (#"\byou\b"#, "I"),
        ]
        return rules.compactMap { pattern, template in
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
                return nil
            }
            return (regex, template)
        }
    }()

    private static func convertEnglishNoteBody(_ rawNote: String) -> String {
        var body = rawNote.trimmingCharacters(in: .whitespacesAndNewlines)
        if body.hasPrefix("Ken sent word:") {
            body = "brought word from Ken:" + body.dropFirst("Ken sent word:".count)
        } else if body.hasPrefix("No mischief today—") {
            body = "caused no mischief—" + body.dropFirst("No mischief today—".count)
        } else if body.hasPrefix("No mischief today -") {
            body = "caused no mischief -" + body.dropFirst("No mischief today -".count)
        }

        for rule in englishReplacements {
            let range = NSRange(body.startIndex..<body.endIndex, in: body)
            body = rule.pattern.stringByReplacingMatches(in: body, options: [], range: range, withTemplate: rule.template)
        }

        return lowercaseLeadingVerbIfAppropriate(body)
    }

    private static func lowercaseLeadingVerbIfAppropriate(_ text: String) -> String {
        guard let first = text.first, first.isASCII, first.isUppercase else { return text }
        // Keep standalone first-person pronoun "I" / "I'm" / "I've" / "I'd" / "I'll" and proper nouns uppercase.
        if text == "I" || text.hasPrefix("I ") || text.hasPrefix("I'") || text.hasPrefix("I’") {
            return text
        }
        for noun in ["Marmalade", "Snowball", "Grandma", "Ken"] {
            if text.hasPrefix(noun) { return text }
        }
        return first.lowercased() + text.dropFirst()
    }
}
