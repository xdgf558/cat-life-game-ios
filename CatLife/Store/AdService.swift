import Foundation
import CatGameCore

/// Platform abstraction for rewarded video ads (mirrors WeChat `IAdPlayer`).
/// Release uses `AdMobRewardedAdService`; unit tests and mock-ad runs use `MockRewardedAdService`.
@MainActor
protocol RewardedAdService: AnyObject {
    var privacyOptionsRequired: Bool { get }
    var onPrivacyOptionsRequirementChanged: ((Bool) -> Void)? { get set }
    func startIfNeeded()
    func isReady(slot: AdSlot) -> Bool
    func play(slot: AdSlot, onRewardEarned: (@MainActor () -> Void)?) async -> AdPlayResult
    func presentPrivacyOptionsForm() async -> Bool
}

extension RewardedAdService {
    var privacyOptionsRequired: Bool { false }
    var onPrivacyOptionsRequirementChanged: ((Bool) -> Void)? {
        get { nil }
        set {}
    }
    func startIfNeeded() {}
    func play(slot: AdSlot) async -> AdPlayResult {
        await play(slot: slot, onRewardEarned: nil)
    }
    func presentPrivacyOptionsForm() async -> Bool { false }
}

/// No-op ad service used when ads are explicitly disabled (e.g. unit tests or misconfigured builds).
@MainActor
final class DisabledRewardedAdService: RewardedAdService {
    func isReady(slot: AdSlot) -> Bool { false }
    func play(slot: AdSlot, onRewardEarned: (@MainActor () -> Void)?) async -> AdPlayResult { .failed }
}

#if DEBUG
/// Interactive mock player for local development & automated tests.
@MainActor
final class MockRewardedAdService: RewardedAdService {
    var readySlots: Set<AdSlot> = Set(AdSlot.allCases)
    /// When set (e.g. in unit tests), immediately resolves with this outcome.
    /// When nil, suspends until the in-app mock player overlay resolves via `complete(with:)`.
    var immediateOutcome: AdPlayResult?
    var onRequestPlayback: ((AdSlot) -> Void)?
    var mockPrivacyOptionsRequired: Bool = false {
        didSet {
            if oldValue != mockPrivacyOptionsRequired {
                onPrivacyOptionsRequirementChanged?(mockPrivacyOptionsRequired)
            }
        }
    }
    var privacyOptionsFormResult: Bool = true
    var privacyOptionsRequired: Bool { mockPrivacyOptionsRequired }
    var onPrivacyOptionsRequirementChanged: ((Bool) -> Void)?
    private var continuation: CheckedContinuation<AdPlayResult, Never>?
    private var pendingRewardHandler: (@MainActor () -> Void)?

    init(immediateOutcome: AdPlayResult? = nil) {
        self.immediateOutcome = immediateOutcome
    }

    func isReady(slot: AdSlot) -> Bool {
        readySlots.contains(slot)
    }

    func play(slot: AdSlot, onRewardEarned: (@MainActor () -> Void)?) async -> AdPlayResult {
        guard isReady(slot: slot) else { return .failed }
        if let outcome = immediateOutcome {
            if outcome == .ended {
                onRewardEarned?()
            }
            return outcome
        }
        pendingRewardHandler = onRewardEarned
        onRequestPlayback?(slot)
        return await withCheckedContinuation { cont in
            continuation = cont
        }
    }

    /// Simulates Google AdMob's `userDidEarnRewardHandler` firing BEFORE full-screen ad dismissal.
    func triggerRewardEarned() {
        let handler = pendingRewardHandler
        pendingRewardHandler = nil
        handler?()
    }

    func presentPrivacyOptionsForm() async -> Bool {
        guard mockPrivacyOptionsRequired else { return false }
        return privacyOptionsFormResult
    }

    func complete(with result: AdPlayResult) {
        if result == .ended {
            triggerRewardEarned()
        } else {
            pendingRewardHandler = nil
        }
        let cont = continuation
        continuation = nil
        cont?.resume(returning: result)
    }
}
#endif
