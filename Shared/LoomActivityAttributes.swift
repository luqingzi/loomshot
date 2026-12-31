import Foundation
import ActivityKit

/// Live Activity 属性：应用与 Widget 扩展共用。
struct LoomActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// "running" | "done" | "failed"
        var phase: String
        var processed: Int
        var total: Int
        var message: String
    }

    var sessionID: String
    var startedAt: Date
}
