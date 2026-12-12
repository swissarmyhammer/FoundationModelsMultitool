import FoundationModelsExtras
import Operations

/// The two-part refusal of a `ToolInvokerError`: the answer that a model's
/// direct call gets when its arguments do not validate.
///
/// A model's direct call must not throw a validation failure. A thrown tool
/// error does not go back to the model, and the turn then stops with no
/// answer. `ToolInvoker.answer(_:content:)` gives this refusal as the answer
/// of the tool, in the shared form `CodedError.toolAnswer` of Extras
/// (`docs/SHARED-SURFACES.md`, "The two-part error"):
///
/// - ``code`` tells the kind of the failure.
/// - ``message`` is the text for a person. It names no tool and no argument.
/// - ``correction`` is the text for the model: the message of the
///   `ToolInvokerError`, which names the argument and the rule that it broke.
///
/// A snippet's call does not use this type. It still throws the
/// `ToolInvokerError`, thus the snippet can catch it.
public struct ToolInvokerRefusal: CodedError, Equatable {
    /// The code of a missing required argument: the code of
    /// `OperationError.missingRequired` of Extras, which the resolver gives
    /// for the same failure.
    public static let missingRequiredCode = OperationError.missingRequired([]).code

    /// The code of two names of one parameter with different values: the
    /// code of `OperationError.conflictingParameter` of Extras, which the
    /// resolver gives for the same failure.
    public static let conflictingParameterCode =
        OperationError.conflictingParameter(ParameterConflict(parameter: "", keys: [])).code

    /// The code of an argument whose type is not the type of its schema.
    public static let typeMismatchCode = "TYPE_MISMATCH"

    /// The code of an argument that breaks a guide of its schema: an enum, a
    /// numeric bound, or an item count.
    public static let guideViolationCode = "GUIDE_VIOLATION"

    /// The code of arguments that the tool's own decoder refused, or of a
    /// schema that does not decode.
    public static let invalidArgumentsCode = "INVALID_ARGUMENTS"

    /// The text for a person, the same for each code. A person cannot correct
    /// the arguments of a model, thus the text tells only that the request
    /// failed.
    public static let personMessage = "The request wasn’t understood."

    /// The validation failure that this refusal tells.
    public let failure: ToolInvokerError

    /// Makes the refusal of one validation failure.
    ///
    /// - Parameter failure: The failure of the call.
    public init(_ failure: ToolInvokerError) {
        self.failure = failure
    }

    /// The code of the kind of the failure.
    public var code: String {
        switch failure.kind {
        case .missingRequiredField: Self.missingRequiredCode
        case .typeMismatch: Self.typeMismatchCode
        case .guideViolation: Self.guideViolationCode
        case .conflictingParameter: Self.conflictingParameterCode
        case .invalidArguments: Self.invalidArgumentsCode
        }
    }

    /// The text for a person: ``personMessage``.
    public var message: String {
        Self.personMessage
    }

    /// The text for the model: the message of the failure, which names the
    /// argument and tells how to correct the call.
    public var correction: String? {
        failure.message
    }
}
