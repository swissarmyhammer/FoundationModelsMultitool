// `AskToolContext` — the one path of each operation of the `ask` tool: the
// question, then `ToolContext.elicit`, then the answer text.

import Foundation
import FoundationModelsExtras

/// The shared context of the operations of the `ask` tool.
///
/// It holds no state. The session that asks is `ToolContext.current`, which
/// the host binds around a direct call, and which the inner mount of a
/// `runCode` verb binds around a `tools.ask` call.
struct AskToolContext: Sendable {
    /// Asks the question that `makeQuestion` makes, and gives the answer of
    /// the user.
    ///
    /// The order is fixed: the question, then the session, then
    /// `ToolContext.elicit`. Thus an argument error gives its corrective
    /// before a request goes to the user, also with no session.
    ///
    /// - Parameter makeQuestion: Makes the question from the arguments of the
    ///   call.
    /// - Returns: The JSON text of the answer, the corrective of an argument
    ///   error, or the corrective of a call with no session.
    /// - Throws: `CancellationError` when the call is cancelled before the
    ///   user answers, and the error of the encoder of the answer.
    func answer(
        to makeQuestion: () throws(ElicitationArgumentError) -> ElicitationQuestion
    ) async throws -> String {
        let question: ElicitationQuestion
        do throws(ElicitationArgumentError) {
            question = try makeQuestion()
        } catch {
            return AskToolText.corrective(for: error)
        }
        guard let context = ToolContext.current else {
            return AskToolText.noSession
        }
        return try question.answerText(try await context.elicit(question.request))
    }
}

/// The texts of the `ask` tool that the model reads.
enum AskToolText {
    /// The description of the tool.
    static let toolDescription = """
        Ask the user a question, and wait for the answer: a text, a number, a yes or a no, one option, some \
        options, or a form. Each answer is { action, content, reason }: read action first, because content is \
        null unless the user accepted.
        """

    /// The guide of the `message` parameter of each operation.
    static let messageGuide = "The question that the user reads."

    /// The guide of the `options` parameter of `choose ask` and
    /// `choose many ask`.
    static let optionsGuide = "The options that the user picks from: one or more different strings."

    /// The guide of the `format` parameter of `text ask`.
    static let formatGuide =
        "Optional. The format of the text: one of \(ElicitationHelperSetting.textFormatNames.joined(separator: ", "))."

    /// The guide of the `pattern` parameter of `text ask`.
    static let patternGuide = "Optional. A regular expression that the whole text must match."

    /// The guide of the `min` parameter of `number ask`.
    static let numberMinGuide = "Optional. The lowest number that the user can give."

    /// The guide of the `max` parameter of `number ask`.
    static let numberMaxGuide = "Optional. The highest number that the user can give."

    /// The guide of the `integer` parameter of `number ask`.
    static let integerGuide =
        "Optional. True to ask for a whole number, which must then be between min and max. The default is false."

    /// The guide of the `min` parameter of `choose many ask`.
    static let pickMinGuide = "Optional. The fewest options that the user must pick: a whole number, 0 or more."

    /// The guide of the `max` parameter of `choose many ask`.
    static let pickMaxGuide = "Optional. The most options that the user can pick: a whole number, 0 or more."

    /// The guide of the `requestedSchema` parameter of `form ask`.
    static let requestedSchemaGuide = """
        Optional. The form: a JSON object { type: "object", properties, required } whose properties are flat \
        fields of type string, number, integer or boolean, or an enum. With no form, the user gives a free answer.
        """

    /// The guide of the `sensitive` parameter of `form ask`.
    static let sensitiveGuide = """
        Optional. True when the answer holds a secret, for example a token: the host then records no content of \
        the answer. You still get the whole answer. The default is false.
        """

    /// The text that opens each corrective of an argument error.
    private static let notAskedPrefix = "The question was not asked"

    /// The corrective of a call with no session, which has no user to ask.
    static let noSession = "\(notAskedPrefix): this call has no session, thus no user can answer it."

    /// The corrective of an argument error.
    ///
    /// - Parameter error: The argument error.
    /// - Returns: The corrective text, with the reason of the error.
    static func corrective(for error: ElicitationArgumentError) -> String {
        "\(notAskedPrefix): \(error.reason). Correct the arguments and call again."
    }
}
