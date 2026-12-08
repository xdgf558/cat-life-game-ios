import Foundation
import Observation
import CatGameCore

@Observable
@MainActor
final class GameLocalization {
    static let shared = GameLocalization()
    var language: GameLanguage = .preferred(in: Locale.preferredLanguages)
    var customCatNames: [CatID: String] = [:]

    var cacheSignature: String {
        "\(language.rawValue)|\(customCatNames[.xiaoju] ?? "")|\(customCatNames[.xueqiu] ?? "")"
    }

    private init() {}
}

@MainActor
enum GameStrings {
    private static func activeDictionary() -> [String: String] {
        switch GameLocalization.shared.language {
        case .simplifiedChinese: chinese
        case .traditionalChinese: traditionalChinese
        case .english: english
        }
    }

    private static func hasKey(_ key: String) -> Bool {
        activeDictionary()[key] != nil || chinese[key] != nil
    }

    private static func rawText(_ key: String) -> String {
        let dictionary = activeDictionary()
        return dictionary[key] ?? chinese[key] ?? key
    }

    private static func shouldPersonalizeCatNames(for key: String) -> Bool {
        if key.hasPrefix("release.") || key.hasPrefix("app.") || key.hasPrefix("visitor.") {
            return false
        }
        return true
    }

    static func applyCustomCatNames(
        _ text: String,
        xiaoju: String?,
        xueqiu: String?,
        defaultXiaoju: String,
        defaultXueqiu: String,
        escapeFormatSpecifiers: Bool = false
    ) -> String {
        var pairs: [(needle: String, replacement: String)] = []
        if let xiaoju, !xiaoju.isEmpty, xiaoju != defaultXiaoju, !defaultXiaoju.isEmpty {
            let safe = escapeFormatSpecifiers ? xiaoju.replacingOccurrences(of: "%", with: "%%") : xiaoju
            pairs.append((defaultXiaoju, safe))
        }
        if let xueqiu, !xueqiu.isEmpty, xueqiu != defaultXueqiu, !defaultXueqiu.isEmpty {
            let safe = escapeFormatSpecifiers ? xueqiu.replacingOccurrences(of: "%", with: "%%") : xueqiu
            pairs.append((defaultXueqiu, safe))
        }
        guard !pairs.isEmpty else { return text }

        var result = ""
        result.reserveCapacity(text.count)
        var cursor = text.startIndex
        while cursor < text.endIndex {
            var earliestRange: Range<String.Index>?
            var earliestReplacement: String?
            for pair in pairs {
                guard let range = text.range(of: pair.needle, range: cursor..<text.endIndex) else { continue }
                if let best = earliestRange {
                    if range.lowerBound < best.lowerBound
                        || (range.lowerBound == best.lowerBound && pair.needle.count > text[best].count) {
                        earliestRange = range
                        earliestReplacement = pair.replacement
                    }
                } else {
                    earliestRange = range
                    earliestReplacement = pair.replacement
                }
            }
            guard let match = earliestRange, let replacement = earliestReplacement else {
                result.append(contentsOf: text[cursor...])
                break
            }
            result.append(contentsOf: text[cursor..<match.lowerBound])
            result.append(replacement)
            cursor = match.upperBound
        }
        return result
    }

    private static func personalizedText(_ key: String, escapeFormatSpecifiers: Bool) -> String {
        let raw = rawText(key)
        guard shouldPersonalizeCatNames(for: key), !GameLocalization.shared.customCatNames.isEmpty else {
            return raw
        }
        return applyCustomCatNames(
            raw,
            xiaoju: GameLocalization.shared.customCatNames[.xiaoju],
            xueqiu: GameLocalization.shared.customCatNames[.xueqiu],
            defaultXiaoju: defaultCatName(.xiaoju),
            defaultXueqiu: defaultCatName(.xueqiu),
            escapeFormatSpecifiers: escapeFormatSpecifiers
        )
    }

    static func text(_ key: String) -> String {
        personalizedText(key, escapeFormatSpecifiers: false)
    }

    static func format(_ key: String, _ values: CVarArg...) -> String {
        String(
            format: personalizedText(key, escapeFormatSpecifiers: true),
            locale: Locale(identifier: GameLocalization.shared.language.rawValue),
            arguments: values
        )
    }

    static func itemName(_ item: MergeItem) -> String {
        text("item.\(item.rawID)")
    }

    static func chainName(_ chain: MergeChain) -> String {
        text("chain.\(chain.rawValue)")
    }

    static func generatorName(_ chain: MergeChain) -> String {
        text("gen.\(chain.rawValue)")
    }

    static func furnitureName(_ id: FurnitureID) -> String {
        text("furn.\(id.rawValue)")
    }

    static func roomSkinName(_ id: RoomSkinID) -> String {
        text("skin.\(id.rawValue)")
    }

    static func defaultCatName(_ id: CatID) -> String {
        rawText("cat.\(id.rawValue)")
    }

    static func catName(_ id: CatID) -> String {
        GameLocalization.shared.customCatNames[id] ?? defaultCatName(id)
    }

    static func customerName(_ id: CustomerID) -> String {
        text("customer.\(id.rawValue)")
    }

    static func roomName(_ id: RoomID) -> String {
        text("room.\(id.rawValue)")
    }

    static func renoSlotName(_ slot: RenoSlot) -> String {
        text("reno.slot.\(slot.rawValue)")
    }

    static func renoStyleName(_ id: RenoStyleID) -> String {
        text("reno.style.\(id.rawValue).name")
    }

    static func renoStyleDesc(_ id: RenoStyleID) -> String {
        text("reno.style.\(id.rawValue).desc")
    }

    static func renoReaction(_ slot: RenoSlot) -> String {
        text("reno.reaction.\(slot.rawValue)")
    }

    static func photoTitle(_ id: String) -> String {
        text("photo.\(id).title")
    }

    static func photoCaption(_ id: String) -> String {
        text("photo.\(id).caption")
    }

    static func photoRevealSubtitle(_ id: String) -> String {
        if let album = DiaryCatalog.albumPhotoDef(id) {
            switch album.tier {
            case .dream: return text("diary.dreamRevealSubtitle")
            case .season: return text("diary.rareRevealSubtitle")
            case .cozy: return text("diary.albumRevealSubtitle")
            }
        }
        if DiaryShareContent.isRarePhoto(id: id) {
            return text("diary.rareRevealSubtitle")
        }
        if DiaryCatalog.isExtraPhoto(id) {
            return text("diary.extraRevealSubtitle")
        }
        if DiaryCatalog.isFestivalPhoto(id) {
            return text("diary.festivalRevealSubtitle")
        }
        if DiaryCatalog.renovationPhotos.contains(where: { $0.id == id }) {
            return text("diary.loftRevealSubtitle")
        }
        return text("diary.newPageSubtitle")
    }

    static func photoShareTitle(_ id: String) -> String {
        let title = photoTitle(id)
        if DiaryShareContent.isRarePhoto(id: id) {
            let cat = DiaryCatalog.photoDef(id)?.cat ?? .xiaoju
            return format("share.photoTitleRare", catName(cat), title)
        }
        if let album = DiaryCatalog.albumPhotoDef(id) {
            let tierTag = "\(album.tier.stars) \(albumTierName(album.tier))"
            return format("share.photoTitleAlbum", catName(.xiaoju), title, tierTag)
        }
        if let fest = DiaryCatalog.festivalPhotoDef(id) {
            return format("share.photoTitleFestival", catName(.xiaoju), title, festivalLimitedTag(fest.festival))
        }
        if let def = DiaryCatalog.photoDef(id) {
            if def.category == .duo {
                return format("share.photoTitleDuo", catName(.xueqiu), catName(.xiaoju), title)
            }
            return format("share.photoTitleNormal", catName(def.cat), title)
        }
        return format("share.photoTitleNormal", catName(.xiaoju), title)
    }

    static func defaultHomeShareTitle() -> String {
        text("share.homeDefaultTitle")
    }

    static func offlineNoteShareTitle(_ noteKey: String?) -> String {
        guard let noteKey, !noteKey.isEmpty, hasKey(noteKey) else {
            return defaultHomeShareTitle()
        }
        let lang = GameLocalization.shared.language
        // Convert 2nd-person -> 1st-person BEFORE personalizing cat names so nicknames containing "你" / "You" stay untouched.
        let firstPersonRaw = DiaryShareContent.noteFirstPersonBody(rawText(noteKey), language: lang)
        let personalizedBody = applyCustomCatNames(
            firstPersonRaw,
            xiaoju: GameLocalization.shared.customCatNames[.xiaoju],
            xueqiu: GameLocalization.shared.customCatNames[.xueqiu],
            defaultXiaoju: defaultCatName(.xiaoju),
            defaultXueqiu: defaultCatName(.xueqiu)
        )
        return DiaryShareContent.noteShareTitle(
            noteBody: personalizedBody,
            catName: catName(.xiaoju),
            language: lang
        )
    }

    static func albumPhotoHint(_ id: String) -> String {
        text("album.hint.\(id)")
    }

    static func albumTierName(_ tier: AlbumTier) -> String {
        text("album.tier.\(tier.rawValue)")
    }

    static func photoCategoryName(_ category: PhotoCategory) -> String {
        text("diary.cat.\(category.rawValue)")
    }

    static func treasureName(_ id: TreasureID) -> String {
        text("treasure.\(id.rawValue).name")
    }

    static func treasureFirst(_ id: TreasureID) -> String {
        text("treasure.\(id.rawValue).first")
    }

    static func treasureRepeat(_ id: TreasureID) -> String {
        text("treasure.\(id.rawValue).repeat")
    }

    static func outingSpotName(_ spot: OutingSpot) -> String {
        text("outing.spot.\(spot.rawValue)")
    }

    static func seasonName(_ season: Season) -> String {
        text("season.\(season.rawValue).name")
    }

    static func seasonMonths(_ season: Season) -> String {
        text("season.\(season.rawValue).months")
    }

    static func reportTitle(isDuo: Bool) -> String {
        text(isDuo ? "report.titleDuo" : "report.titleSolo")
    }

    static func reportStatLabel(_ stat: ReportStatKind) -> String {
        switch stat {
        case .orders: text("report.stat.orders")
        case .feeds: text("report.stat.feeds")
        case .outings: text("report.stat.outings")
        case .pets: text("report.stat.pets")
        case .topTreasure: text("report.stat.topTreasure")
        case .photos: text("report.stat.photos")
        }
    }

    static func reportStatValue(_ stat: ReportStatKind) -> String {
        switch stat {
        case .orders(let n): format("report.value.orders", n)
        case .feeds(let n): format("report.value.feeds", n)
        case .outings(let n): format("report.value.outings", n)
        case .pets(let n): format("report.value.pets", n)
        case .topTreasure(let id, let count): "\(treasureName(id)) ×\(count)"
        case .photos(let n): format("report.value.photos", n)
        }
    }

    static func reportClosing(_ closing: ReportClosingKind) -> String {
        text("report.closing.\(closing.rawValue)")
    }

    static func customerStoryText(customer: CustomerID, index: Int) -> String {
        text(String(format: "story.%@.%02d", customer.rawValue, index + 1))
    }

    static func weekendOrderLine(for customer: CustomerID) -> String {
        text("weekend.line.\(customer.rawValue)")
    }

    static func festivalName(_ id: FestivalID) -> String {
        text("festival.\(id.rawValue).name")
    }

    static func festivalShortName(_ id: FestivalID) -> String {
        text("festival.\(id.rawValue).shortName")
    }

    static func festivalBadge(_ id: FestivalID) -> String {
        text("festival.\(id.rawValue).badge")
    }

    static func festivalLimitedTag(_ id: FestivalID) -> String {
        text("festival.\(id.rawValue).limitedTag")
    }

    static func festivalCurrency(_ id: FestivalID) -> String {
        text("festival.\(id.rawValue).currency")
    }

    static func festivalOrderLine(_ id: FestivalID, customer: CustomerID) -> String {
        text("festival.\(id.rawValue).order.\(customer.rawValue)")
    }

    static func festivalStationTitle(_ id: FestivalID, step: Int) -> String {
        text("festival.\(id.rawValue).station.\(step).title")
    }

    static func festivalStationMessage(_ id: FestivalID, step: Int) -> String {
        text("festival.\(id.rawValue).station.\(step).message")
    }

    static func festivalRewardLabel(_ reward: FestivalReward, festival: FestivalID) -> String {
        switch reward {
        case .furniture(let id): furnitureName(id)
        case .treasure(let id): treasureName(id)
        case .photo(let id): format("festival.photoRewardFormat", photoTitle(id))
        case .card: text("festival.\(festival.rawValue).cardReward")
        }
    }

    static func festivalProgressLabel(
        festival: FestivalID,
        progress: FestivalProgress,
        station: FestivalStationDef
    ) -> String {
        let r = station.req
        var parts: [String] = []
        func add(_ label: String, have: Int, need: Int?) {
            if let need, need > 0 {
                parts.append("\(label) \(min(have, need))/\(need)")
            }
        }
        add(festivalCurrency(festival), have: progress.points, need: r.points)
        add(text("festival.req.pets"), have: progress.pets, need: r.pets)
        add(text("festival.req.feeds"), have: progress.feeds, need: r.feeds)
        add(text("festival.req.interacts"), have: progress.interacts, need: r.interacts)
        add(text("festival.req.orders"), have: progress.orders, need: r.orders)
        return parts.joined(separator: " · ")
    }

    static func festivalCardBody(_ id: FestivalID, days: Int, isDuo: Bool) -> String {
        format(isDuo ? "festival.card.\(id.rawValue).duo" : "festival.card.\(id.rawValue).solo", days)
    }

    static func milestoneTitle(_ id: MilestoneID) -> String {
        text("milestone.\(id.rawValue).title")
    }

    static func milestoneCardTitle(_ id: MilestoneID) -> String {
        let key = "milestone.card.\(id.rawValue).title"
        return hasKey(key) ? text(key) : milestoneTitle(id)
    }

    static func milestoneShareTitle(_ id: MilestoneID) -> String {
        let key = "milestone.share.\(id.rawValue)"
        return hasKey(key) ? text(key) : milestoneTitle(id)
    }

    static func milestoneBody(_ id: MilestoneID) -> String {
        text("milestone.\(id.rawValue).body")
    }

    static func visitReplyMessage(_ index: Int) -> String {
        let clamped = min(DiaryVisit.replyMessageCount - 1, max(0, index))
        return text("visitor.reply.\(clamped)")
    }

    static func visitReplyShareTitle(messageIndex: Int) -> String {
        format("visitor.replyShareTitle", visitReplyMessage(messageIndex))
    }

    static func wishLabel(_ goal: WishGoal) -> String {
        switch goal {
        case .pet: text("wish.goal.pet")
        case .play(let item): format("wish.goal.play", itemName(item))
        case .feed(let item): format("wish.goal.feed", itemName(item))
        }
    }

    static func wishHint(_ goal: WishGoal, bonusXP: Int) -> String {
        switch goal {
        case .pet: format("wish.hint.pet", bonusXP)
        case .play(let item): format("wish.hint.play", itemName(item), bonusXP)
        case .feed(let item): format("wish.hint.feed", itemName(item), bonusXP)
        }
    }

    static func unlockDescription(_ rule: UnlockRule) -> String {
        switch rule.kind {
        case .chain(let chain): format("unlock.chain", generatorName(chain))
        case .room(let room): format("unlock.room", roomName(room))
        case .customer(let customer): format("unlock.customer", customerName(customer))
        }
    }

    static func comfortTierName(_ tierIndex: Int) -> String {
        let clamped = max(0, min(3, tierIndex))
        return text("comfort.tier.\(clamped)")
    }
}
