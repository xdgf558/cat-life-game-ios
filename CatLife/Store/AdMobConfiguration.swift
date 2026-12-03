import Foundation
import CatGameCore

/// Google AdMob App ID & Rewarded Ad Unit ID resolution.
///
/// Defaults in `Info.plist` are pre-filled with Google's official iOS test IDs.
/// To switch to production ads before App Store submission, replace the three values in `CatLife/Info.plist`:
/// - `GADApplicationIdentifier` (`ca-app-pub-XXXXXXXXXXXXXXXX~XXXXXXXXXX`)
/// - `CatLifeAdMobMaterialUnitID` (`ca-app-pub-XXXXXXXXXXXXXXXX/XXXXXXXXXX`)
/// - `CatLifeAdMobWageUnitID` (`ca-app-pub-XXXXXXXXXXXXXXXX/XXXXXXXXXX`)
///
/// In `DEBUG` builds, rewarded ad unit IDs are always forced to Google's official iOS test unit ID so
/// local simulator/device runs never serve live production impressions.
struct AdMobConfiguration: Equatable, Sendable {
    static let officialTestAppID = "ca-app-pub-3940256099942544~1458002511"
    static let officialTestRewardedUnitID = "ca-app-pub-3940256099942544/1712485313"

    static let appIDInfoKey = "GADApplicationIdentifier"
    static let materialUnitIDInfoKey = "CatLifeAdMobMaterialUnitID"
    static let wageUnitIDInfoKey = "CatLifeAdMobWageUnitID"

    let appID: String?
    let materialUnitID: String?
    let wageUnitID: String?

    var isConfigured: Bool {
        appID != nil && (materialUnitID != nil || wageUnitID != nil)
    }

    var isUsingTestIDs: Bool {
        appID == Self.officialTestAppID
            || materialUnitID == Self.officialTestRewardedUnitID
            || wageUnitID == Self.officialTestRewardedUnitID
    }

    func unitID(for slot: AdSlot) -> String? {
        switch slot {
        case .material: return materialUnitID
        case .wage: return wageUnitID
        }
    }

    static var current: AdMobConfiguration {
        #if DEBUG
        let debugBuild = true
        #else
        let debugBuild = false
        #endif
        return resolve(infoDictionary: Bundle.main.infoDictionary, isDebugBuild: debugBuild)
    }

    static func resolve(
        infoDictionary: [String: Any]?,
        isDebugBuild: Bool
    ) -> AdMobConfiguration {
        let rawAppID = (infoDictionary?[appIDInfoKey] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let validAppID = rawAppID.flatMap { isValidAppID($0) ? $0 : nil }

        guard let appID = validAppID else {
            return AdMobConfiguration(appID: nil, materialUnitID: nil, wageUnitID: nil)
        }

        if isDebugBuild {
            return AdMobConfiguration(
                appID: appID,
                materialUnitID: officialTestRewardedUnitID,
                wageUnitID: officialTestRewardedUnitID
            )
        }

        let material = normalizedValidUnitID(infoDictionary?[materialUnitIDInfoKey] as? String)
        let wage = normalizedValidUnitID(infoDictionary?[wageUnitIDInfoKey] as? String)
        return AdMobConfiguration(appID: appID, materialUnitID: material, wageUnitID: wage)
    }

    static func isValidAppID(_ value: String) -> Bool {
        matchesAdMobIdentifier(value, separator: "~")
    }

    static func isValidUnitID(_ value: String) -> Bool {
        matchesAdMobIdentifier(value, separator: "/")
    }

    private static func normalizedValidUnitID(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              isValidUnitID(trimmed) else {
            return nil
        }
        return trimmed
    }

    private static func matchesAdMobIdentifier(_ value: String, separator: Character) -> Bool {
        let prefix = "ca-app-pub-"
        guard value.hasPrefix(prefix) else { return false }
        let suffix = value.dropFirst(prefix.count)
        let parts = suffix.split(separator: separator, omittingEmptySubsequences: false)
        guard parts.count == 2,
              !parts[0].isEmpty,
              !parts[1].isEmpty else {
            return false
        }
        return parts[0].allSatisfy(\.isASCII) && parts[0].allSatisfy(\.isNumber)
            && parts[1].allSatisfy(\.isASCII) && parts[1].allSatisfy(\.isNumber)
    }
}
