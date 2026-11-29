import Foundation
import CatGameCore

/// Platform abstraction for rewarded video ads (mirrors WeChat `IAdPlayer`).
/// M1 uses `MockRewardedAdService`; M3 swaps in Google AdMob without changing Core or Store.
@MainActor
protocol RewardedAdService: AnyObject {
    func isReady(slot: AdSlot) -> Bool
    func play(slot: AdSlot) async -> AdPlayResult
}

/// No-op ad service used in ad-free Release builds until a real ad SDK adapter is integrated.
@MainActor
final class DisabledRewardedAdService: RewardedAdService {
    func isReady(slot: AdSlot) -> Bool { false }
    func play(slot: AdSlot) async -> AdPlayResult { .failed }
}

#if DEBUG
/// Interactive mock player for local development & automated tests.
/// shortcut: Replace with GoogleMobileAds SDK adapter once AdMob unit IDs are provisioned.
@MainActor
final class MockRewardedAdService: RewardedAdService {
    var readySlots: Set<AdSlot> = Set(AdSlot.allCases)
    /// When set (e.g. in unit tests), immediately resolves with this outcome.
    /// When nil, suspends until the in-app mock player overlay resolves via `complete(with:)`.
    var immediateOutcome: AdPlayResult?
    var onRequestPlayback: ((AdSlot) -> Void)?
    private var continuation: CheckedContinuation<AdPlayResult, Never>?

    init(immediateOutcome: AdPlayResult? = nil) {
        self.immediateOutcome = immediateOutcome
    }

    func isReady(slot: AdSlot) -> Bool {
        readySlots.contains(slot)
    }

    func play(slot: AdSlot) async -> AdPlayResult {
        guard isReady(slot: slot) else { return .failed }
        if let outcome = immediateOutcome { return outcome }
        onRequestPlayback?(slot)
        return await withCheckedContinuation { cont in
            continuation = cont
        }
    }

    func complete(with result: AdPlayResult) {
        let cont = continuation
        continuation = nil
        cont?.resume(returning: result)
    }
}
#endif
