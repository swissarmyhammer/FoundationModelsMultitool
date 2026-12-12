// `OperationResolutionTests` — each operation tool of the package tells the
// operation that a model call runs, in each form that the tool accepts.
//
// Code that classifies a call (a rule gate, a `commands` hint, the witness of
// an inner call) asks `OperationDescribing.operationDescriptor(for:)` of
// Extras, or `OperationLookup`, which asks the same tool. A model can send the
// declared op, the short model form or a verb synonym. Each one must give the
// descriptor of the declared operation, as `call(arguments:)` runs it.
//
// The tools come from `ToolParameterDescriptionTests.tools()`, and the test
// `eachToolTypeIsInTheCheck` of that suite fails for a tool type of the module
// that is not in that list. Thus a new operation tool is in this check with no
// change here.
//
// A snippet calls each operation of such a tool as `tools.<noun>.<verb>`,
// through one `OperationVerbTool` with no `op`. The check makes the verbs of
// each tool as the registry makes them, so the verbs of a new operation tool
// are in it too.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations
import Testing

@testable import FoundationModelsMultitool

/// The tests of the operation that each operation tool resolves for a call.
@Suite("OperationResolutionTests", .ownsTemporaryDirectories)
struct OperationResolutionTests {
    /// An op text that names no operation of any tool.
    private static let unknownOp = "frobnicate quux"

    /// One op text that a model can send, with the declared op that it must resolve to.
    private struct OpCase: CustomStringConvertible {
        /// The name of the tool.
        let tool: String

        /// The op text of the call.
        let text: String

        /// The declared op of the operation, or `nil` for no operation.
        let expected: String?

        /// The case as `tool: text → expected`, so a failure reads plainly.
        var description: String {
            "\(tool): \(text) → \(expected ?? "nil")"
        }
    }

    /// Each operation tool of the package, as the model mounts it.
    ///
    /// - Returns: The tools.
    /// - Throws: What a tool or the registry throws.
    private static func operationTools() throws -> [any OperationDescribing] {
        try ToolParameterDescriptionTests.tools().compactMap { $0 as? any OperationDescribing }
    }

    /// The resolver of an operation tool: the stored `OperationResolver` of the
    /// tool, or of the `OperationTool` that the tool holds.
    ///
    /// - Parameter tool: The tool.
    /// - Returns: The resolver, or `nil` when the tool holds none.
    private static func resolver(of tool: Any) -> OperationResolver? {
        Mirror(reflecting: tool).children.lazy.compactMap { child in
            child.value as? OperationResolver
                ?? (child.value is any OperationDescribing ? resolver(of: child.value) : nil)
        }.first
    }

    /// The declared op, and the short model form, of each operation of a tool.
    ///
    /// - Parameter tool: The tool.
    /// - Returns: The cases.
    private static func declaredAndShortCases(of tool: any OperationDescribing) -> [OpCase] {
        let operations = tool.modelOperationDescriptors
        let shortForms = ModelOperationName.of(descriptors: operations, inTool: tool.name)
        return zip(operations, shortForms).flatMap { operation, shortForm in
            [operation.opString, shortForm.op].map { text in
                OpCase(tool: tool.name, text: text, expected: operation.opString)
            }
        }
    }

    /// Each verb synonym of each operation of a tool that names that one
    /// operation: `<synonym> <noun>`, and the bare synonym when the short form
    /// of the operation is its bare verb.
    ///
    /// - Parameters:
    ///   - tool: The tool.
    ///   - resolver: The resolver of the tool.
    /// - Returns: The cases.
    private static func synonymCases(of tool: any OperationDescribing, resolver: OperationResolver) -> [OpCase] {
        let operations = tool.modelOperationDescriptors
        let shortForms = ModelOperationName.of(descriptors: operations, inTool: tool.name)
        let vocabulary = SynonymVocabulary(resolver: resolver, operations: operations)
        return zip(operations, shortForms).flatMap { operation, shortForm in
            vocabulary.synonyms(of: operation.verb).flatMap { synonym in
                let texts = ["\(synonym) \(operation.noun)"] + (shortForm.op == operation.verb ? [synonym] : [])
                return texts.filter { vocabulary.claimers(of: $0) == [operation.opString] }.map { text in
                    OpCase(tool: tool.name, text: text, expected: operation.opString)
                }
            }
        }
    }

    /// The cases whose answer differs from the expected declared op.
    ///
    /// - Parameters:
    ///   - cases: The cases.
    ///   - answer: Gives the declared op that a case resolves to, or `nil`.
    /// - Returns: Each case that failed, with the answer that it got.
    private static func failures(of cases: [OpCase], answer: (OpCase) -> String?) -> [String] {
        cases.compactMap { opCase in
            let got = answer(opCase)
            return got == opCase.expected ? nil : "\(opCase), got \(got ?? "nil")"
        }
    }

    /// The declared op that a tool resolves for a call with one op text.
    ///
    /// - Parameters:
    ///   - tool: The tool.
    ///   - text: The op text.
    /// - Returns: The declared op, or `nil`.
    private static func resolved(by tool: any OperationDescribing, op text: String) -> String? {
        tool.operationDescriptor(for: GeneratedContent(properties: ["op": text]))?.opString
    }

    /// The verb of each operation of the model view of each operation tool, as
    /// the registry makes it for `tools.<noun>.<verb>`
    /// (`MultiTool.RegistrySource.verbs(of:)`).
    ///
    /// - Returns: The verbs.
    /// - Throws: What ``operationTools()`` or the registry throws.
    private static func operationVerbs() throws -> [OperationVerbTool] {
        try operationTools().flatMap { tool in
            try MultiTool.RegistrySource.verbs(of: tool).compactMap { $0 as? OperationVerbTool }
        }
    }

    /// Wraps a tool as an inner `tools.*` call wraps it.
    ///
    /// - Parameter tool: The tool.
    /// - Returns: The run-to-completion wrapper over the tool.
    private static func innerCallTool<Wrapped: Tool>(_ tool: Wrapped) -> any Tool {
        RunToCompletionInnerTool(wrapped: tool)
    }

    // MARK: - The tests

    @Test("the check holds operation tools")
    func theCheckHoldsOperationTools() throws {
        #expect(try !Self.operationTools().isEmpty)
    }

    @Test("each operation tool has a resolver that the check reads")
    func eachOperationToolHasAResolver() throws {
        #expect(try Self.operationTools().filter { Self.resolver(of: $0) == nil }.map(\.name) == [])
    }

    @Test("the declared op and the short form of each operation resolve to that operation")
    func theDeclaredOpAndTheShortFormResolve() throws {
        let tools = try Self.operationTools()
        let failures = tools.flatMap { tool in
            Self.failures(of: Self.declaredAndShortCases(of: tool)) { Self.resolved(by: tool, op: $0.text) }
        }

        #expect(failures == [])
    }

    @Test("each verb synonym of each operation resolves to that operation")
    func eachVerbSynonymResolves() throws {
        let tools = try Self.operationTools()
        let failures = tools.flatMap { tool in
            Self.resolver(of: tool).map { resolver in
                Self.failures(of: Self.synonymCases(of: tool, resolver: resolver)) {
                    Self.resolved(by: tool, op: $0.text)
                }
            } ?? []
        }

        #expect(failures == [])
    }

    @Test("an unknown op resolves to no operation")
    func anUnknownOpResolvesToNoOperation() throws {
        let tools = try Self.operationTools()

        #expect(tools.filter { Self.resolved(by: $0, op: Self.unknownOp) != nil }.map(\.name) == [])
    }

    @Test("the lookup of Extras finds each operation through the wrapper of an inner call")
    func theLookupFindsEachOperationThroughTheInnerCallWrapper() throws {
        let tools = try Self.operationTools()
        let failures = tools.flatMap { tool in
            let lookup = OperationLookup(tools: [Self.innerCallTool(tool)])
            let cases =
                Self.declaredAndShortCases(of: tool)
                + (Self.resolver(of: tool).map { Self.synonymCases(of: tool, resolver: $0) } ?? [])
                + [OpCase(tool: tool.name, text: Self.unknownOp, expected: nil)]
            return Self.failures(of: cases) { lookup.operation(tool: $0.tool, op: $0.text).descriptor?.opString }
        }

        #expect(failures == [])
    }

    @Test("the lookup of Extras finds the operation of each verb through the wrapper of an inner call, with no op")
    func theLookupFindsTheOperationOfEachVerb() throws {
        let failures = try Self.operationVerbs().compactMap { verb -> String? in
            let lookup = OperationLookup(tools: [Self.innerCallTool(verb)])
            let answer = lookup.operation(tool: verb.name, arguments: GeneratedContent(properties: [:]))
            let got = answer.descriptor?.opString
            return got == verb.descriptor.opString ? nil : "\(verb.descriptor.opString), got \(got ?? "nil")"
        }

        #expect(failures == [])
    }
}

/// The verb synonyms of the operations of one tool, and the operations that
/// one op text can name.
///
/// The words come from the tables that the resolver of the tool reads: its
/// verb aliases (the shared table, the noun tables and the aliases of the
/// tool) and the verb families of Extras. An op text that two operations can
/// claim names neither of them, so the check leaves it out.
private struct SynonymVocabulary {
    /// The resolver of the tool.
    let resolver: OperationResolver

    /// The operations that a model sees in the tool.
    let operations: [OperationDescriptor]

    /// The other words of a verb: each alias whose verb is `verb`, and each
    /// other verb of its family.
    ///
    /// - Parameter verb: The declared verb.
    /// - Returns: The synonyms, sorted.
    func synonyms(of verb: String) -> [String] {
        let aliases = resolver.verbAliases.filter { $0.value == verb }.map(\.key)
        let family = VerbFamilies.family(of: verb).filter { $0 != verb }
        return Set(aliases + family).sorted()
    }

    /// The declared op of each operation that an op text can name: a text
    /// with the words of the declared op names it in each style (`listFiles`
    /// names `list files`), a two-word text names an operation by its verb and
    /// its noun, and a one-word text names it by its verb or its noun.
    ///
    /// - Parameter text: The op text.
    /// - Returns: The declared ops, sorted.
    func claimers(of text: String) -> [String] {
        let words = text.split(separator: " ").map(String.init)
        let noun = words.dropFirst().joined(separator: " ")
        let claimed = operations.filter { operation in
            NameMatcher.hasSameWords(text, as: operation.opString)
                || (noun.isEmpty
                    ? names(operation, verbOrNoun: text)
                    : names(operation, verb: words[0]) && isSameNoun(operation.noun, noun))
        }
        return claimed.map(\.opString).sorted()
    }

    /// Whether a word names the verb of an operation: the verb, an alias of
    /// it, or a verb of its family.
    ///
    /// - Parameters:
    ///   - operation: The operation.
    ///   - word: The word.
    /// - Returns: `true` when the word names the verb.
    private func names(_ operation: OperationDescriptor, verb word: String) -> Bool {
        word == operation.verb || resolver.verbAliases[word] == operation.verb
            || VerbFamilies.family(of: word).contains(operation.verb)
    }

    /// Whether one word names an operation by its verb or by its noun.
    ///
    /// - Parameters:
    ///   - operation: The operation.
    ///   - word: The word.
    /// - Returns: `true` when the word names the operation.
    private func names(_ operation: OperationDescriptor, verbOrNoun word: String) -> Bool {
        names(operation, verb: word) || isSameNoun(operation.noun, word)
    }

    /// Whether two nouns are one noun for the resolver: equal, two names in
    /// one noun table, or a noun alias of the other.
    ///
    /// - Parameters:
    ///   - noun: The first noun.
    ///   - other: The second noun.
    /// - Returns: `true` when the nouns are one noun.
    private func isSameNoun(_ noun: String, _ other: String) -> Bool {
        canonical(noun) == canonical(other)
    }

    /// The singular of the noun table that holds a noun, or its alias target,
    /// or the noun itself.
    ///
    /// - Parameter noun: The noun.
    /// - Returns: The canonical noun.
    private func canonical(_ noun: String) -> String {
        resolver.nouns.first { $0.allNouns.contains(noun) }?.singular ?? resolver.nounAliases[noun] ?? noun
    }
}
