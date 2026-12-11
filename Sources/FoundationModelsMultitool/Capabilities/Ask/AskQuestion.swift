import Foundation
import FoundationModelsExtras
import ULID

// MARK: - The question engine of the `ask` tool
//
// Each operation of the `ask` tool goes the same path: the arguments of the
// call, then the question (``ElicitationQuestion``), then `ToolContext.elicit`,
// then ``ElicitationQuestion/answerText(_:)``. ``ElicitationLimits`` checks
// each setting of a question before the request goes to the user, and an
// argument error is an ``ElicitationArgumentError``.
//
// Each operation but `form ask` sends a form with one required field,
// `answer`, and an accept gives the plain value of that field as `content`.
// `form ask` sends the form of the call, and an accept gives the object of the
// fields.

/// Why the arguments of one call are not a question that the form can hold.
struct ElicitationArgumentError: Error, Equatable {
    /// What is wrong with the arguments, for the corrective of the call.
    let reason: String
}

/// The question that one call asks, and how the content of an accepted answer
/// goes back to the caller.
struct ElicitationQuestion: Sendable {
    /// The source text of each question of the `ask` tool: the model asked
    /// it (Extras `docs/SHARED-SURFACES.md`, "Needs Input"). Each question
    /// also has the typed source `ElicitationSource.model`. Without it,
    /// `ToolContext.elicit` gives the tool of the run as the source.
    static let modelSource = "model"

    /// The one field of the form that each operation but `form ask` sends. An
    /// accept gives the value of this field, and no more, as `content`.
    static let answerField = "answer"

    /// The request that goes to the user.
    let request: ElicitationRequest

    /// Converts the content of an accepted answer to the value that the
    /// caller reads as `content`.
    let renderContent: @Sendable ([String: ElicitationValue]?) -> InterpreterValue

    /// Renders the answer of the user.
    ///
    /// The object always has the three keys `action`, `content`, and
    /// `reason`. `content` is the rendered content of an accept, and `null`
    /// for a decline or a cancel. `reason` is the reason of a decline or a
    /// cancel, and `null` when the response has no reason. Thus `action`
    /// alone tells the three actions apart, and a read of `content` or
    /// `reason` never finds an undefined property.
    ///
    /// - Parameter response: the answer of the user.
    /// - Returns: the answer object.
    func renderAnswer(_ response: ElicitationResponse) -> InterpreterValue {
        .object([
            "action": .string(response.action.rawValue),
            "content": response.action == .accept ? renderContent(response.content) : .null,
            "reason": response.reason.map { .string($0) } ?? .null,
        ])
    }

    /// The JSON text of ``renderAnswer(_:)``, which a model reads and a
    /// `runCode` verb gives to a snippet as an object.
    ///
    /// - Parameter response: the answer of the user.
    /// - Returns: the JSON text, with sorted keys.
    /// - Throws: the error of the JSON encoder.
    func answerText(_ response: ElicitationResponse) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return String(decoding: try encoder.encode(renderAnswer(response)), as: UTF8.self)
    }

    /// Converts one elicitation content value to its JS-visible equivalent.
    ///
    /// - Parameter value: the answered value.
    /// - Returns: the equivalent interpreter value.
    static func renderValue(_ value: ElicitationValue) -> InterpreterValue {
        switch value {
        case .string(let text): .string(text)
        case .number(let number): .number(number)
        case .boolean(let flag): .bool(flag)
        case .stringArray(let items): .array(items.map { .string($0) })
        }
    }

    /// The question of a form with the one required field ``answerField``. An
    /// accept gives the value of that field as `content`.
    ///
    /// `ToolContext.elicit` checks an accepted answer against the form, and
    /// changes an answer that is not valid to a decline. Thus an accept
    /// always holds the field.
    ///
    /// A fresh `elicitationId` is minted for each question: it is the key that
    /// the run plane holds the answer under.
    ///
    /// - Parameters:
    ///   - message: the question.
    ///   - field: the schema of the `answer` field.
    /// - Returns: the question.
    static func oneField(message: String, field: ElicitationPrimitiveSchema) -> ElicitationQuestion {
        let schema = ElicitationRequestedSchema(properties: [answerField: field], required: [answerField])
        let request = ElicitationRequest(
            message: message, elicitationId: ULID(), requestedSchema: schema, source: modelSource,
            typedSource: .model)
        return ElicitationQuestion(request: request) { content in
            content?[answerField].map(renderValue) ?? .null
        }
    }

    /// The question of a whole form. An accept gives the object of the fields
    /// as `content`.
    ///
    /// - Parameters:
    ///   - message: the question.
    ///   - requestedSchema: the form.
    ///   - sensitive: tells if the answer holds a secret. Then the host
    ///     records no content of the answer (D101), and the caller still gets
    ///     the whole answer.
    /// - Returns: the question.
    static func form(
        message: String, requestedSchema: ElicitationRequestedSchema, sensitive: Bool
    ) -> ElicitationQuestion {
        let request = ElicitationRequest(
            message: message, elicitationId: ULID(), requestedSchema: requestedSchema, source: modelSource,
            typedSource: .model, sensitive: sensitive)
        return ElicitationQuestion(request: request) { content in
            content.map { .object($0.mapValues(renderValue)) } ?? .null
        }
    }
}

/// One setting of a question. The raw value is the name of the parameter,
/// which each error text names.
enum AskQuestionSetting: String, Sendable {
    /// The lower limit: a count of picks, or a number.
    case min

    /// The upper limit: a count of picks, or a number.
    case max

    /// The string format of the answer of `text ask`.
    case format

    /// The regular expression that the whole answer of `text ask` must match.
    case pattern

    /// The form of `form ask`.
    case requestedSchema

    /// The string formats that ``format`` takes, in the order that the guide
    /// lists them.
    static let textFormats: [ElicitationStringFormat] = [.email, .uri, .date, .dateTime]

    /// The names of ``textFormats``, in the same order.
    static var textFormatNames: [String] {
        textFormats.map(\.rawValue)
    }
}

/// The checks of the settings of a question. Each check throws an
/// ``ElicitationArgumentError`` before a request goes to the user.
enum ElicitationLimits {
    /// The options of a choice: one or more different strings.
    ///
    /// The user cannot tell two options with the same text apart, and a pick
    /// of `choose many ask` holds each option one time only. Thus the options
    /// must be different strings.
    ///
    /// - Parameter options: the options, in call order.
    /// - Returns: the options.
    /// - Throws: when the options are empty, or hold one string two times.
    static func options(_ options: [String]) throws(ElicitationArgumentError) -> [String] {
        guard !options.isEmpty else { throw ElicitationArgumentError(reason: "options must hold one or more strings") }
        guard Set(options).count == options.count else {
            throw ElicitationArgumentError(reason: "options must be different strings")
        }
        return options
    }

    /// The ``AskQuestionSetting/min`` and ``AskQuestionSetting/max``
    /// counts of a pick from some different options.
    ///
    /// - Parameters:
    ///   - minimum: the fewest picks, or `nil`.
    ///   - maximum: the most picks, or `nil`.
    ///   - optionCount: the count of options that the user picks from.
    /// - Returns: the two counts.
    /// - Throws: when a count is less than 0, when `minimum` is more than
    ///   `maximum`, or when `minimum` is more than `optionCount`.
    static func countRange(
        minimum: Int?, maximum: Int?, ofPicksFrom optionCount: Int
    ) throws(ElicitationArgumentError) -> (minimum: Int?, maximum: Int?) {
        try checkCount(minimum, of: .min)
        try checkCount(maximum, of: .max)
        try checkOrder(minimum, maximum)
        if let minimum, minimum > optionCount {
            throw ElicitationArgumentError(reason: "\(AskQuestionSetting.min.rawValue) is more than the count of options")
        }
        return (minimum, maximum)
    }

    /// The schema of a number.
    ///
    /// - Parameters:
    ///   - minimum: the lowest number, or `nil`.
    ///   - maximum: the highest number, or `nil`.
    ///   - integer: tells if the answer is a whole number.
    /// - Returns: the schema.
    /// - Throws: when `minimum` is more than `maximum`, or when `integer` is
    ///   `true` and no whole number is between them.
    static func numberSchema(
        minimum: Double?, maximum: Double?, integer: Bool
    ) throws(ElicitationArgumentError) -> ElicitationNumberSchema {
        try checkOrder(minimum, maximum)
        guard integer else { return ElicitationNumberSchema(type: .number, minimum: minimum, maximum: maximum) }
        if let minimum, let maximum, minimum.rounded(.up) > maximum.rounded(.down) {
            throw ElicitationArgumentError(
                reason: "no whole number is between \(AskQuestionSetting.min.rawValue) "
                    + "and \(AskQuestionSetting.max.rawValue)")
        }
        return ElicitationNumberSchema(type: .integer, minimum: minimum, maximum: maximum)
    }

    /// The ``AskQuestionSetting/format`` setting.
    ///
    /// - Parameter name: the name of the format, or `nil`.
    /// - Returns: the format, or `nil` when the call gives none.
    /// - Throws: when the name is not one of
    ///   ``AskQuestionSetting/textFormatNames``.
    static func format(_ name: String?) throws(ElicitationArgumentError) -> ElicitationStringFormat? {
        guard let name else { return nil }
        guard let format = AskQuestionSetting.textFormats.first(where: { $0.rawValue == name }) else {
            let names = AskQuestionSetting.textFormatNames.joined(separator: ", ")
            throw ElicitationArgumentError(
                reason: "\(AskQuestionSetting.format.rawValue) \"\(name)\" is not one of \(names)")
        }
        return format
    }

    /// The ``AskQuestionSetting/pattern`` setting.
    ///
    /// - Parameter pattern: the regular expression, or `nil`.
    /// - Returns: the regular expression, or `nil` when the call gives none.
    /// - Throws: when the regular expression does not compile.
    static func pattern(_ pattern: String?) throws(ElicitationArgumentError) -> String? {
        guard let pattern else { return nil }
        guard (try? NSRegularExpression(pattern: pattern)) != nil else {
            throw ElicitationArgumentError(
                reason: "\(AskQuestionSetting.pattern.rawValue) \"\(pattern)\" is not a valid regular expression")
        }
        return pattern
    }

    /// Decodes the ``AskQuestionSetting/requestedSchema`` setting
    /// through the `Codable` conformance of the `ElicitationRequestedSchema` of
    /// FoundationModelsExtras, so the restricted MCP subset is enforced by the
    /// one implementation that defines it.
    ///
    /// - Parameter json: the JSON text of the form, or `nil` for a form with
    ///   no field, which is a free answer.
    /// - Returns: the form.
    /// - Throws: when the text is not one JSON object of the subset, or no reader may read it (``JSONTextCheck``).
    static func requestedSchema(_ json: String?) throws(ElicitationArgumentError) -> ElicitationRequestedSchema {
        guard let json else { return ElicitationRequestedSchema(properties: [:]) }
        if let refusal = JSONTextCheck.refusal(ofJSONText: json) {
            throw ElicitationArgumentError(
                reason: "\(AskQuestionSetting.requestedSchema.rawValue): \(refusal.message)")
        }
        do {
            return try JSONDecoder().decode(ElicitationRequestedSchema.self, from: Data(json.utf8))
        } catch {
            throw ElicitationArgumentError(
                reason: "\(AskQuestionSetting.requestedSchema.rawValue) is not one JSON object of the "
                    + "restricted MCP form subset: \(error)")
        }
    }

    /// Checks that a count is 0 or more.
    ///
    /// - Parameters:
    ///   - count: the count, or `nil`.
    ///   - setting: the setting of the count.
    /// - Throws: when the count is less than 0.
    private static func checkCount(_ count: Int?, of setting: AskQuestionSetting) throws(ElicitationArgumentError) {
        guard let count, count < 0 else { return }
        throw ElicitationArgumentError(reason: "\(setting.rawValue) must be a whole number, 0 or more")
    }

    /// Checks that a lower limit is not more than an upper limit.
    ///
    /// - Parameters:
    ///   - minimum: the lower limit, or `nil`.
    ///   - maximum: the upper limit, or `nil`.
    /// - Throws: when both limits are given and `minimum` is more than
    ///   `maximum`.
    private static func checkOrder<Bound: Comparable>(
        _ minimum: Bound?, _ maximum: Bound?
    ) throws(ElicitationArgumentError) {
        guard let minimum, let maximum, minimum > maximum else { return }
        throw ElicitationArgumentError(
            reason: "\(AskQuestionSetting.min.rawValue) is more than \(AskQuestionSetting.max.rawValue)")
    }
}
