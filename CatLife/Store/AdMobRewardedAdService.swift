import Foundation
import UIKit
import AppTrackingTransparency
import CatGameCore
import GoogleMobileAds
import UserMessagingPlatform

/// Pure, testable cache & privacy-generation state machine for preloaded rewarded ads.
/// Ensures that changing UMP privacy options invalidates BOTH already-cached ads AND any
/// in-flight `RewardedAd.load` requests started under the previous privacy generation.
struct AdSlotCacheState<Ad> {
    struct Entry {
        let ad: Ad
        let loadedAt: Date
    }

    private(set) var privacyGeneration: Int = 0
    private(set) var loadingSlots: Set<AdSlot> = []
    private var entries: [AdSlot: Entry] = [:]

    func hasValidAd(for slot: AdSlot, now: Date, ttl: TimeInterval) -> Bool {
        guard let entry = entries[slot] else { return false }
        return now.timeIntervalSince(entry.loadedAt) < ttl
    }

    mutating func evictIfExpired(slot: AdSlot, now: Date, ttl: TimeInterval) {
        if let entry = entries[slot], now.timeIntervalSince(entry.loadedAt) >= ttl {
            entries.removeValue(forKey: slot)
        }
    }

    mutating func takeValidAd(for slot: AdSlot, now: Date, ttl: TimeInterval) -> Entry? {
        guard let entry = entries.removeValue(forKey: slot) else { return nil }
        guard now.timeIntervalSince(entry.loadedAt) < ttl else { return nil }
        return entry
    }

    mutating func restore(_ entry: Entry, for slot: AdSlot, generation: Int) {
        guard generation == privacyGeneration, entries[slot] == nil else { return }
        entries[slot] = entry
    }

    /// Starts loading `slot` if neither cached nor already loading in the current privacy generation.
    /// Returns the captured `privacyGeneration` token for this load request, or `nil` if skipped.
    mutating func beginLoad(for slot: AdSlot) -> Int? {
        guard entries[slot] == nil, !loadingSlots.contains(slot) else { return nil }
        loadingSlots.insert(slot)
        return privacyGeneration
    }

    /// Accepts a completed load ONLY if `requestGeneration` still matches `privacyGeneration` and `canRequestAds` is true.
    /// Stale-generation completions are discarded without disturbing newer loads or cache entries.
    @discardableResult
    mutating func finishLoad(
        slot: AdSlot,
        requestGeneration: Int,
        ad: Ad,
        loadedAt: Date,
        canRequestAds: Bool
    ) -> Bool {
        guard requestGeneration == privacyGeneration else { return false }
        loadingSlots.remove(slot)
        guard canRequestAds else { return false }
        entries[slot] = Entry(ad: ad, loadedAt: loadedAt)
        return true
    }

    /// Records a failed load ONLY if `requestGeneration` still matches `privacyGeneration`.
    /// Returns `true` when the caller should schedule a backoff retry for the current generation.
    @discardableResult
    mutating func failLoad(slot: AdSlot, requestGeneration: Int) -> Bool {
        guard requestGeneration == privacyGeneration else { return false }
        loadingSlots.remove(slot)
        return true
    }

    /// Bumps the privacy generation, discarding all cached ads and orphaning any in-flight load requests
    /// so fresh requests under the updated privacy choice can start immediately.
    mutating func invalidateForPrivacyChange() {
        privacyGeneration &+= 1
        loadingSlots.removeAll()
        entries.removeAll()
    }

    mutating func clearCachedAds() {
        entries.removeAll()
    }
}

/// Production Google AdMob rewarded video adapter with UMP consent & G-rated ad filtering.
///
/// Lifecycle:
/// 1. `startIfNeeded()` runs Google UMP consent check (`ConsentInformation` + `ConsentForm`) with
///    automatic backoff retry when offline and foreground probe retry when players tap an ad entry.
/// 2. Once `ConsentInformation.shared.canRequestAds` is true, configures `maxAdContentRating = .general`
///    and disables SDK coarse location collection, starts `MobileAds.shared`, and preloads rewarded slots.
/// 3. `play(slot:onRewardEarned:)` invokes `onRewardEarned` immediately when Google signals reward
///    completion (so rewards persist to disk even if the app exits before ad dismissal), while resolving
///    the `async` return value only after full-screen dismissal to restore UI/audio cleanly.
@MainActor
final class AdMobRewardedAdService: NSObject, RewardedAdService, FullScreenContentDelegate {
    private struct ActivePlayback {
        let slot: AdSlot
        let ad: RewardedAd
        var earnedReward: Bool
        var onRewardEarned: (@MainActor () -> Void)?
        var continuation: CheckedContinuation<AdPlayResult, Never>?
    }

    static let retryDelaysSeconds: [UInt64] = [5, 15, 45, 120]
    static let consentRetryDelaysSeconds: [UInt64] = [10, 30, 60, 120]
    static let consentProbeMinInterval: TimeInterval = 10
    /// AdMob rewarded ads expire ~60 minutes after load; proactively refresh after 50 minutes.
    static let adExpirationInterval: TimeInterval = 50 * 60

    static func isCachedAdExpired(loadedAt: Date, now: Date = Date()) -> Bool {
        now.timeIntervalSince(loadedAt) >= adExpirationInterval
    }

    static func consentRetryDelay(forAttempt attempt: Int) -> UInt64 {
        let idx = max(0, min(attempt, consentRetryDelaysSeconds.count - 1))
        return consentRetryDelaysSeconds[idx]
    }

    static func shouldRetryConsentOnProbe(
        lastAttemptAt: Date?,
        now: Date = Date(),
        minInterval: TimeInterval = consentProbeMinInterval
    ) -> Bool {
        guard let lastAttemptAt else { return true }
        return now.timeIntervalSince(lastAttemptAt) >= minInterval
    }

    static func hasTrackingUsageDescription(in infoDictionary: [String: Any]?) -> Bool {
        guard let raw = infoDictionary?["NSUserTrackingUsageDescription"] as? String else {
            return false
        }
        return !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func shouldRequestTrackingAuthorization(
        status: ATTrackingManager.AuthorizationStatus,
        applicationState: UIApplication.State,
        hasUsageDescription: Bool
    ) -> Bool {
        status == .notDetermined && applicationState == .active && hasUsageDescription
    }

    let configuration: AdMobConfiguration
    private(set) var privacyOptionsRequired: Bool = false
    var onPrivacyOptionsRequirementChanged: ((Bool) -> Void)?

    private var consentFlowInFlight = false
    private var consentRetryAttempts = 0
    private var consentRetryTask: Task<Void, Never>?
    private var lastConsentAttemptAt: Date?
    private var mobileAdsStarted = false
    private var mobileAdsStarting = false
    private var cacheState = AdSlotCacheState<RewardedAd>()
    private var retryAttempts: [AdSlot: Int] = [:]
    private var retryTasks: [AdSlot: Task<Void, Never>] = [:]
    private var activePlayback: ActivePlayback?

    init(configuration: AdMobConfiguration = .current) {
        self.configuration = configuration
        super.init()
    }

    func startIfNeeded() {
        guard configuration.isConfigured else { return }
        if mobileAdsStarted {
            if ConsentInformation.shared.canRequestAds {
                resetBackoffAndPreloadMissing()
            } else {
                invalidateForPrivacyChange()
            }
            return
        }
        consentRetryTask?.cancel()
        consentRetryTask = nil
        consentRetryAttempts = 0
        startConsentFlowIfIdle()
    }

    func isReady(slot: AdSlot) -> Bool {
        guard configuration.unitID(for: slot) != nil else { return false }
        guard activePlayback == nil else { return false }

        if !mobileAdsStarted {
            // If initial startup failed while offline, retry consent/SDK init on player demand (rate-limited).
            if configuration.isConfigured,
               !consentFlowInFlight,
               Self.shouldRetryConsentOnProbe(lastAttemptAt: lastConsentAttemptAt) {
                consentRetryTask?.cancel()
                consentRetryTask = nil
                startConsentFlowIfIdle()
            }
            return false
        }

        guard ConsentInformation.shared.canRequestAds else {
            return false
        }
        let now = Date()
        cacheState.evictIfExpired(slot: slot, now: now, ttl: Self.adExpirationInterval)
        if cacheState.hasValidAd(for: slot, now: now, ttl: Self.adExpirationInterval) {
            return true
        }
        if !cacheState.loadingSlots.contains(slot), retryTasks[slot] == nil {
            preload(slot: slot)
        }
        return false
    }

    func play(slot: AdSlot, onRewardEarned: (@MainActor () -> Void)? = nil) async -> AdPlayResult {
        let generationAtStart = cacheState.privacyGeneration
        guard activePlayback == nil,
              mobileAdsStarted,
              ConsentInformation.shared.canRequestAds,
              let cached = cacheState.takeValidAd(for: slot, now: Date(), ttl: Self.adExpirationInterval) else {
            preload(slot: slot)
            return .failed
        }
        let ad = cached.ad
        guard let presenter = Self.topViewController() else {
            // Re-cache if UI temporarily had no active presenter window and privacy generation hasn't changed.
            cacheState.restore(cached, for: slot, generation: generationAtStart)
            return .failed
        }
        do {
            try ad.canPresent(from: presenter)
        } catch {
            preload(slot: slot)
            return .failed
        }

        ad.fullScreenContentDelegate = self
        return await withCheckedContinuation { continuation in
            activePlayback = ActivePlayback(
                slot: slot,
                ad: ad,
                earnedReward: false,
                onRewardEarned: onRewardEarned,
                continuation: continuation
            )
            ad.present(from: presenter) { [weak self] in
                guard let self, var current = self.activePlayback, !current.earnedReward else { return }
                current.earnedReward = true
                let rewardHandler = current.onRewardEarned
                current.onRewardEarned = nil
                self.activePlayback = current
                rewardHandler?()
            }
        }
    }

    func presentPrivacyOptionsForm() async -> Bool {
        guard configuration.isConfigured, privacyOptionsRequired else { return false }
        guard let presenter = Self.topViewController() else { return false }
        do {
            try await ConsentForm.presentPrivacyOptionsForm(from: presenter)
            refreshPrivacyOptionsStatus()
            // Invalidate BOTH cached ads and any in-flight loads started under the prior privacy choice.
            invalidateForPrivacyChange()
            if ConsentInformation.shared.canRequestAds {
                if await requestTrackingAuthorizationIfNeeded() {
                    await startMobileAdsIfNeeded()
                    if mobileAdsStarted {
                        resetBackoffAndPreloadMissing()
                    }
                }
            }
            return true
        } catch {
            refreshPrivacyOptionsStatus()
            return false
        }
    }

    // MARK: - FullScreenContentDelegate

    func ad(_ ad: FullScreenPresentingAd, didFailToPresentFullScreenContentWithError error: Error) {
        finishActivePlayback(matching: ad, result: .failed)
    }

    func adDidDismissFullScreenContent(_ ad: FullScreenPresentingAd) {
        let earned = activePlayback?.earnedReward ?? false
        finishActivePlayback(matching: ad, result: earned ? .ended : .closed)
    }

    // MARK: - Consent & SDK Bootstrap

    private func startConsentFlowIfIdle() {
        guard configuration.isConfigured, !mobileAdsStarted, !consentFlowInFlight else { return }
        consentFlowInFlight = true
        lastConsentAttemptAt = Date()
        Task { @MainActor [weak self] in
            await self?.runConsentAndStartFlow()
        }
    }

    private func runConsentAndStartFlow() async {
        defer { consentFlowInFlight = false }

        let parameters = RequestParameters()
        parameters.isTaggedForUnderAgeOfConsent = false

        var consentUpdateSucceeded = false
        do {
            try await ConsentInformation.shared.requestConsentInfoUpdate(with: parameters)
            if let presenter = Self.topViewController() {
                try await ConsentForm.loadAndPresentIfRequired(from: presenter)
            } else {
                try await ConsentForm.loadAndPresentIfRequired(from: nil)
            }
            consentUpdateSucceeded = true
        } catch {
            // Offline or unconfigured UMP messages fall through to Google's persisted `canRequestAds` check below.
        }

        refreshPrivacyOptionsStatus()

        if ConsentInformation.shared.canRequestAds {
            consentRetryAttempts = 0
            consentRetryTask?.cancel()
            consentRetryTask = nil
            if await requestTrackingAuthorizationIfNeeded() {
                await startMobileAdsIfNeeded()
            }
        } else if !consentUpdateSucceeded {
            scheduleConsentRetry()
        }
    }

    /// Requests native iOS App Tracking Transparency (ATT) permission once after UMP consent finishes
    /// and before starting Google Mobile Ads. Returns `true` when tracking authorization is resolved
    /// (or unavailable/not configured) and SDK startup may proceed; returns `false` if the app is not
    /// currently `.active` so ATT can be presented cleanly on the next foreground activation.
    private func requestTrackingAuthorizationIfNeeded() async -> Bool {
        guard Self.hasTrackingUsageDescription(in: Bundle.main.infoDictionary) else {
            return true
        }
        guard ATTrackingManager.trackingAuthorizationStatus == .notDetermined else {
            return true
        }
        // Allow any just-dismissed cover transition or UMP modal to settle before presenting the system ATT alert.
        try? await Task.sleep(for: .milliseconds(250))
        var attempts = 0
        while UIApplication.shared.applicationState == .inactive && attempts < 10 {
            try? await Task.sleep(for: .milliseconds(100))
            attempts += 1
        }
        guard Self.shouldRequestTrackingAuthorization(
            status: ATTrackingManager.trackingAuthorizationStatus,
            applicationState: UIApplication.shared.applicationState,
            hasUsageDescription: true
        ) else {
            return ATTrackingManager.trackingAuthorizationStatus != .notDetermined
        }
        let finalStatus = await ATTrackingManager.requestTrackingAuthorization()
        return finalStatus != .notDetermined
    }

    private func scheduleConsentRetry() {
        guard configuration.isConfigured, !mobileAdsStarted else { return }
        let delaySeconds = Self.consentRetryDelay(forAttempt: consentRetryAttempts)
        consentRetryAttempts += 1

        consentRetryTask?.cancel()
        consentRetryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delaySeconds))
            guard let self, !Task.isCancelled else { return }
            self.consentRetryTask = nil
            self.startConsentFlowIfIdle()
        }
    }

    private func refreshPrivacyOptionsStatus() {
        let required = ConsentInformation.shared.privacyOptionsRequirementStatus == .required
        if required != privacyOptionsRequired {
            privacyOptionsRequired = required
            onPrivacyOptionsRequirementChanged?(required)
        }
    }

    private func startMobileAdsIfNeeded() async {
        guard !mobileAdsStarted, !mobileAdsStarting else { return }
        mobileAdsStarting = true
        defer { mobileAdsStarting = false }

        let requestConfig = MobileAds.shared.requestConfiguration
        requestConfig.maxAdContentRating = .general
        requestConfig.coarseLocationCollectionEnabled = false
        requestConfig.publisherPrivacyPersonalizationState = .default

        // Use the completion-handler overload so non-Sendable InitializationStatus never crosses
        // actor isolation under Swift 6.1 (Xcode 16.4 / iOS 18.5 SDK on CI).
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            MobileAds.shared.start { _ in
                continuation.resume()
            }
        }
        mobileAdsStarted = true
        resetBackoffAndPreloadMissing()
    }

    // MARK: - Preloading & Backoff

    private func cancelSlotRetries() {
        for task in retryTasks.values {
            task.cancel()
        }
        retryTasks.removeAll()
        retryAttempts.removeAll()
    }

    private func invalidateForPrivacyChange() {
        cacheState.invalidateForPrivacyChange()
        cancelSlotRetries()
    }

    private func resetBackoffAndPreloadMissing() {
        guard ConsentInformation.shared.canRequestAds else {
            invalidateForPrivacyChange()
            return
        }
        let now = Date()
        for slot in AdSlot.allCases {
            retryTasks[slot]?.cancel()
            retryTasks[slot] = nil
            retryAttempts[slot] = 0
            cacheState.evictIfExpired(slot: slot, now: now, ttl: Self.adExpirationInterval)
            preload(slot: slot)
        }
    }

    private func preload(slot: AdSlot) {
        guard mobileAdsStarted,
              ConsentInformation.shared.canRequestAds,
              let unitID = configuration.unitID(for: slot),
              let requestGeneration = cacheState.beginLoad(for: slot) else {
            return
        }
        retryTasks[slot]?.cancel()
        retryTasks[slot] = nil

        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let ad = try await RewardedAd.load(with: unitID, request: Request())
                let accepted = self.cacheState.finishLoad(
                    slot: slot,
                    requestGeneration: requestGeneration,
                    ad: ad,
                    loadedAt: Date(),
                    canRequestAds: ConsentInformation.shared.canRequestAds
                )
                if accepted {
                    self.retryAttempts[slot] = 0
                }
            } catch {
                if self.cacheState.failLoad(slot: slot, requestGeneration: requestGeneration) {
                    self.scheduleRetry(for: slot, generation: requestGeneration)
                }
            }
        }
    }

    private func scheduleRetry(for slot: AdSlot, generation: Int) {
        guard mobileAdsStarted,
              generation == cacheState.privacyGeneration,
              ConsentInformation.shared.canRequestAds,
              !cacheState.hasValidAd(for: slot, now: Date(), ttl: Self.adExpirationInterval) else {
            return
        }
        let attempt = retryAttempts[slot] ?? 0
        let delayIndex = min(attempt, Self.retryDelaysSeconds.count - 1)
        let delaySeconds = Self.retryDelaysSeconds[delayIndex]
        retryAttempts[slot] = attempt + 1

        retryTasks[slot]?.cancel()
        retryTasks[slot] = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delaySeconds))
            guard let self, !Task.isCancelled, self.cacheState.privacyGeneration == generation else { return }
            self.retryTasks[slot] = nil
            self.preload(slot: slot)
        }
    }

    private func finishActivePlayback(matching ad: FullScreenPresentingAd, result: AdPlayResult) {
        guard let current = activePlayback, (current.ad as AnyObject) === (ad as AnyObject) else {
            return
        }
        activePlayback = nil
        current.ad.fullScreenContentDelegate = nil
        current.continuation?.resume(returning: result)
        preload(slot: current.slot)
    }

    // MARK: - Presenter Resolution

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let activeScene = scenes.first { $0.activationState == .foregroundActive }
            ?? scenes.first { $0.activationState == .foregroundInactive }
            ?? scenes.first
        let window = activeScene?.windows.first(where: \.isKeyWindow) ?? activeScene?.windows.first
        var top = window?.rootViewController
        while let presented = top?.presentedViewController, !presented.isBeingDismissed {
            top = presented
        }
        return top
    }
}
