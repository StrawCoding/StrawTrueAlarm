#if canImport(AlarmKit)
import AppIntents
import Foundation

@available(iOS 26.1, *)
struct RestoreSkippedAlarmIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "恢復鬧鐘週期"
    static var openAppWhenRun: Bool = false

    @Parameter(title: "鬧鐘識別碼") var ownerID: String
    @Parameter(title: "略過識別碼") var tokenID: String

    init() {}
    init(owner: UUID, token: UUID) {
        self.ownerID = owner.uuidString
        self.tokenID = token.uuidString
    }

    func perform() async throws -> some IntentResult {
        if let owner = UUID(uuidString: ownerID), let token = UUID(uuidString: tokenID) {
            await AppModel.shared.restoreSkippedAlarm(owner, token: token)
        }
        return .result()
    }
}
#endif
