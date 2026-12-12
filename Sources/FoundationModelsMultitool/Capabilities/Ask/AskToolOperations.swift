// The operations of the `ask` tool that ask for one value: `text ask`,
// `number ask`, `confirm ask`, `choose ask` and `choose many ask`.
//
// Each operation is an `@Operation` over ``AskToolContext``, with the question
// form as the verb and `ask` as the noun, and it is tool only. Each one sends
// a form with the one required field `answer`, and an accept gives the plain
// value of that field as `content`. `form ask` is in `AskToolFormOperation.swift`.
//
// The descriptions hold the words that a search for this tool uses: ask,
// question, confirm, choose and elicit.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations

/// Asks the user for a text (`text ask`).
@Generable
@Operation(
    verb: "text", noun: "ask",
    description: """
        Ask the user a question whose answer is a text, and wait for it (elicit a text). On an accept, content is \
        the text.
        """,
    isReadOnly: true, facts: AskTool.questionFacts, exposure: .tool)
struct TextAsk {
    /// The question.
    @Guide(description: AskToolText.messageGuide)
    var message: String

    /// The format of the text.
    @Guide(description: AskToolText.formatGuide)
    var format: String?

    /// The regular expression that the whole text must match.
    @Guide(description: AskToolText.patternGuide)
    var pattern: String?
}

extension TextAsk {
    /// Asks for the text.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The JSON text of the answer, or a corrective for a format
    ///   that the form does not know or a pattern that does not compile.
    /// - Throws: What ``AskToolContext/answer(to:)`` throws.
    func execute(in context: AskToolContext) async throws -> String {
        try await context.answer { () throws(ElicitationArgumentError) in
            let field = ElicitationStringSchema(
                format: try ElicitationLimits.format(format), pattern: try ElicitationLimits.pattern(pattern))
            return ElicitationQuestion.oneField(message: message, field: .string(field))
        }
    }
}

/// Asks the user for a number (`number ask`).
@Generable
@Operation(
    verb: "number", noun: "ask",
    description: """
        Ask the user a question whose answer is a number, and wait for it (elicit a number). On an accept, content \
        is the number.
        """,
    isReadOnly: true, facts: AskTool.questionFacts, exposure: .tool)
struct NumberAsk {
    /// The question.
    @Guide(description: AskToolText.messageGuide)
    var message: String

    /// The lowest number.
    @Guide(description: AskToolText.numberMinGuide)
    var min: Double?

    /// The highest number.
    @Guide(description: AskToolText.numberMaxGuide)
    var max: Double?

    /// Tells if the answer is a whole number.
    @Guide(description: AskToolText.integerGuide)
    var integer: Bool?
}

extension NumberAsk {
    /// Asks for the number.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The JSON text of the answer, or a corrective when `min` is
    ///   more than `max`, or when `integer` is true and no whole number is
    ///   between them.
    /// - Throws: What ``AskToolContext/answer(to:)`` throws.
    func execute(in context: AskToolContext) async throws -> String {
        try await context.answer { () throws(ElicitationArgumentError) in
            let field = try ElicitationLimits.numberSchema(minimum: min, maximum: max, integer: integer ?? false)
            return ElicitationQuestion.oneField(message: message, field: .number(field))
        }
    }
}

/// Asks the user a yes-or-no question (`confirm ask`).
@Generable
@Operation(
    verb: "confirm", noun: "ask",
    description: """
        Ask the user to confirm: a yes-or-no question, and wait for the answer (elicit a confirmation). On an \
        accept, content is true or false.
        """,
    isReadOnly: true, facts: AskTool.questionFacts, exposure: .tool)
struct ConfirmAsk {
    /// The question.
    @Guide(description: AskToolText.messageGuide)
    var message: String
}

extension ConfirmAsk {
    /// Asks the yes-or-no question.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The JSON text of the answer.
    /// - Throws: What ``AskToolContext/answer(to:)`` throws.
    func execute(in context: AskToolContext) async throws -> String {
        try await context.answer { () throws(ElicitationArgumentError) in
            ElicitationQuestion.oneField(message: message, field: .boolean(ElicitationBooleanSchema()))
        }
    }
}

/// Asks the user to choose one option (`choose ask`).
@Generable
@Operation(
    verb: "choose", noun: "ask",
    description: """
        Ask the user to choose one option, and wait for the choice (elicit a choice). On an accept, content is the \
        chosen string.
        """,
    isReadOnly: true, facts: AskTool.questionFacts, exposure: .tool)
struct ChooseAsk {
    /// The question.
    @Guide(description: AskToolText.messageGuide)
    var message: String

    /// The options.
    @Guide(description: AskToolText.optionsGuide)
    var options: [String]
}

extension ChooseAsk {
    /// Asks for one option.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The JSON text of the answer, or a corrective for options
    ///   that are empty or not different.
    /// - Throws: What ``AskToolContext/answer(to:)`` throws.
    func execute(in context: AskToolContext) async throws -> String {
        try await context.answer { () throws(ElicitationArgumentError) in
            let field = ElicitationSingleSelectSchema(values: try ElicitationLimits.options(options))
            return ElicitationQuestion.oneField(message: message, field: .singleSelect(field))
        }
    }
}

/// Asks the user to choose some options (`choose many ask`).
@Generable
@Operation(
    verb: "choose many", noun: "ask",
    description: """
        Ask the user to choose some options, and wait for the choice (elicit choices). On an accept, content is the \
        array of the chosen strings.
        """,
    isReadOnly: true, facts: AskTool.questionFacts, exposure: .tool)
struct ChooseManyAsk {
    /// The question.
    @Guide(description: AskToolText.messageGuide)
    var message: String

    /// The options.
    @Guide(description: AskToolText.optionsGuide)
    var options: [String]

    /// The fewest options to pick.
    @Guide(description: AskToolText.pickMinGuide)
    var min: Int?

    /// The most options to pick.
    @Guide(description: AskToolText.pickMaxGuide)
    var max: Int?
}

extension ChooseManyAsk {
    /// Asks for some options.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The JSON text of the answer, or a corrective for options
    ///   that are empty or not different, or for counts that no pick can
    ///   satisfy.
    /// - Throws: What ``AskToolContext/answer(to:)`` throws.
    func execute(in context: AskToolContext) async throws -> String {
        try await context.answer { () throws(ElicitationArgumentError) in
            let values = try ElicitationLimits.options(options)
            let counts = try ElicitationLimits.countRange(minimum: min, maximum: max, ofPicksFrom: values.count)
            let field = ElicitationMultiSelectSchema(values: values, minItems: counts.minimum, maxItems: counts.maximum)
            return ElicitationQuestion.oneField(message: message, field: .multiSelect(field))
        }
    }
}
