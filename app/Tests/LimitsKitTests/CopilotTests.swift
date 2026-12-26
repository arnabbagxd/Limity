import Foundation
@testable import LimitsKit
import Testing

/// The answers have the shape GitHub gave on 25 December 2026, with the personal parts left out.
struct CopilotTests {
    private func answer(premium: String, chat: String, completions: String, reset: String = #""quota_reset_date_utc": "2027-01-01T00:00:00.000Z""#) -> String {
        #"{"copilot_plan": "individual", "quota_snapshots": {"premium_interactions": \#(premium), "chat": \#(chat), "completions": \#(completions)}, \#(reset)}"#
    }
    private func quota(_ percent: Double, of total: Int, unlimited: Bool = false, over: Int = 0) -> String {
        #"{"percent_remaining": \#(percent), "entitlement": \#(total), "unlimited": \#(unlimited), "overage_count": \#(over)}"#
    }
    private let january = Date(timeIntervalSince1970: 1_798_761_600)

    @Test func freePlan() throws {
        let reading = try Copilot.parse(answer(premium: quota(0, of: 0), chat: quota(80, of: 200), completions: quota(5, of: 2000)))
        // The one closest to running out comes first, because it becomes the main number.
        #expect(reading.windows.map(\.name) == ["Completions monthly", "Chat monthly"])
        #expect(reading.windows.map(\.remaining.share) == [0.05, 0.8])
        #expect(reading.windows.allSatisfy { $0.resetsAt == january })
    }

    @Test func paidPlan() throws {
        let endless = quota(100, of: 0, unlimited: true)
        let reading = try Copilot.parse(answer(premium: quota(42.5, of: 300), chat: endless, completions: endless,
                                               reset: #""quota_reset_date": "2027-01-01""#))
        #expect(reading.windows.map(\.name) == ["Monthly"] && reading.windows[0].remaining.share == 0.425)
        #expect(reading.windows[0].resetsAt == january)
        // Paid extra requests push the share below zero.
        let over = try Copilot.parse(answer(premium: quota(-12, of: 300, over: 36), chat: endless, completions: endless))
        #expect(over.windows[0].remaining.share == 0)
    }

    @Test func badAnswers() {
        #expect(throws: Failure.unavailable) { try Copilot.parse(#"{"copilot_plan": "none"}"#) }
        #expect(throws: Failure.invalid) { try Copilot.parse("not json") }
        #expect(throws: Failure.invalid) {
            try Copilot.parse(answer(premium: #"{"entitlement": 300, "unlimited": false}"#, chat: "null", completions: "null"))
        }
    }

    @Test func problems() {
        #expect(Copilot.problem("To get started with GitHub CLI, please run:  gh auth login") == .login)
        #expect(Copilot.problem("gh: Bad credentials (HTTP 401)") == .login)
        #expect(Copilot.problem("gh: Not Found (HTTP 404)") == .unavailable)
        #expect(Copilot.problem("error connecting to api.github.com") == nil)
    }

    @Test func aMonthIsALongLimit() throws {
        #expect(Window.period("Monthly") == 30 * 86400 && Window.period("Chat monthly") == 30 * 86400)
        #expect(!Window.brief("Monthly") && !Window.brief("Chat monthly"))
        let reading = try Copilot.parse(answer(premium: quota(0, of: 0), chat: quota(80, of: 200), completions: quota(5, of: 2000)))
        let line = try #require(Line.make(.copilot, reading.windows).first)
        #expect(line.main?.name == "Completions monthly" && line.others.map(\.name) == ["Chat monthly"])
    }

    /// Set COPILOT_LIVE to read the account that `gh` is signed in to on this Mac.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["COPILOT_LIVE"] != nil)) func live() async throws {
        let reading = try Copilot.parse(await Command.run("gh", Copilot.arguments))
        #expect(!reading.windows.isEmpty)
        for window in reading.windows { print("LIVE", window.name, window.remaining.share, window.resetsAt as Any) }
    }
}
