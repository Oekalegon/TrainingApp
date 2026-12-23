#if os(macOS)
import TrainingToolsMCP

extension ToolCall {
    /// The arguments on one line, in the order of their names, such as `from 2026-11-01 · to 2026-11-30`; empty without any.
    var argumentSummary: String {
        arguments.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: " · ")
    }

    /// Whether data went out, and how much.
    var outcomeSummary: String {
        succeeded ? "Sent \(resultBytes.formatted(.byteCount(style: .file)))" : "Failed, nothing sent"
    }
}
#endif
