import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool

/// Coverage for the number of builds that `MultiTool.RegistrySource.verbs(of:)`
/// does for one tool.
///
/// `verbs(of:)` reads the model view of the tool and builds its short-name
/// table one time, and gives each verb its descriptor and its model name. It
/// does not build them again for each verb. It keeps nothing after it
/// returns: the next build of the surface reads the tool again.
@Suite("VerbsOfBuildCountTests", .ownsTemporaryDirectories)
struct VerbsOfBuildCountTests {
    /// The number of reads of the descriptors of one tool in one call of
    /// `verbs(of:)`: one, for each number of verbs.
    private static let readsForOneTool = 1

    /// The model names of the verbs that `verbs(of:)` gives for `tool`, in
    /// order.
    ///
    /// - Parameter tool: The tool.
    /// - Returns: The names.
    /// - Throws: What `verbs(of:)` throws.
    private static func verbNames(of tool: any OperationDescribing) throws -> [String] {
        try MultiTool.RegistrySource.verbs(of: tool).map(\.name)
    }

    /// The model name of each operation of the model view of `tool`, made
    /// from `ModelOperationName.of(descriptors:inTool:)` of Extras for each
    /// operation, as the registry made it before it built the table one time.
    ///
    /// The test does not use `OperationVerbTool.modelNames(of:in:)` here, so a
    /// change of that table changes the verbs and not the expected names.
    ///
    /// - Parameter tool: The tool.
    /// - Returns: The names, in the order of the model view.
    private static func expectedNames(of tool: any OperationDescribing) -> [String] {
        let view = tool.modelOperationDescriptors
        return view.map { descriptor in
            let names = ModelOperationName.of(descriptors: view, inTool: tool.name)
            let match = zip(view, names).first { operation, _ in operation.opString == descriptor.opString }
            return (match?.1 ?? descriptor.modelName(inTool: tool.name)).snippet
        }
    }

    /// An operation with the op string of `add note` and another verb, so
    /// that the tool has two operations with one op string and two model
    /// names.
    private static let duplicateAddNote = OperationDescriptor(
        verb: "make", noun: "note", opString: NotesOperationTool.addNoteOp,
        description: "Makes a note.", parameters: [])

    /// The count is the number of reads of the descriptors of the tool. Each
    /// build of the model view reads them, and each build of the short-name
    /// table reads the model view of the tool first, so a build for each
    /// verb adds one read for each verb. The count is taken across the one
    /// call only.
    @Test("verbs(of:) reads the descriptors of a tool of many verbs one time")
    func verbsOfReadsTheDescriptorsOneTime() throws {
        let tool = CountingNotesOperationTool()
        let readsBefore = tool.descriptorReads
        _ = try MultiTool.RegistrySource.verbs(of: tool)
        #expect(tool.descriptorReads - readsBefore == Self.readsForOneTool)
    }

    @Test("verbs(of:) gives each verb of each operation tool the name of its operation")
    func verbsOfGivesTheModelNames() throws {
        let tools = try ToolParameterDescriptionTests.tools().compactMap { $0 as? any OperationDescribing }
        let changed = try tools.filter { try Self.verbNames(of: $0) != Self.expectedNames(of: $0) }.map(\.name)
        #expect(changed == [])
    }

    @Test("verbs(of:) gives two operations with one op string the name of the first")
    func verbsOfGivesADuplicateOpTheFirstName() throws {
        let toolName = NotesOperationTool().name
        let tool = RenamedNotesOperationTool(name: toolName, addedDescriptors: [Self.duplicateAddNote])
        let view = tool.modelOperationDescriptors
        let firstIndex = try #require(view.firstIndex { $0.opString == NotesOperationTool.addNoteOp })
        let duplicateIndex = try #require(view.lastIndex { $0.opString == NotesOperationTool.addNoteOp })
        let names = try Self.verbNames(of: tool)
        #expect(names[duplicateIndex] == view[firstIndex].modelName(inTool: toolName).snippet)
    }
}
