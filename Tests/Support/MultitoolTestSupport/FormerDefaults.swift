// `FormerDefaults` — the former defaults of hosting that a test states when it
// keeps the behavior that it had before the host had to state them (Extras
// numbers-required, b87da43; the Router's `FormerDefaults` of its test support
// does the same for its tests).

import Foundation

/// The former defaults that a test states for a session when it keeps the behavior that it had before the host had
/// to state them.
///
/// Extras and the Router state no number of their own: each host states the settle period and the corrective retry
/// cap of a session (`MountSite`, `SessionConfiguration`) with its source. A test is a host, so it states both. A test
/// that ran on a former default states that default through this type, and the type names the source of each value.
public enum FormerDefaults {
    /// The settle period of a test that ran on the former default: 6 s.
    ///
    /// The source is the former Extras default `ToolMount.defaultInlineSettleGrace`, which Extras removed in
    /// numbers-required (b87da43).
    public static let inlineSettleGrace: TimeInterval = 6

    /// The corrective retry cap of a test that ran an `OperationTool` on the former default: 2.
    ///
    /// The source is the former default of the `retryCap:` parameter of the Extras `OperationTool` init, which Extras
    /// removed in numbers-required (b87da43).
    public static let operationToolRetryCap = 2
}
