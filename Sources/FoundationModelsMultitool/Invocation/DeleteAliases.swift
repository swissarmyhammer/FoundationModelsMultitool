// `DeleteAliases` — a call by a name that says delete has the fact `delete`,
// although it moves an item to the Trash (card ^52me0f9).
//
// A noun with the Trash has the verb `trash`, and its alias table gives that
// verb the names of a delete: `delete`, `remove`, `rm`, `rmdir` and the
// others. A rule of the host about a delete must see a call by such a name.
// The model asked for a delete, and the host cannot know that the work is a
// move to the Trash. A call by the name of the verb, `trash`, keeps the facts
// of its operation.
//
// An alias of a delete of another verb needs nothing here: its operation
// (`remove share`, `remove mcp server`, `empty trash`) declares the fact.
// `DeleteAliasFactTests` checks that for each noun tool of the package.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations

extension OperationDescriptor {
    /// The verb of an operation that moves an item to the Trash.
    private static let trashVerb = "trash"

    /// This operation as a call by another name than its verb runs it, or
    /// `nil` when such a call has the facts of the operation.
    ///
    /// Each other name of the verb `trash` says delete, so this gives an
    /// operation of that verb with the fact `delete`.
    var calledByADeleteName: OperationDescriptor? {
        guard verb == Self.trashVerb, !facts.contains(.delete) else {
            return nil
        }
        let allFacts = facts + [.delete]
        return OperationDescriptor(
            verb: verb, noun: noun, opString: opString, description: description, parameters: parameters,
            isReadOnly: isReadOnly, facts: OperationFact.allCases.filter(allFacts.contains),
            appParameters: appParameters, answersBareArray: answersBareArray, exposure: exposure,
            statesExposure: statesExposure)
    }

    /// This operation as a call with an op text runs it: with the fact
    /// `delete` when the op names an operation of the verb `trash` by another
    /// word than `trash`, for example `rm file`.
    ///
    /// - Parameter op: The op text, as the model wrote it.
    /// - Returns: The operation of the call.
    func called(byOp op: String) -> OperationDescriptor {
        let written = OperationKeys.normalized(op.filter { !$0.isWhitespace })
        return written.contains(Self.trashVerb) ? self : calledByADeleteName ?? self
    }
}

extension OperationTool {
    /// The operation that a call runs, with the fact `delete` when its op
    /// names an operation of the verb `trash` by another word, for example
    /// `delete mcp server` (``OperationDescriptor/called(byOp:)``). A noun
    /// tool with such an operation gives this as its
    /// `operationDescriptor(for:)`, so a rule about a delete sees the call.
    ///
    /// - Parameter arguments: The payload of the model call.
    /// - Returns: The descriptor, or `nil` when the call runs no operation.
    func operationDescriptorByItsOp(for arguments: GeneratedContent) -> OperationDescriptor? {
        let descriptor = operationDescriptor(for: arguments)
        guard let op = OperationResolver.explicitOpString(of: ParameterReader.payload(of: arguments)) else {
            return descriptor
        }
        return descriptor?.called(byOp: op)
    }
}
