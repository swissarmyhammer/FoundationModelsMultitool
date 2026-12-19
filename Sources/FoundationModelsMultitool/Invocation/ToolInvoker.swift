import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations

/// A pre-call validation failure raised by `ToolInvoker.invoke` before
/// `tool.call(arguments:)` ever runs.
///
/// Deliberately distinct from whatever a tool's own `call(arguments:)`
/// throws (plan.md: "Validation/call errors become JS exceptions carrying
/// the message") — `ToolInvoker.invoke` never wraps a tool's own thrown
/// error in this type, so a caller can always tell "the call never
/// happened" (`ToolInvokerError`) from "the tool ran and failed" (the
/// tool's own error type, propagated unchanged).
public struct ToolInvokerError: Error, Sendable, Equatable, CustomStringConvertible {
    /// What kind of pre-call failure this was.
    public enum Kind: Sendable, Equatable {
        /// A required argument (per `tool.parameters`'s `"required"` list)
        /// was entirely absent from the marshaled `GeneratedContent` — not
        /// merely present with a `null` value, but missing as a key.
        case missingRequiredField

        /// A present, non-null argument's `GeneratedContent.Kind` doesn't
        /// match its schema's declared JSON Schema `"type"` (e.g. a number
        /// where the schema declares `"string"`). Caught independently of
        /// `T.Arguments(content)`'s own throw so the offending field is
        /// always named precisely and deterministically, rather than
        /// depending on the wording of whatever error the `@Generable`
        /// macro's synthesized initializer happens to produce.
        case typeMismatch

        /// A present argument's value violates a `@Guide` constraint its
        /// schema carries — an `enum`/`anyOf` choice, a numeric
        /// `minimum`/`maximum`, or an array `minItems`/`maxItems` — none of
        /// which `T.Arguments(content)`'s own decoding enforces (plan.md:
        /// "`ToolInvoker` adds guide checks... for a precise pre-call
        /// error").
        case guideViolation

        /// Two or more names of the call give one parameter different
        /// values (`ParameterReader.read(_:for:)` of Extras). The `field` is
        /// the parameter. The message names the parameter and the names, and
        /// no value.
        case conflictingParameter

        /// `T.Arguments(content)` itself threw, for a reason this
        /// invoker's own checks above didn't already catch — most notably
        /// a nested property's own shape, since those checks only inspect
        /// the *Arguments* struct's immediate top-level properties. The
        /// underlying error's description is folded into `message`.
        case invalidArguments
    }

    /// What kind of failure this was.
    public let kind: Kind

    /// The offending argument's field name, when this failure can be
    /// attributed to one specific property. `nil` for a failure that isn't
    /// about a single named field (e.g. `.invalidArguments`, where
    /// `T.Arguments`'s own decoder didn't identify one either).
    public let field: String?

    /// A human-readable, model-repairable description of the failure —
    /// names the offending field and quotes the violated constraint, per
    /// plan.md's "Validation/call errors carry a precise, model-repairable
    /// message."
    public let message: String

    /// Creates a `ToolInvoker` pre-call validation error.
    ///
    /// - Parameters:
    ///   - kind: what kind of failure this was.
    ///   - field: the offending field name, when known.
    ///   - message: a human-readable, model-repairable description.
    public init(kind: Kind, field: String? = nil, message: String) {
        self.kind = kind
        self.field = field
        self.message = message
    }

    /// A human-readable description of the error, satisfying
    /// `CustomStringConvertible`. Identical to `message`.
    public var description: String { message }
}

/// Invokes a black-box `any Tool` through Swift's implicit existential
/// opening (SE-0352) — the native-call half of the invocation pipeline
/// plan.md specifies for M3b: marshal (via `ArgumentMarshaler`, M3a) →
/// **validate → call** here → render `Output` back out
/// (`ArgumentMarshaler.renderOutput`, also M3a).
///
/// ## Why existential opening, concretely
///
/// A registered tool is held as `any Tool` — its concrete `Arguments`/
/// `Output` types are erased by the time a snippet calls `tools.<name>(…)`.
/// `invoke<T: Tool>(_:content:)` is generic over `T`; passing an `any Tool`
/// value as its first argument makes the compiler *open* the existential —
/// bind `T` to the value's real underlying type for the duration of the
/// call (plan.md Findings #2) — so `T.Arguments(content)` and
/// `tool.call(arguments:)` below are ordinary, statically-typed Swift
/// calls, never reflection or a runtime dispatch table.
///
/// ## Two independent validation layers, both before `call` ever runs
///
/// 1. **This invoker's own top-level check** (`validate`, below) walks
///    `tool.parameters`'s encoded schema — the same encode-then-decode read
///    path `ToolAPIRenderer` uses, since `GenerationSchema` has no
///    field-enumeration API of its own — and checks, for each of the
///    *Arguments* struct's own top-level properties: that a required
///    property is present, that a present property's
///    `GeneratedContent.Kind` matches its declared JSON Schema `"type"`,
///    and that a present property doesn't violate an `enum`/`anyOf`,
///    numeric `minimum`/`maximum`, or array `minItems`/`maxItems` guide.
///    One exception: for a tool that describes its operations
///    (`OperationLookup.describing` of Extras), this layer does not check
///    `op` against its `enum`. That `enum` lists only the model forms that a
///    constrained model is shown, and the resolver of the tool decides what
///    an `op` is (see `resolvedField(of:)`). This layer exists
///    specifically for the guide checks — `T.Arguments(content)`'s own
///    decoding does not enforce them at all —
///    and, as a side effect, also gives a **deterministic, precisely
///    field-named** error for a shape/type mismatch, independent of
///    whatever wording the `@Generable` macro's synthesized initializer
///    happens to throw.
/// 2. **`T.Arguments(content)`'s own throwing initializer** (plan.md's
///    "free validation") is still called afterward, as a second,
///    independent line of defense for anything layer 1 doesn't check —
///    most notably a nested property's own shape, since layer 1 only
///    inspects the *Arguments* struct's immediate top-level properties, not
///    recursively into a nested `@Generable` field. `ToolInvoker`
///    deliberately does not reimplement `ToolAPIRenderer`'s full recursive
///    `$ref`-resolving type mapper here — that machinery renders a
///    *declaration*; this invoker only ever needs to check a handful of
///    scalar constraints against already-marshaled values, a much narrower
///    job scoped to the arguments' own top level.
///
/// Before both layers, the spellings of each parameter are read
/// (`renamingArguments`). Then one normalization step runs
/// (`wrappingStringsInStringArrays`): a string value for a top-level
/// array-of-strings property becomes an array that holds that one string.
/// Both layers then read the same normalized content. No other kind of value
/// changes, thus each other type mismatch still fails in layer 1.
///
/// A tool's own `call(arguments:)` throw is never wrapped in
/// `ToolInvokerError` — it propagates unchanged, so a caller can always
/// distinguish "never called" (`ToolInvokerError`) from "called and
/// failed" (the tool's own error, message intact).
///
/// ## Who gets a validation failure, and how
///
/// - A snippet's `tools.*` call (`MultiTool.performInvocation`, through
///   `invokeNoting`) gets a thrown `ToolInvokerError`. The snippet can catch
///   it, and the run renders it as a repairable error.
/// - Code that calls `invoke(_:content:)` gets the same thrown error, thus it
///   knows that the call did not run.
/// - A model's direct call goes through `answer(_:content:)`, which never
///   throws a validation failure: the model gets the two-part refusal
///   (`ToolInvokerRefusal`) as the answer of the tool. A thrown tool error
///   does not go back to the model, and the turn then stops with no answer.
///
/// ## The two mounts
///
/// Both validation layers run identically whether or not the call has a
/// session behind it; only what happens *after* they pass differs. Given a
/// `RunBinding` — the ambient context `MultiTool.call(arguments:)` captured
/// for this `runCode` invocation — the validated call is dispatched through
/// the shared engine as a `RunToCompletionRunner`, so the engine owns
/// its correlation, events, and outcome (eventplan.md § "Background tools and
/// the completion token"). With no binding — a `MultiTool`
/// constructed and called directly, outside any session — there is no run
/// plane to correlate against, and the tool is called natively, unchanged.
public enum ToolInvoker {
    /// Validates `content` against `tool`'s declared argument schema, then
    /// invokes `tool` natively via existential opening: the code door.
    ///
    /// This door is for CODE. A validation failure is a throw: the code that
    /// called the door catches it, and so knows that the call did not run.
    /// The call path of a MODEL must not
    /// use this door: it must use ``answer(_:content:)``, because a thrown
    /// error does not go back to the model, and the turn then stops with no
    /// answer.
    ///
    /// - Parameters:
    ///   - tool: the wrapped tool to invoke. May be passed as a concrete
    ///     `T` or as an `any Tool` existential — SE-0352 implicit opening
    ///     binds `T` to the existential's underlying type either way, so
    ///     this works identically for a tool whose concrete type is
    ///     unnamed at the call site.
    ///   - content: the call's arguments, already marshaled into
    ///     `GeneratedContent` (typically via
    ///     `ArgumentMarshaler.marshalArguments`).
    /// - Returns: `tool`'s `Output`, exactly as `tool.call(arguments:)`
    ///   produced it — rendering it to a JS-ready value is
    ///   `ArgumentMarshaler.renderOutput`'s job, not this function's.
    /// - Throws: `ToolInvokerError` if `content` fails validation before
    ///   `tool.call` runs; otherwise, whatever `tool.call(arguments:)`
    ///   itself throws, unchanged.
    public static func invoke<T: Tool>(_ tool: T, content: GeneratedContent) async throws -> T.Output {
        try await invoke(tool, content: content, binding: nil)
    }

    /// Validates `content` against `tool`'s declared argument schema, then
    /// invokes `tool` natively, for a direct call that a MODEL made: the
    /// model door.
    ///
    /// This door is for the call of a MODEL. It never throws a validation
    /// failure: a validation failure is the answer of the tool here. A
    /// thrown tool error does not go back to the model, and the turn then
    /// stops with no answer. The answer is the two-part refusal
    /// (``ToolInvokerRefusal``) in the shared form `CodedError.toolAnswer`:
    /// a JSON object with `code`, `message` and `correction`. The validation
    /// is the same as in ``invoke(_:content:)``.
    ///
    /// Use ``invoke(_:content:)`` for a call that code makes, which must know
    /// that the call did not run. A snippet's `tools.*` call uses neither
    /// door: it throws the `ToolInvokerError`, which the snippet can catch.
    ///
    /// No code in this package calls this door. Its caller is a host that
    /// plays a model's tool call itself, for example the scripted stub model
    /// of FoundationModelsACPAgent (`ScriptedSessionBackend`). A model on a
    /// Router session calls a mounted tool's `call(arguments:)` directly, and
    /// does not reach `ToolInvoker`.
    ///
    /// Only a failure of the validation is an answer. An error that the tool
    /// itself throws, also a `ToolInvokerError` of a call that the tool makes,
    /// stays a throw.
    ///
    /// - Parameters:
    ///   - tool: The tool that the model called, opened as
    ///     ``invoke(_:content:)`` opens it.
    ///   - content: The arguments that the model gave.
    /// - Returns: `tool`'s `Output`, or the JSON text of the refusal when the
    ///   arguments do not validate.
    /// - Throws: Only what `tool.call(arguments:)` itself throws, unchanged.
    public static func answer<T: Tool>(_ tool: T, content: GeneratedContent) async throws -> any PromptRepresentable {
        let arguments: T.Arguments
        do {
            arguments = try decodedArguments(of: tool, from: validated(content, for: tool).normalized)
        } catch let failure as ToolInvokerError {
            return ToolInvokerRefusal(failure).toolAnswer
        }
        return try await callNatively(tool, arguments: arguments)
    }

    /// Validates `content` against `tool`'s declared argument schema, then
    /// invokes `tool` on the mount `binding` selects — see this type's "The
    /// two mounts".
    ///
    /// - Parameters:
    ///   - tool: the wrapped tool to invoke, opened exactly as
    ///     `invoke(_:content:)` opens it.
    ///   - content: the call's arguments, already marshaled into
    ///     `GeneratedContent`.
    ///   - binding: the enclosing `runCode` invocation's captured session
    ///     binding, or `nil` to call `tool` natively.
    ///   - journalOp: the `"verb noun"` string this call's run journals as its
    ///     `op` — `APISurface.Entry.journalOp`, derived at the registration
    ///     site — or `nil` for a tool registered under no noun. Carried only to
    ///     the engine mount, so it means nothing on the native mount.
    /// - Returns: `tool`'s `Output`, exactly as `tool.call(arguments:)`
    ///   produced it.
    /// - Throws: `ToolInvokerError` if `content` fails validation before
    ///   `tool.call` runs; otherwise, whatever `tool.call(arguments:)`
    ///   itself throws, unchanged, or whichever failure the engine itself
    ///   produces (see `RunBinding.invoke(_:arguments:journalOp:)`).
    static func invoke<T: Tool>(
        _ tool: T,
        content: GeneratedContent,
        binding: RunBinding?,
        journalOp: String? = nil
    ) async throws -> T.Output {
        try await invokeNoting(tool, content: content, binding: binding, journalOp: journalOp).output
    }

    /// `invoke(_:content:binding:journalOp:)`, and the notes that say which
    /// argument values were read as another value (see
    /// `mappingEnumValueSynonyms(_:against:)`).
    ///
    /// - Parameters:
    ///   - tool: As `invoke(_:content:binding:journalOp:)`.
    ///   - content: As `invoke(_:content:binding:journalOp:)`.
    ///   - binding: As `invoke(_:content:binding:journalOp:)`.
    ///   - journalOp: As `invoke(_:content:binding:journalOp:)`.
    ///   - beforeCall: The check of the host, which gets the arguments that
    ///     the tool runs with, after their validation and before the call, or
    ///     `nil` for no check. When it throws, the tool does not run.
    /// - Returns: `tool`'s `Output`, and one note for each mapped value.
    /// - Throws: As `invoke(_:content:binding:journalOp:)`, and what
    ///   `beforeCall` throws.
    static func invokeNoting<T: Tool>(
        _ tool: T,
        content: GeneratedContent,
        binding: RunBinding?,
        journalOp: String? = nil,
        beforeCall: (@Sendable (GeneratedContent) async throws -> Void)? = nil
    ) async throws -> (output: T.Output, notes: [String]) {
        let (normalized, notes) = try validated(content, for: tool)
        // The check of the host gets the arguments that the tool runs with: after the merge, the renames and the
        // joins (card ^drzap7y).
        try await beforeCall?(normalized)
        let arguments = try decodedArguments(of: tool, from: normalized)
        guard let binding else {
            return (try await callNatively(tool, arguments: arguments), notes)
        }
        return (try await binding.invoke(tool, arguments: arguments, journalOp: journalOp), notes)
    }

    /// `content` after the renames and the normalizations, checked by layer
    /// 1 (`validate`) against the schema of `tool`.
    ///
    /// - Parameters:
    ///   - content: The arguments of the call.
    ///   - tool: The tool that the call goes to.
    /// - Returns: The normalized arguments, and one note for each argument
    ///   value that was read as another value.
    /// - Throws: `ToolInvokerError` when the schema does not decode, when two
    ///   names of the call give one parameter different values, or when layer
    ///   1 refuses the arguments.
    private static func validated<T: Tool>(
        _ content: GeneratedContent, for tool: T
    ) throws -> (normalized: GeneratedContent, notes: [String]) {
        let schema = try decodeArgumentsSchema(tool.parameters, toolName: tool.name)
        let (renamed, renameNotes) = try renamingArguments(content, against: schema, for: tool)
        let resolved = resolvedField(of: tool)
        let (normalized, mappingNotes) = mappingEnumValueSynonyms(
            encodingContainersInStrings(wrappingStringsInStringArrays(renamed, against: schema), against: schema),
            against: schema, except: resolved)
        try validate(normalized, against: schema, toolName: tool.name, resolvedField: resolved)
        return (normalized, renameNotes + mappingNotes)
    }

    /// The property of `tool` whose value the resolver of the tool reads,
    /// thus layer 1 does not check it against the `enum` of its schema, and
    /// `mappingEnumValueSynonyms` does not change it to a value of the enum.
    ///
    /// For a tool that describes its operations (`OperationLookup.describing`
    /// of Extras finds one down its decorator chain), it is `op`. The `enum`
    /// of `op` lists only the model forms that a constrained model is shown.
    /// The resolver of the tool decides what an `op` is: the short form, the
    /// declared `verb noun` name, a verb synonym or a verb family word. It
    /// answers an unknown `op` in band, with its corrective, and it decides a
    /// call with no `op` too: it infers the op from the keys, or answers its
    /// corrective. Thus layer 1 does not require it either.
    ///
    /// - Parameter tool: The tool that the call goes to.
    /// - Returns: `op`, or `nil` for a tool that does not describe its
    ///   operations, whose `op` stays checked by its `enum`.
    private static func resolvedField(of tool: any Tool) -> String? {
        OperationLookup.describing(tool) == nil ? nil : OperationKeys.opFieldName
    }

    /// Layer 2: decodes the normalized arguments into `T.Arguments`.
    ///
    /// - Parameters:
    ///   - tool: The tool that the call goes to.
    ///   - normalized: The arguments that layer 1 accepted.
    /// - Returns: The typed arguments.
    /// - Throws: `ToolInvokerError` with kind `.invalidArguments` when the
    ///   decoder of `T.Arguments` refuses them.
    private static func decodedArguments<T: Tool>(of tool: T, from normalized: GeneratedContent) throws -> T.Arguments {
        do {
            return try T.Arguments(normalized)
        } catch {
            throw ToolInvokerError(
                kind: .invalidArguments,
                message: "Tool \"\(tool.name)\" rejected its arguments: \(error)"
            )
        }
    }

    /// Calls `tool` with no session mount, and counts the call.
    ///
    /// No Extras mount holds a native call, thus no Extras metric counts it.
    /// The library counts it here. A call through a `RunBinding` gets the
    /// Extras metrics from its mount.
    ///
    /// - Parameters:
    ///   - tool: The tool to call.
    ///   - arguments: The typed arguments.
    /// - Returns: The output of the tool.
    /// - Throws: What `tool.call(arguments:)` throws, unchanged.
    private static func callNatively<T: Tool>(_ tool: T, arguments: T.Arguments) async throws -> T.Output {
        try await MultitoolTelemetry.measuringToolCall(toolName: tool.name) {
            try await tool.call(arguments: arguments)
        }
    }

    // MARK: - Pre-call validation

    /// One property's guide-relevant schema attributes — just the subset of
    /// JSON Schema keywords `validate`/`validateType`/`validateGuides`
    /// check, decoded straight off `tool.parameters`'s encoded JSON
    /// (`GenerationSchema` has no field-enumeration API; encode-then-decode
    /// is the read path, the same technique `ToolAPIRenderer.SchemaNode`
    /// uses for a different purpose). Deliberately much narrower than that
    /// type: no `$ref`/`$defs`/`anyOf`, and of `items` only the element
    /// `type` — this invoker only ever validates the *Arguments* struct's
    /// immediate top-level scalar properties (see this file's top-level
    /// documentation), never recurses into nested structure.
    private struct ArgumentPropertySchema: Decodable {
        let type: String?
        let items: ArgumentItemSchema?
        let enumValues: [String]?
        let minimum: Double?
        let maximum: Double?
        let minItems: Int?
        let maxItems: Int?

        enum CodingKeys: String, CodingKey {
            case type
            case items
            case enumValues = "enum"
            case minimum, maximum, minItems, maxItems
        }

        /// The JSON Schema `"type"` of an array.
        static let arrayType = "array"

        /// The JSON Schema `"type"` of a string.
        static let stringType = "string"

        /// Whether this property is an array whose elements are strings. An
        /// array schema with no element `type` also counts, because nothing
        /// in it forbids a string element.
        var isStringArray: Bool {
            type == Self.arrayType && (items?.type ?? Self.stringType) == Self.stringType
        }
    }

    /// The element schema of an array property — only its JSON Schema
    /// `"type"`, which `wrappingStringsInStringArrays` reads.
    private struct ArgumentItemSchema: Decodable {
        let type: String?
    }

    /// The top-level shape of an encoded `Tool.Arguments` `GenerationSchema`
    /// this invoker reads: its properties (by name) and which of them are
    /// required.
    private struct ArgumentsSchema: Decodable {
        let properties: [String: ArgumentPropertySchema]?
        let required: [String]?
        let order: [String]?

        enum CodingKeys: String, CodingKey {
            case properties, required
            case order = "x-order"
        }
    }

    /// Encodes `parameters` with `JSONEncoder` (the same call
    /// `ToolAPIRenderer` makes on a tool's schema) and decodes the result
    /// into an `ArgumentsSchema`.
    ///
    /// - Parameters:
    ///   - parameters: the tool's `Arguments` schema.
    ///   - toolName: the owning tool's name, for the error message.
    /// - Returns: the decoded top-level schema shape.
    /// - Throws: `ToolInvokerError` with kind `.invalidArguments` if
    ///   `parameters` fails to encode or its encoded JSON fails to decode
    ///   into an `ArgumentsSchema` — unreachable for any real `Tool`
    ///   (`Arguments` must be a `@Generable` struct, whose `generationSchema`
    ///   always encodes to this shape), kept as a defensive, reportable
    ///   failure rather than a trap.
    private static func decodeArgumentsSchema(
        _ parameters: GenerationSchema,
        toolName: String
    ) throws -> ArgumentsSchema {
        let data: Data
        do {
            data = try JSONEncoder().encode(parameters)
        } catch {
            throw ToolInvokerError(
                kind: .invalidArguments,
                message: "Tool \"\(toolName)\"'s parameters schema failed to encode: \(error)"
            )
        }
        do {
            return try JSONDecoder().decode(ArgumentsSchema.self, from: data)
        } catch {
            throw ToolInvokerError(
                kind: .invalidArguments,
                message: "Tool \"\(toolName)\"'s parameters schema failed to decode: \(error)"
            )
        }
    }

    /// Replaces each string value of an array-of-strings property of
    /// `parameters` in `content` with an array that holds that one string, as
    /// a snippet call gets it. A direct call of a tool that the invoker does
    /// not run (the `files` noun tool) gets the same step here.
    ///
    /// - Parameters:
    ///   - content: the arguments of the call.
    ///   - parameters: the schema of the arguments of the tool.
    ///   - toolName: the name of the tool, for the error message.
    /// - Returns: `content` with each such string wrapped in a one-item array.
    /// - Throws: `ToolInvokerError` with kind `.invalidArguments` when the
    ///   schema does not encode or decode, as `decodeArgumentsSchema` says.
    static func wrappingStringsInStringArrays(
        _ content: GeneratedContent,
        of parameters: GenerationSchema,
        toolName: String
    ) throws -> GeneratedContent {
        wrappingStringsInStringArrays(content, against: try decodeArgumentsSchema(parameters, toolName: toolName))
    }

    /// Replaces each string value of an array-of-strings property in
    /// `content` with an array that holds that one string. A string is the
    /// same as an array with one item.
    ///
    /// The reason is evidence from a SWE-bench run: the most frequent real
    /// tool error was `Tool "edit" argument "find" must be array, got a
    /// string instead.`, on most instances. The model sent one string for
    /// the `find` and `replace` arguments of `tools.files.edit`, then
    /// corrected the snippet and called again, and each retry cost one
    /// generation. The same mistake can occur on each array-of-strings
    /// argument of each tool, thus the normalization is here in the invoker
    /// and not in one tool.
    ///
    /// Only a string for an array of strings changes. A number, a boolean,
    /// or an object for an array, and a string for an array of a different
    /// element type, stay as they are, thus `validateType` reports them with
    /// the same message as before. The step runs before `validate` and
    /// before `T.Arguments(content)`, thus both read the same content.
    ///
    /// - Parameters:
    ///   - content: the marshaled call arguments.
    ///   - schema: the decoded argument schema of the tool.
    /// - Returns: `content` with each string of an array-of-strings property
    ///   wrapped in a one-item array, or `content` unchanged when no
    ///   property needs it or `content` is not a `.structure`.
    private static func wrappingStringsInStringArrays(
        _ content: GeneratedContent,
        against schema: ArgumentsSchema
    ) -> GeneratedContent {
        guard let properties = schema.properties,
            case .structure(var contentProperties, let orderedKeys) = content.kind
        else { return content }
        for (field, propertySchema) in properties where propertySchema.isStringArray {
            if let value = contentProperties[field], case .string = value.kind {
                contentProperties[field] = GeneratedContent(kind: .array([value]))
            }
        }
        return GeneratedContent(kind: .structure(properties: contentProperties, orderedKeys: orderedKeys))
    }

    /// Replaces each object or array value of a string property in `content`
    /// with its JSON text ("Postel's rule": be liberal in what you accept).
    ///
    /// kanban24 django__django-14997 seq 23396 is the evidence:
    /// `tools.kanban.runKanban({ query, variables: { body } })` was refused
    /// with `argument "variables" must be string, got an object instead.`,
    /// though the operation reads `variables` as JSON text. A number, a
    /// boolean, or `null` for a string stays as it is, thus `validateType`
    /// reports it with the same message as before.
    ///
    /// - Parameters:
    ///   - content: the marshaled call arguments.
    ///   - schema: the decoded argument schema of the tool.
    /// - Returns: `content` with each such value replaced by its JSON text, or
    ///   `content` unchanged when no property needs it or `content` is not a
    ///   `.structure`.
    private static func encodingContainersInStrings(
        _ content: GeneratedContent,
        against schema: ArgumentsSchema
    ) -> GeneratedContent {
        guard let properties = schema.properties,
            case .structure(var contentProperties, let orderedKeys) = content.kind
        else { return content }
        for (field, propertySchema) in properties where propertySchema.type == ArgumentPropertySchema.stringType {
            guard let value = contentProperties[field] else { continue }
            switch value.kind {
            case .array(let items) where field == commandArgumentName:
                contentProperties[field] = GeneratedContent(kind: .string(shellCommandLine(of: items) ?? value.jsonString))
            case .structure, .array:
                contentProperties[field] = GeneratedContent(kind: .string(value.jsonString))
            default:
                continue
            }
        }
        return GeneratedContent(kind: .structure(properties: contentProperties, orderedKeys: orderedKeys))
    }

    /// The string argument that holds a shell command line.
    private static let commandArgumentName = "command"

    /// The `sh` command line that runs `items` as argv, each one quoted, or
    /// `nil` when an item is not a string.
    ///
    /// dotask24 django__django-14672 seq 12313: `shell.execute({ command:
    /// ["python", "tests/runtests.py", …] })` was refused with `argument
    /// "command" must be string, got an array`.
    private static func shellCommandLine(of items: [GeneratedContent]) -> String? {
        var words: [String] = []
        for item in items {
            guard case .string(let word) = item.kind else { return nil }
            words.append(shellQuoted(word))
        }
        return words.joined(separator: " ")
    }

    /// `word` as one `sh` word: as it is when it holds only safe characters,
    /// else in single quotes.
    private static func shellQuoted(_ word: String) -> String {
        let safe = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_./=:,+@%"))
        if !word.isEmpty, word.unicodeScalars.allSatisfy(safe.contains) { return word }
        return "'" + word.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
    }

    /// The common words for an allowed value of a string enum, by that value.
    ///
    /// noqueue24 django__django-14017 seq 6837 is the evidence:
    /// `code_context.searchSymbol({ kind: "class" })` (now
    /// `code.searchSymbols`) was refused, since
    /// `kind` is one of `function`, `method`, `type`, `other`. Each word here
    /// is lowercase; a value it maps to must be in the enum of the property.
    private static let enumValueSynonyms: [String: Set<String>] = [
        "type": ["class", "struct", "enum", "interface", "protocol", "trait", "record"],
        "function": ["func", "fn", "def"],
    ]

    /// Replaces each string of a string-enum property in `content` that the
    /// enum does not hold with the allowed value it evidently means, and says
    /// so in a note ("Postel's rule": be liberal in what you accept).
    ///
    /// A string means an allowed value when it is that value in another
    /// letter case, or a word of ``enumValueSynonyms`` for it in any letter
    /// case. A string that means no allowed value stays as it is, thus
    /// `validateGuides` refuses it with the same message as before.
    ///
    /// - Parameters:
    ///   - content: the marshaled call arguments.
    ///   - schema: the decoded argument schema of the tool.
    ///   - resolvedField: the property that the resolver of the tool reads
    ///     (see `resolvedField(of:)`), or `nil`. Its value stays as the call
    ///     gave it.
    /// - Returns: `content` with each such string replaced, and one note for
    ///   each, such as `kind "class" was read as "type".`
    private static func mappingEnumValueSynonyms(
        _ content: GeneratedContent,
        against schema: ArgumentsSchema,
        except resolvedField: String?
    ) -> (GeneratedContent, [String]) {
        guard let properties = schema.properties,
            case .structure(var contentProperties, let orderedKeys) = content.kind
        else { return (content, []) }
        var notes: [String] = []
        for field in orderedKeys where field != resolvedField {
            guard let enumValues = properties[field]?.enumValues, !enumValues.isEmpty,
                let value = contentProperties[field], case .string(let string) = value.kind,
                !enumValues.contains(string)
            else { continue }
            let word = string.lowercased()
            let meant =
                enumValues.first { $0.lowercased() == word }
                ?? enumValues.first { enumValueSynonyms[$0.lowercased()]?.contains(word) == true }
            guard let meant else { continue }
            contentProperties[field] = GeneratedContent(kind: .string(meant))
            notes.append("\(field) \"\(string)\" was read as \"\(meant)\".")
        }
        return (GeneratedContent(kind: .structure(properties: contentProperties, orderedKeys: orderedKeys)), notes)
    }

    /// `content` with one argument for each parameter that the call gives,
    /// under the name of the parameter ("Postel's rule": be liberal in what
    /// you accept).
    ///
    /// A name of a call spells a parameter when the name is that parameter in
    /// another letter case or with `_` or `-` (`file_path` for `filePath`),
    /// or an alias of the parameter in the alias table of the noun of the tool
    /// (``ArgumentSpellings``). `ParameterReader.read(_:for:)` of Extras reads
    /// the spellings, the one rule of each tool:
    ///
    /// - A name with no value (null, or a text of only space) never hides
    ///   another name of the same parameter that has a value. Where an empty
    ///   text has a meaning, only null is no value
    ///   (``NounAliasedTool/parametersThatAcceptEmptyText``).
    /// - Two names with the same value are accepted. Two names with different
    ///   values give the conflict: `{ file: "a.txt", id: "7" }` reads no file.
    ///
    /// Each argument that spells no parameter stays as the call gave it.
    ///
    /// - Parameters:
    ///   - content: The marshaled call arguments.
    ///   - tool: The tool that the call goes to.
    /// - Returns: The arguments with the names of the schema.
    /// - Throws: `ToolInvokerError` when the schema of `tool` does not
    ///   decode, or when two names of the call give one parameter different
    ///   values.
    static func renamingArguments(_ content: GeneratedContent, for tool: any Tool) throws -> GeneratedContent {
        try renamingArguments(
            content, against: decodeArgumentsSchema(tool.parameters, toolName: tool.name), for: tool
        ).arguments
    }

    /// ``renamingArguments(_:for:)`` with the schema of the tool decoded
    /// already, so that a call decodes it one time.
    ///
    /// - Parameters:
    ///   - content: The marshaled call arguments.
    ///   - schema: The decoded schema of `tool`.
    ///   - tool: The tool that the call goes to.
    /// - Returns: The arguments with the names of the schema, and one note
    ///   for each name that the call gives and that two parameters claim
    ///   (``ArgumentSpellings/notesOnRepeatedNames(of:spellings:keys:)``).
    /// - Throws: `ToolInvokerError` when two names of the call give one
    ///   parameter different values.
    private static func renamingArguments(
        _ content: GeneratedContent, against schema: ArgumentsSchema, for tool: any Tool
    ) throws -> (arguments: GeneratedContent, notes: [String]) {
        guard let properties = schema.properties else { return (content, []) }
        let content = spelledAsDeclared(content, for: tool)
        guard case .structure(let fields, let orderedKeys) = content.kind,
            !Set(fields.keys).isSubset(of: properties.keys)
        else { return (content, []) }
        let keys = Set(fields.keys)
        let spellings = ArgumentSpellings.of(tool, parameters: properties.keys.sorted(), keys: keys)
        do throws(ParameterConflict) {
            let reading = try ParameterReader.read(fields, for: spellings)
            return (
                object(of: reading, from: fields, orderedKeys: orderedKeys, for: spellings),
                ArgumentSpellings.notesOnRepeatedNames(of: tool, spellings: spellings, keys: keys)
            )
        } catch {
            throw ToolInvokerError(
                kind: .conflictingParameter, field: error.parameter,
                message: OperationError.conflictingParameter(error).description)
        }
    }

    /// The object of a reading, with each parameter at the place of the first
    /// name of the call that spells it.
    ///
    /// - Parameters:
    ///   - reading: The reading of the fields.
    ///   - fields: The fields of the call.
    ///   - orderedKeys: The names of the call, in their order.
    ///   - spellings: The spellings that the reading used.
    /// - Returns: The object.
    private static func object(
        of reading: ParameterReading, from fields: [String: GeneratedContent], orderedKeys: [String],
        for spellings: [ParameterSpellings]
    ) -> GeneratedContent {
        let names = orderedKeys.compactMap { key in
            fields[key].map { value in
                // One field alone cannot conflict, thus the read of it gives the parameter that it spells.
                (try? ParameterReader.read([key: value], for: spellings))?.parameters.keys.first ?? key
            }
        }
        var seen: Set<String> = []
        return GeneratedContent(
            kind: .structure(
                properties: reading.merged,
                orderedKeys: names.filter { seen.insert($0).inserted }))
    }

    /// `content` with each key that Swift calls equal to a parameter of the
    /// schema of `tool`, but with other bytes (the Kelvin sign for a `K`),
    /// written with the bytes of the parameter, at each depth. The tool reads
    /// such a key as the parameter, so the check of the host must read the
    /// name of the parameter too.
    ///
    /// - Parameters:
    ///   - content: The arguments of the call.
    ///   - tool: The tool of the call.
    /// - Returns: The arguments. Arguments whose keys are all ASCII stay as
    ///   they are: each parameter name of a tool of Swift that has a
    ///   look-alike is ASCII, and its look-alike is not.
    private static func spelledAsDeclared(_ content: GeneratedContent, for tool: any Tool) -> GeneratedContent {
        guard holdsKeyThatIsNotASCII(content) else { return content }
        return spelling(parameterNames(of: tool.parameters), in: content)
    }

    /// Tells if an object of `content`, at any depth, has a key that is not
    /// ASCII. It does not call itself.
    ///
    /// - Parameter content: The value.
    /// - Returns: True when it has one.
    private static func holdsKeyThatIsNotASCII(_ content: GeneratedContent) -> Bool {
        var unread = [content]
        while let value = unread.popLast() {
            switch value.kind {
            case .structure(let properties, _):
                guard properties.keys.allSatisfy(\.isASCIIText) else { return true }
                unread += properties.values
            case .array(let items):
                unread += items
            default:
                break
            }
        }
        return false
    }

    /// The name of each property of a schema, at any depth, also of the types
    /// that it refers to.
    ///
    /// - Parameter schema: The schema.
    /// - Returns: The names. A schema that does not encode gives none.
    private static func parameterNames(of schema: GenerationSchema) -> Set<String> {
        let json = (try? JSONEncoder().encode(schema)).flatMap { data in try? JSONSerialization.jsonObject(with: data) }
        var unread: [Any] = json.map { value in [value] } ?? []
        var names: Set<String> = []
        while let value = unread.popLast() {
            if let object = value as? [String: Any] {
                names.formUnion((object[propertiesKey] as? [String: Any])?.keys.map { $0 } ?? [])
                unread += object.values
            } else if let list = value as? [Any] {
                unread += list
            }
        }
        return names
    }

    /// One step of the walk of ``spelling(_:in:)``.
    private enum SpellingStep {
        /// Read a value: a container puts the steps of its children and its own gather before the next step.
        case visit(GeneratedContent)

        /// Make an object from the spelled children that the walk has made: the keys, in the order of the children,
        /// and the ordered keys.
        case gatherStructure(keys: [String], orderedKeys: [String])

        /// Make an array from the spelled children that the walk has made.
        case gatherArray(count: Int)
    }

    /// `content` with each key that Swift calls equal to one of `names`
    /// written with the bytes of that name, at each depth. The walk keeps its
    /// own stack, so the depth of `content` does not use the stack of the
    /// thread.
    ///
    /// - Parameters:
    ///   - names: The names.
    ///   - content: The value.
    /// - Returns: The value.
    private static func spelling(_ names: Set<String>, in content: GeneratedContent) -> GeneratedContent {
        let spelled = { (key: String) in names.firstIndex(of: key).map { index in names[index] } ?? key }
        var steps: [SpellingStep] = [.visit(content)]
        var made: [GeneratedContent] = []
        while let step = steps.popLast() {
            switch step {
            case .visit(let value):
                switch value.kind {
                case .structure(let properties, let orderedKeys):
                    let entries = Array(properties)
                    steps.append(
                        .gatherStructure(keys: entries.map { entry in spelled(entry.key) }, orderedKeys: orderedKeys.map(spelled)))
                    steps += entries.reversed().map { entry in .visit(entry.value) }
                case .array(let items):
                    steps.append(.gatherArray(count: items.count))
                    steps += items.reversed().map { item in .visit(item) }
                default:
                    made.append(value)
                }
            case .gatherStructure(let keys, let orderedKeys):
                let respelled = Dictionary(zip(keys, made.suffix(keys.count))) { first, _ in first }
                made.removeLast(keys.count)
                made.append(GeneratedContent(kind: .structure(properties: respelled, orderedKeys: orderedKeys)))
            case .gatherArray(let count):
                let items = Array(made.suffix(count))
                made.removeLast(count)
                made.append(GeneratedContent(kind: .array(items)))
            }
        }
        return made[0]
    }

    /// The key of a JSON Schema that holds the properties of an object.
    private static let propertiesKey = "properties"

    /// The argument that a single string stands for when no one string
    /// property is the main argument.
    private static let pathArgumentName = "path"

    /// The argument a single string stands for in a call of `tool`, or `nil`.
    ///
    /// `tools.files.read("tox.ini")` means `{ path: "tox.ini" }`: the main
    /// argument is the one required string property, or, with no required
    /// property, the one string property (`path` of `files.list`), or else
    /// `path` (`git.show("src/a.txt")`, whose `ref` is a string too).
    ///
    /// - Parameter tool: the tool the call goes to.
    /// - Returns: the property name, or `nil` when no one property is the
    ///   main argument.
    static func mainArgumentName(of tool: any Tool) -> String? {
        guard let schema = try? decodeArgumentsSchema(tool.parameters, toolName: tool.name),
            let properties = schema.properties
        else { return nil }
        let strings = properties.filter { $0.value.type == ArgumentPropertySchema.stringType }.map(\.key)
        let required = Set(schema.required ?? [])
        let requiredStrings = strings.filter { required.contains($0) }
        if requiredStrings.count == 1 { return requiredStrings.first }
        if required.isEmpty, strings.count == 1 { return strings.first }
        if required.isEmpty, strings.contains(pathArgumentName) { return pathArgumentName }
        return nil
    }

    /// The properties of `tool` that positional `values` fill, in the
    /// declared order, or `nil` when the call stays ambiguous.
    ///
    /// `tools.files.write(path, content)` means `{ path, content }`
    /// (noturn24 django__django-14730 seq 10364), and
    /// `tools.files.edit(path, find, replace)` means `{ path, find, replace }`.
    /// The order is the schema's `x-order`. The values fill the first
    /// properties in that order when each value is of its property's type (a
    /// string fits an array of strings too, see
    /// `wrappingStringsInStringArrays`) and every required property is
    /// among them. A schema without `x-order` gives `nil`.
    ///
    /// - Parameters:
    ///   - tool: the tool the call goes to.
    ///   - values: the positional values of the call.
    /// - Returns: one property name for each value, in order.
    static func positionalArgumentNames(of tool: any Tool, for values: [InterpreterValue]) -> [String]? {
        guard let schema = try? decodeArgumentsSchema(tool.parameters, toolName: tool.name),
            let order = schema.order, let properties = schema.properties, values.count <= order.count
        else { return nil }
        let names = Array(order.prefix(values.count))
        guard Set(schema.required ?? []).isSubset(of: names) else { return nil }
        for (name, value) in zip(names, values) {
            guard let property = properties[name], fits(value, property) else { return nil }
        }
        return names
    }

    /// Whether `value` is of the type `property` declares.
    private static func fits(_ value: InterpreterValue, _ property: ArgumentPropertySchema) -> Bool {
        switch (value, property.type) {
        case (.string, ArgumentPropertySchema.stringType): true
        case (.string, ArgumentPropertySchema.arrayType): property.isStringArray
        case (.number, "integer"), (.number, "number"): true
        case (.bool, "boolean"): true
        case (.array, ArgumentPropertySchema.arrayType): true
        default: false
        }
    }

    /// Validates `content` — a marshaled call's arguments — against
    /// `schema`, `tool`'s decoded argument schema, before `call` ever
    /// runs. See this file's top-level documentation for what this checks
    /// versus what's left to `T.Arguments(content)`'s own decoding.
    ///
    /// An **optional** property present in `content` with an explicit
    /// `null` value skips type/guide checking entirely and defers to
    /// `T.Arguments(content)`'s own optional-decoding (which treats a
    /// `null`-kind `GeneratedContent` as `nil`) — `ArgumentMarshaler
    /// .marshalArguments` distinguishes an explicit JS `null` from an
    /// omitted key, and for an optional property both are legitimate ways
    /// to supply "no value." A **required** property's explicit `null`,
    /// though, still runs through `validateType` below like any other
    /// present value: no schema in this SDK ever declares a nullable type
    /// (confirmed by `AppleEncoderParityTests` — there is no `["T",
    /// "null"]` union shape), so `null` can never match a required
    /// property's declared `"type"`, and `validateType` reports that
    /// mismatch with the same precisely-field-named error as any other
    /// wrong-kind value, rather than silently falling through to whatever
    /// wording `T.Arguments(content)`'s synthesized initializer happens to
    /// produce.
    ///
    /// - Parameters:
    ///   - content: the marshaled call arguments to validate.
    ///   - schema: `tool`'s argument schema, as `decodeArgumentsSchema`
    ///     decoded it.
    ///   - toolName: the owning tool's name, for error messages.
    ///   - resolvedField: the property that the resolver of the tool reads
    ///     (see `resolvedField(of:)`), or `nil`. Its type and its other
    ///     guides are checked, but not its `enum`, and a call without it is
    ///     no missing argument: the resolver infers it or gives its corrective.
    /// - Throws: `ToolInvokerError` with kind `.missingRequiredField`,
    ///   `.typeMismatch`, or `.guideViolation` for the first violation
    ///   found.
    private static func validate(
        _ content: GeneratedContent,
        against schema: ArgumentsSchema,
        toolName: String,
        resolvedField: String?
    ) throws {
        guard let properties = schema.properties, !properties.isEmpty else { return }

        guard case .structure(let contentProperties, _) = content.kind else {
            // `ArgumentMarshaler.marshalArguments` always produces a
            // `.structure`-kind content for a call's arguments (every
            // wrapped tool takes one named-argument object) — unreachable
            // through that path, kept as a defensive failure for any other
            // caller of this function.
            throw ToolInvokerError(
                kind: .typeMismatch,
                message: "Tool \"\(toolName)\" arguments must be an object."
            )
        }

        let required = Set(schema.required ?? [])
        for field in required.sorted() where contentProperties[field] == nil && field != resolvedField {
            throw ToolInvokerError(
                kind: .missingRequiredField,
                field: field,
                message: "Tool \"\(toolName)\" is missing its required argument \"\(field)\"."
            )
        }

        for field in properties.keys.sorted() {
            guard let value = contentProperties[field] else { continue }
            if value.kind == .null, !required.contains(field) { continue }
            guard let propertySchema = properties[field] else { continue }
            try validateType(value, against: propertySchema, field: field, toolName: toolName)
            try validateGuides(
                value, against: propertySchema, field: field, toolName: toolName,
                checksEnum: field != resolvedField)
        }
    }

    /// Checks that `value`'s `GeneratedContent.Kind` matches
    /// `schema.type`'s JSON Schema category. `nil` if `schema.type` is
    /// absent (e.g. an unresolvable `$ref`) — this invoker doesn't attempt
    /// `ToolAPIRenderer`'s full `$ref` resolution, so an untyped property
    /// silently skips this check and defers to `T.Arguments(content)`.
    ///
    /// - Parameters:
    ///   - value: the marshaled property value to check.
    ///   - schema: the property's schema.
    ///   - field: the property's name, for the error message.
    ///   - toolName: the owning tool's name, for the error message.
    /// - Throws: `ToolInvokerError` with kind `.typeMismatch` if `value`'s
    ///   kind doesn't match `schema.type`.
    private static func validateType(
        _ value: GeneratedContent,
        against schema: ArgumentPropertySchema,
        field: String,
        toolName: String
    ) throws {
        guard let type = schema.type else { return }
        let matches: Bool
        switch (type, value.kind) {
        case ("string", .string): matches = true
        case ("integer", .number), ("number", .number): matches = true
        case ("boolean", .bool): matches = true
        case ("array", .array): matches = true
        case ("object", .structure): matches = true
        default: matches = false
        }
        guard matches else {
            throw ToolInvokerError(
                kind: .typeMismatch,
                field: field,
                message: "Tool \"\(toolName)\" argument \"\(field)\" must be \(type), got \(kindDescription(value.kind)) instead."
            )
        }
    }

    /// Checks `value` against every `@Guide` constraint `schema` carries
    /// for its own JSON Schema category: an `enum` choice for a string, a
    /// `minimum`/`maximum` bound for a number, or a `minItems`/`maxItems`
    /// bound for an array.
    ///
    /// - Parameters:
    ///   - value: the marshaled property value to check.
    ///   - schema: the property's schema.
    ///   - field: the property's name, for the error message.
    ///   - toolName: the owning tool's name, for the error message.
    ///   - checksEnum: whether a string is checked against the `enum` of
    ///     `schema`. `false` for the property that the resolver of the tool
    ///     reads.
    /// - Throws: `ToolInvokerError` with kind `.guideViolation`, quoting
    ///   the violated constraint, for the first guide `value` violates.
    private static func validateGuides(
        _ value: GeneratedContent,
        against schema: ArgumentPropertySchema,
        field: String,
        toolName: String,
        checksEnum: Bool
    ) throws {
        switch value.kind {
        case .string(let string):
            if checksEnum, let enumValues = schema.enumValues, !enumValues.isEmpty, !enumValues.contains(string) {
                throw ToolInvokerError(
                    kind: .guideViolation,
                    field: field,
                    message: "Tool \"\(toolName)\" argument \"\(field)\" must be one of "
                        + "\(quotedList(enumValues)); got \"\(string)\"."
                )
            }
        case .number(let number):
            if let minimum = schema.minimum, number < minimum {
                throw ToolInvokerError(
                    kind: .guideViolation,
                    field: field,
                    message: "Tool \"\(toolName)\" argument \"\(field)\" must be >= \(minimum); got \(number)."
                )
            }
            if let maximum = schema.maximum, number > maximum {
                throw ToolInvokerError(
                    kind: .guideViolation,
                    field: field,
                    message: "Tool \"\(toolName)\" argument \"\(field)\" must be <= \(maximum); got \(number)."
                )
            }
        case .array(let items):
            if let minItems = schema.minItems, items.count < minItems {
                throw ToolInvokerError(
                    kind: .guideViolation,
                    field: field,
                    message: "Tool \"\(toolName)\" argument \"\(field)\" must have at least "
                        + "\(minItems) item(s); got \(items.count)."
                )
            }
            if let maxItems = schema.maxItems, items.count > maxItems {
                throw ToolInvokerError(
                    kind: .guideViolation,
                    field: field,
                    message: "Tool \"\(toolName)\" argument \"\(field)\" must have at most "
                        + "\(maxItems) item(s); got \(items.count)."
                )
            }
        case .null, .bool, .structure:
            break
        @unknown default:
            // `GeneratedContent.Kind` is a resilient (non-frozen) SDK enum
            // (see `ArgumentMarshaler.sanitizingNonFiniteNumbers`'s
            // identical `@unknown default`); no guide this invoker knows
            // how to check applies to a case it doesn't recognize.
            break
        }
    }

    /// A human-readable category name for `kind`, used in a `.typeMismatch`
    /// error's message.
    private static func kindDescription(_ kind: GeneratedContent.Kind) -> String {
        switch kind {
        case .null: "null"
        case .bool: "a boolean"
        case .number: "a number"
        case .string: "a string"
        case .array: "an array"
        case .structure: "an object"
        @unknown default: "an unrecognized value"
        }
    }

    /// Renders `values` as a comma-separated list of double-quoted
    /// literals, e.g. `"\"c\", \"f\""`, for a `.guideViolation` message
    /// quoting an `enum`/`anyOf` constraint.
    private static func quotedList(_ values: [String]) -> String {
        values.map { "\"\($0)\"" }.joined(separator: ", ")
    }
}
