import Foundation
import CatGameCore

protocol GameSaveRepository: Sendable {
    var lastLoadDisposition: SaveLoadDisposition { get async }
    var lastSavedAt: Date? { get async }
    func loadExisting() async throws -> DiaryGameState?
    /// Loads without writing a recovered backup back to the primary file when `persistRecovery == false`.
    func loadExisting(persistRecovery: Bool) async throws -> DiaryGameState?
    func loadOrCreate(now: Date) async throws -> DiaryGameState
    func save(_ state: DiaryGameState, now: Date) async throws
}

extension GameSaveRepository {
    func loadExisting() async throws -> DiaryGameState? {
        try await loadOrCreate(now: Date())
    }

    func loadExisting(persistRecovery: Bool) async throws -> DiaryGameState? {
        try await loadExisting()
    }
}

extension DiarySaveRepository: GameSaveRepository {
    func loadExisting() async throws -> DiaryGameState? {
        try await loadExisting(persistRecovery: true)
    }

    func loadOrCreate(now: Date) async throws -> DiaryGameState {
        try await loadOrCreate(now: now, calendar: .current)
    }
}

struct SaveRetryState {
    private(set) var failures = 0
    private(set) var nextAttempt = Date.distantPast
    private(set) var hasReportedFailure = false
    static let maximumAutomaticAttempts = 3

    func permitsAutomaticAttempt(at date: Date) -> Bool {
        date >= nextAttempt
    }

    mutating func failed(at date: Date) -> Bool {
        failures = min(Self.maximumAutomaticAttempts, failures + 1)
        nextAttempt = date.addingTimeInterval(failures == 1 ? 2 : (failures == 2 ? 5 : 60))
        let shouldReport = !hasReportedFailure
        hasReportedFailure = true
        return shouldReport
    }

    mutating func succeeded() { self = Self() }
}
