// `DirectOnlyTool` — the mounted form of a tool that the host registered with `Builder.withDirectOnlyTool(_:)`.
//
// A session mounts its tools one time, and a registry that a refresher stages later is a new value. The direct
// tool of a noun is the instance of the host, so a swap leaves it. A direct-only tool is different: the host
// builds a new tool for each grant of a session surface, and it stages the registry that holds the new tool.
// This type is what makes the call reach it. The session mounts this tool, which holds the `RegistryHolder` of
// the mounted doors, and each member reads the tool of the current registry of the holder.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Synchronization

/// The failure of a call of a mounted direct-only tool whose tool the session does not offer as it was mounted.
struct DirectOnlyToolUnavailable: Error, Sendable, Equatable, CustomStringConvertible {
    /// The name of the tool.
    let name: String

    /// What the model and the log read.
    let description: String

    /// The current registry of the session has no direct-only tool of the name.
    ///
    /// - Parameter name: The name of the tool.
    /// - Returns: The failure.
    static func noLongerOffered(_ name: String) -> Self {
        Self(
            name: name,
            description: "The call of the tool \"\(name)\" did not run, because this session no longer offers "
                + "the tool. Use one of the tools that the session lists now.")
    }

    /// The current registry of the session has a direct-only tool of the name, and its type is not the type of the
    /// tool that the session mounted.
    ///
    /// - Parameters:
    ///   - name: The name of the tool.
    ///   - mounted: The type of the mounted tool.
    ///   - found: The type of the tool in the current registry.
    /// - Returns: The failure.
    static func replacedByAnotherType(_ name: String, mounted: Any.Type, found: Any.Type) -> Self {
        Self(
            name: name,
            description: "The call of the tool \"\(name)\" did not run, because the session replaced the tool with "
                + "a tool of the type \(found), and the session mounted the type \(mounted). A replacement must have "
                + "the type of the tool that it replaces. Stage a registry with a tool of the type \(mounted).")
    }
}

/// The instance that started each run of a mounted tool, by the completion token of the run.
///
/// A swap replaces the tool of the mount, and a run that the old instance started keeps its canceler and its
/// instruction in the old instance, so each ask for a token goes to the instance that was current when the host
/// first asked for that token, which is at the start of the run. The map grows by one entry for each run of the
/// session.
final class RunInstances<Instance: Sendable>: Sendable {
    /// The instance of each token.
    private let byToken = Mutex<[String: Instance]>([:])

    /// The instance that started the run `token`.
    ///
    /// - Parameters:
    ///   - token: The completion token of the run.
    ///   - current: The current instance, which starts the run when no instance has it.
    /// - Returns: The instance that the first ask for the token noted.
    func instance(forCompletionToken token: String, current: () -> Instance) -> Instance {
        byToken.withLock { runs in
            if let started = runs[token] { return started }
            let started = current()
            runs[token] = started
            return started
        }
    }
}

extension MultiTool {
    /// A direct-only tool as the session mounts it: the tool that the first registry gave, which answers the name
    /// and which the members fall back to, and each other member of which goes to the tool that the current
    /// registry of the holder gives under the same name.
    ///
    /// **What the model reads.** The name is the name of the mounted tool: a replacement is the same tool. The
    /// description, the schema and `includesSchemaInInstructions` are those of the current tool, so a session whose
    /// grant replaced the tool shows the model the replacement, and a session that no swap reached shows the first
    /// registration. The SDK makes the tool definitions of each request from the live tools, so the members read
    /// the holder at each request. The type of the arguments is ``Base/Arguments``, fixed for the mount, so the
    /// schema is the replacement's own and the type that decodes a call is not: a replacement must give a schema
    /// that describes ``Base/Arguments``, and a call that the type cannot decode fails with the error of the decode.
    ///
    /// **The recording and the cost.** The recording of a session keeps the old tool block until the host records a
    /// new one (`replaceTools(_:)` of the `RoutedSession` of the Router), and each swap that changes the text costs one
    /// full prefill of the history, as a change of the description of the `runCode` tool does.
    ///
    /// **When the session offers no tool to call.** There is no fallback to the mounted tool for a CALL.
    /// - When the current registry has no direct-only tool of the name, `call(arguments:)` and `perform(_:)`
    ///   throw ``DirectOnlyToolUnavailable``, whose text names the tool and says that the session no longer
    ///   offers it. The operation lookup answers with no operation (`operationDescriptors` is empty and
    ///   `operationDescriptor(for:)` is `nil`), so a gate that classifies the call fails closed.
    /// - When the replacement is not of type ``Base``, the call throws ``DirectOnlyToolUnavailable`` the same way,
    ///   and its text names both types. The staging of a registry cannot refuse it, because `RegistryStaging` does
    ///   not throw, so the call refuses it.
    ///
    /// **A run that a swap leaves.** A background run of the tool stays with the instance that started it: the
    /// first ask of the host for a completion token (`collectInstruction(forCompletionToken:describing:)` or
    /// `canceler(forCompletionToken:)`, at the start of the run) notes the current instance, and each later ask
    /// for that token goes to it. The members that are not of one run (`mount`, `timeout`, `runKind` and the
    /// like) go to the current tool, or to the mounted tool when the session offers none.
    ///
    /// The type conforms to each protocol that a host asks of a mounted tool, when ``Base`` does.
    struct DirectOnlyTool<Base: OperationDescribing>: OperationDescribing, SubmissionBoundaryTool {
        /// The arguments of ``Base``.
        typealias Arguments = Base.Arguments

        /// The output of ``Base``.
        typealias Output = Base.Output

        /// The tool of the first registry: it gives the name, and the members that are read for the session fall
        /// back to it when the session offers no tool of the name, or one of another type.
        let mounted: Base

        /// The holder of the mounted doors. Its current registry names the tool that a call reaches.
        let holder: RegistryHolder

        /// The instance that started each run of this mount.
        let runs = RunInstances<Base>()

        /// Mounts `tool` beside the doors that share `holder`.
        ///
        /// - Parameters:
        ///   - tool: The tool of the first registry.
        ///   - holder: The holder of the mounted doors.
        init(_ tool: Base, holder: RegistryHolder) {
            self.mounted = tool
            self.holder = holder
        }

        /// The tool that a call reaches now: the tool of the current registry of the holder under the name of the
        /// mounted tool.
        ///
        /// - Returns: The tool.
        /// - Throws: ``DirectOnlyToolUnavailable`` when the registry has no tool of the name, or has one of another
        ///   type.
        func current() throws -> Base {
            guard let found = holder.current.registry.directOnlyTool(named: mounted.name) else {
                throw DirectOnlyToolUnavailable.noLongerOffered(mounted.name)
            }
            guard let typed = found as? Base else {
                throw DirectOnlyToolUnavailable.replacedByAnotherType(
                    mounted.name, mounted: Base.self, found: type(of: found))
            }
            return typed
        }

        /// The tool for a member that is a setting of the mount, not of a call: the current tool, or the mounted
        /// tool when the session offers none.
        var settingsTool: Base { (try? current()) ?? mounted }

        /// The name of the mounted tool.
        var name: String { mounted.name }

        /// The description of the current tool, or a text that tells the model that the session does not offer the
        /// tool when the session has no tool of the name, or has one of another type: the model reads what it can use,
        /// and a call of the tool would fail.
        var description: String {
            guard let tool = try? current() else { return Self.notOfferedDescription(of: mounted.name) }
            return tool.description
        }

        /// What the model reads for a tool that the session does not offer.
        ///
        /// - Parameter name: The name of the tool.
        /// - Returns: The description.
        static func notOfferedDescription(of name: String) -> String {
            "The tool \"\(name)\" is not offered in this session. Do not call it."
        }

        /// The schema of the current tool.
        var parameters: GenerationSchema { settingsTool.parameters }

        /// Whether the schema of the current tool is in the instructions.
        var includesSchemaInInstructions: Bool { settingsTool.includesSchemaInInstructions }

        /// Runs the call on the current tool.
        ///
        /// - Parameter arguments: The arguments of the call.
        /// - Returns: The output of the current tool.
        /// - Throws: ``DirectOnlyToolUnavailable``, or the error of the current tool.
        func call(arguments: Base.Arguments) async throws -> Base.Output {
            try await current().call(arguments: arguments)
        }

        /// The operations of the current tool, or none when the session offers no such tool.
        var operationDescriptors: [OperationDescriptor] { (try? current())?.operationDescriptors ?? [] }

        /// Dispatches the payload on the current tool.
        ///
        /// - Parameter arguments: The payload with the `op` key.
        /// - Returns: The output text of the operation.
        /// - Throws: ``DirectOnlyToolUnavailable``, or the error of the current tool.
        func perform(_ arguments: GeneratedContent) async throws -> String {
            try await current().perform(arguments)
        }

        /// The operation that the current tool runs for the payload.
        ///
        /// - Parameter arguments: The payload of the model call.
        /// - Returns: The descriptor, or `nil` when the current tool refuses the call or the session offers no such
        ///   tool.
        func operationDescriptor(for arguments: GeneratedContent) -> OperationDescriptor? {
            (try? current())?.operationDescriptor(for: arguments)
        }

        /// Applies the staged registry of the holder, and passes the boundary to the current tool when it is a
        /// `SubmissionBoundaryTool`. The mounted doors apply the same staged registry at the same boundary, and the
        /// second application finds nothing staged.
        func submissionWillBegin() async {
            holder.applyStaged()
            await (try? current() as? any SubmissionBoundaryTool)?.submissionWillBegin()
        }
    }
}

// MARK: - What a host asks of a mounted tool

extension MultiTool.DirectOnlyTool: BackgroundTool where Base: BackgroundTool {
    /// The instance that started the run `token`: the one that the first ask noted.
    private func instance(forCompletionToken token: String) -> Base {
        runs.instance(forCompletionToken: token) { settingsTool }
    }

    /// The mount of the current tool.
    var mount: ToolMount? { settingsTool.mount }

    /// The mount of the current tool for the call.
    func mount(for arguments: GeneratedContent) -> ToolMount? { settingsTool.mount(for: arguments) }

    /// The timeout of the current tool for the call.
    func timeout(from arguments: GeneratedContent) -> TimeInterval? { settingsTool.timeout(from: arguments) }

    /// The description of the call of the current tool.
    func callDescription(for arguments: GeneratedContent) -> String? { settingsTool.callDescription(for: arguments) }

    /// The instruction of the instance that starts the run.
    func collectInstruction(forCompletionToken completionToken: String, describing description: String) -> String {
        instance(forCompletionToken: completionToken)
            .collectInstruction(forCompletionToken: completionToken, describing: description)
    }

    /// The settle period of the current tool.
    var inlineSettleGrace: TimeInterval { settingsTool.inlineSettleGrace }

    /// The kind of run of the current tool.
    var runKind: RunKind { settingsTool.runKind }

    /// The canceler of the instance that started the run.
    func canceler(forCompletionToken completionToken: String) -> (@Sendable () async -> OperationOutcome)? {
        instance(forCompletionToken: completionToken).canceler(forCompletionToken: completionToken)
    }
}

extension MultiTool.DirectOnlyTool: CatalogNoticing where Base: CatalogNoticing {
    /// The board of the current tool.
    var catalogNoticeBoard: CatalogNoticeBoard { settingsTool.catalogNoticeBoard }
}

extension MultiTool.DirectOnlyTool: AgentLaunching where Base: AgentLaunching {
    /// The agents that the current tool can start, or none when the session offers no such tool.
    func launchableAgents() async -> [CatalogEntry] {
        guard let tool = try? current() else { return [] }
        return await tool.launchableAgents()
    }
}
