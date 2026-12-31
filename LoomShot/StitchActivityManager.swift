import Foundation
import ActivityKit

/// 灵动岛 / 锁屏实时活动。
@MainActor
final class StitchActivityManager {
    static let shared = StitchActivityManager()
    private var activity: Activity<LoomActivityAttributes>?

    func start(total: Int, message: String = "正在读取截图…") {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        if let old = activity {
            Task { await old.end(nil, dismissalPolicy: .immediate) }
            activity = nil
        }
        for a in Activity<LoomActivityAttributes>.activities {
            Task { await a.end(nil, dismissalPolicy: .immediate) }
        }
        let attrs = LoomActivityAttributes(sessionID: UUID().uuidString, startedAt: Date())
        let state = LoomActivityAttributes.ContentState(phase: "running", processed: 0, total: max(total, 1), message: message)
        do {
            let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(120))
            activity = try Activity.request(attributes: attrs, content: content, pushType: nil)
        } catch {
            activity = nil
        }
    }

    func update(processed: Int, total: Int, message: String) {
        guard let a = activity else { return }
        let state = LoomActivityAttributes.ContentState(phase: "running", processed: processed, total: max(total, 1), message: message)
        Task { await a.update(ActivityContent(state: state, staleDate: Date().addingTimeInterval(120))) }
    }

    func finish(phase: String, message: String, total: Int) {
        guard let a = activity else { return }
        let state = LoomActivityAttributes.ContentState(phase: phase, processed: total, total: max(total, 1), message: message)
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(30))
        Task {
            await a.end(content, dismissalPolicy: .after(Date().addingTimeInterval(6)))
        }
        activity = nil
    }
}
