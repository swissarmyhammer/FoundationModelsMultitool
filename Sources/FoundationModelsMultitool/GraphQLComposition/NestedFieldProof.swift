// The ids that the check of a nested field gets (card
// 01M9GW7CBCZEV8R1AFE6TS85GZ; the coordinator: fail closed).
//
// The gate gives the check of a nested field the arguments of its root field.
// An id there names the object of the root field. A nested field can read
// another object: the transcript below `session(id:) { parent }` is not the
// transcript of the session that `id` names. A rule that is scoped to one item
// would then read the wrong id and let the call run.
//
// So the composed pre-pass walks each package document, and a nested field
// keeps an argument that names an item only when the document shows that the
// field is on that item: the root field names it with that argument
// (``NestedFieldProof/namingArguments``), and each field between the root
// field and the nested field gives a part of the same item
// (``NestedFieldProof/partFields``). Each other nested field gets no such
// argument, so a rule that is scoped to one item selects the call.

import Foundation
import FoundationModelsExtras
import GraphQL

/// The nested fields of one package document that are on the item that an
/// argument of their root field names.
struct NestedFieldProof: Sendable {
    /// The arguments of the endpoints that name an item.
    static let identityArguments: Set<String> = ["id", "sessionId", "session"]

    /// The argument of a root field that names the item that the root field
    /// gives, or the item that holds each part of its answer, by the
    /// coordinate of the root field. A root field that makes a new item, for
    /// example `forkSession`, is not here: its argument names the source. The
    /// share of a session has the id of the session, so the `id` of each
    /// mutation of a share names the item that it gives. The
    /// `id` of `message` and of `updateMessage` names a message, and a read of
    /// a session takes `id` as a session, so only their `sessionId` is here.
    static let namingArguments: [String: String] = [
        "Query.session": "id",
        "Query.inbox": "sessionId",
        "Query.message": "sessionId",
        "Query.messages": "sessionId",
        "Query.searchSessions": "session",
        "Mutation.updateSession": "id",
        "Mutation.tagSession": "id",
        "Mutation.untagSession": "id",
        "Mutation.trashSession": "id",
        "Mutation.restoreSession": "id",
        "Mutation.updateMessage": "sessionId",
        "Mutation.addShare": "id",
        "Mutation.updateShare": "id",
        "Mutation.removeShare": "id",
        "Query.file": "id",
        "Mutation.updateFile": "id",
        "Mutation.trashFile": "id",
        "Query.mcpServer": "id",
        "Mutation.updateMCPServer": "id",
        "Mutation.trashMCPServer": "id",
        "Query.snapshot": "id",
    ]

    /// The fields whose value is a part of the item that holds them, or that
    /// item itself: the pages of a transcript, of the messages to a session
    /// and of the hits of a search of one session, and the share that a remove
    /// gives. A field that is not here
    /// can give another item, for example `Session.parent`.
    static let partFields: Set<String> = [
        "Session.messages", "TranscriptMessagePage.messages", "MessagePage.items", "SessionSearchConnection.items",
        "SessionSearchResult.session", "SessionSearchResult.hits", "RemoveSharePayload.share",
    ]

    /// One nested field below the root fields of one group path.
    private struct Place: Hashable {
        /// The path of the root field in the one namespace.
        let groupPath: String?

        /// The coordinate of the nested field.
        let coordinate: String
    }

    /// The argument that names the item of each proven place.
    private var proven: [Place: String] = [:]

    /// The places that at least one selection of the document does not prove.
    /// Two root fields of one group path share their places, so one selection
    /// that proves nothing decides.
    private var unproven: Set<Place> = []

    /// Walks the selections of a package document.
    ///
    /// A document that does not parse, or that has a field, a type or a
    /// fragment that the walk does not know, proves nothing: each nested field
    /// then gets no argument that names an item. The walk cannot know what
    /// such a selection reads.
    ///
    /// - Parameters:
    ///   - document: The text of the package document.
    ///   - schema: The schema of the package.
    ///   - fieldPaths: The path in the one namespace of each root field, by its response key.
    init(document: String, schema: GraphQLSchema, fieldPaths: [String: String]) {
        guard let parsed = try? GraphQLDocumentLimits.parse(trusted: document) else {
            return
        }
        var walk = Walk(
            schema: schema,
            fragments: Dictionary(
                parsed.definitions.compactMap { $0 as? FragmentDefinition }.map { ($0.name.value, $0) }
            ) { first, _ in first })
        for operation in parsed.definitions.compactMap({ $0 as? OperationDefinition }) {
            walk.visitRoots(operation.selectionSet, on: schema.rootType(of: operation.operation), paths: fieldPaths)
        }
        guard walk.isComplete else {
            return
        }
        proven = walk.proven
        unproven = walk.unproven
    }

    /// Gives the work of a check with only the arguments that name an item that the document proves. The work of a
    /// root field stays as it is.
    ///
    /// - Parameter work: The work that the gate gives.
    /// - Returns: The work for the check.
    func provenWork(of work: GraphQLFieldWork) -> GraphQLFieldWork {
        // The field of a nested work is its coordinate, for example `Session.recap`. A root field has no dot.
        guard work.field.contains(".") else {
            return work
        }
        let place = Place(groupPath: work.groupPath, coordinate: work.field)
        let kept = unproven.contains(place) ? nil : proven[place]
        return GraphQLFieldWork(
            endpoint: work.endpoint, field: work.field, operation: work.operation,
            fieldArgumentsJSON: Self.arguments(work.fieldArgumentsJSON, of: work, keeping: kept),
            rootArgumentsJSON: Self.arguments(work.rootArgumentsJSON, of: work, keeping: kept), viewer: work.viewer,
            groupPath: work.groupPath, otherOperations: Array(work.operations.dropFirst()))
    }

    /// Gives the arguments of a work with no argument that names an item, but the one to keep.
    ///
    /// - Parameters:
    ///   - argumentsJSON: The field arguments or the root arguments of the work.
    ///   - work: The work, whose keys are the names in the tool of the operation.
    ///   - kept: The argument of the endpoint to keep, or `nil` for none.
    /// - Returns: The arguments as a JSON object with the keys sorted. Arguments that are not a JSON object give an
    ///   empty object.
    private static func arguments(_ argumentsJSON: String, of work: GraphQLFieldWork, keeping kept: String?) -> String {
        ArgumentsObject.json(
            ArgumentsObject.object(of: argumentsJSON).filter { key, _ in
                let name = work.operation.renamedParameters[key] ?? key
                return !identityArguments.contains(name) || name == kept
            })
    }

    /// The walk of the selections of one document.
    private struct Walk {
        /// The schema of the package.
        let schema: GraphQLSchema

        /// The fragments of the document, by name.
        let fragments: [String: FragmentDefinition]

        /// The argument that names the item of each proven place.
        var proven: [Place: String] = [:]

        /// The places that a selection does not prove.
        var unproven: Set<Place> = []

        /// `false` when the walk met a selection that it does not know.
        var isComplete = true

        /// The fragments that the walk read below one root, each with the proof that it had there, so that a
        /// document that spreads a fragment many times costs one read for each proof.
        private var readFragments: Set<FragmentRead> = []

        /// The fragments on the root type that the walk read, each one time for the same reason.
        private var readRootFragments: Set<String> = []

        /// One read of a fragment.
        private struct FragmentRead: Hashable {
            /// The name of the fragment.
            let name: String

            /// The path of the root field.
            let groupPath: String?

            /// The argument that names the item, or `nil`.
            let argument: String?
        }

        /// Makes a walk.
        ///
        /// - Parameters:
        ///   - schema: The schema of the package.
        ///   - fragments: The fragments of the document, by name.
        init(schema: GraphQLSchema, fragments: [String: FragmentDefinition]) {
            self.schema = schema
            self.fragments = fragments
        }

        /// Walks below each root field of a selection set, also in a fragment on the root type.
        ///
        /// - Parameters:
        ///   - selectionSet: The selection set of the operation or of the fragment.
        ///   - root: The root type, or `nil`.
        ///   - paths: The path of each root field, by its response key.
        mutating func visitRoots(_ selectionSet: SelectionSet, on root: GraphQLObjectType?, paths: [String: String]) {
            guard let root else {
                return
            }
            for selection in selectionSet.selections {
                switch selection {
                case let field as GraphQL.Field:
                    let key = field.alias?.value ?? field.name.value
                    guard let child = child(of: field, on: root) else {
                        continue
                    }
                    visit(
                        child.selectionSet, on: child.type, groupPath: paths[key],
                        argument: NestedFieldProof.namingArguments["\(root.name).\(field.name.value)"])
                case let fragment as InlineFragment:
                    visitRoots(fragment.selectionSet, on: root, paths: paths)
                case let spread as FragmentSpread:
                    guard let fragment = fragments[spread.name.value] else {
                        isComplete = false
                        continue
                    }
                    guard readRootFragments.insert(spread.name.value).inserted else {
                        continue
                    }
                    visitRoots(fragment.selectionSet, on: root, paths: paths)
                default:
                    isComplete = false
                }
            }
        }

        /// Records each field of a selection set, and walks below it.
        ///
        /// - Parameters:
        ///   - selectionSet: The selection set.
        ///   - type: The type that the selection set is on.
        ///   - groupPath: The path of the root field.
        ///   - argument: The argument that names the item that holds these fields, or `nil` when nothing proves it.
        private mutating func visit(
            _ selectionSet: SelectionSet, on type: GraphQLObjectType, groupPath: String?, argument: String?
        ) {
            for selection in selectionSet.selections {
                switch selection {
                case let field as GraphQL.Field:
                    let coordinate = "\(type.name).\(field.name.value)"
                    record(Place(groupPath: groupPath, coordinate: coordinate), argument: argument)
                    guard let child = child(of: field, on: type) else {
                        continue
                    }
                    visit(
                        child.selectionSet, on: child.type, groupPath: groupPath,
                        argument: NestedFieldProof.partFields.contains(coordinate) ? argument : nil)
                case let fragment as InlineFragment:
                    let condition = fragment.typeCondition.flatMap { objectType(named: $0.name.value) }
                    visit(fragment.selectionSet, on: condition ?? type, groupPath: groupPath, argument: argument)
                case let spread as FragmentSpread:
                    guard let fragment = fragments[spread.name.value],
                        let condition = objectType(named: fragment.typeCondition.name.value)
                    else {
                        isComplete = false
                        continue
                    }
                    let read = FragmentRead(name: spread.name.value, groupPath: groupPath, argument: argument)
                    guard readFragments.insert(read).inserted else {
                        continue
                    }
                    visit(fragment.selectionSet, on: condition, groupPath: groupPath, argument: argument)
                default:
                    isComplete = false
                }
            }
        }

        /// Records one selection of a place.
        ///
        /// - Parameters:
        ///   - place: The place.
        ///   - argument: The argument that names its item, or `nil`.
        private mutating func record(_ place: Place, argument: String?) {
            guard let argument else {
                unproven.insert(place)
                return
            }
            proven[place] = argument
        }

        /// Gives the selection below a field and the object type that it is on. A field that the type does not
        /// have, or a selection on a type that is not an object, makes the walk not complete.
        ///
        /// - Parameters:
        ///   - field: The field of the document.
        ///   - parent: The type that the field is on.
        /// - Returns: The selection and its type, or `nil` for a leaf, a meta field or a field that is not known.
        private mutating func child(
            of field: GraphQL.Field, on parent: GraphQLObjectType
        ) -> (selectionSet: SelectionSet, type: GraphQLObjectType)? {
            // A meta field, for example `__typename`, reads no item.
            guard !field.name.value.hasPrefix("__") else {
                return nil
            }
            guard let definition = try? parent.fields()[field.name.value] else {
                isComplete = false
                return nil
            }
            guard let selectionSet = field.selectionSet else {
                return nil
            }
            guard let type = getNamedType(type: definition.type) as? GraphQLObjectType else {
                isComplete = false
                return nil
            }
            return (selectionSet, type)
        }

        /// Gives the object type with a name.
        ///
        /// - Parameter name: The name.
        /// - Returns: The type, or `nil`.
        private func objectType(named name: String) -> GraphQLObjectType? {
            schema.getType(name: name) as? GraphQLObjectType
        }
    }
}

/// A check of the gate that gets the work of a nested field with only the ids that ``NestedFieldProof`` proves.
struct ProvenArgumentsCheck: GraphQLFieldCheck {
    /// The check of the host.
    let hostCheck: any GraphQLFieldCheck

    /// The proof of the package document of the call.
    let proof: NestedFieldProof

    /// Gets, for each work that the host check allows, the second question about the files that the package
    /// document reaches (`ReadReach`).
    let reads: ReadQuestions

    /// Gives the host check the proven work, with the caller session as the session of a mutation that names none
    /// (``GraphQLFieldWork/withCallerSession(_:)``), with the arguments in the names of its operations
    /// (``GraphQLFieldWork/worksByParameterNames``) and with each session proved
    /// (``GraphQLFieldWork/withProvedSessions``). The caller session comes first: the work of a read that the
    /// mutation also does gets its session from the `id` of the mutation.
    ///
    /// - Parameter work: The work that the gate gives.
    /// - Returns: The first denial of the host check, or `nil`.
    func check(_ work: GraphQLFieldWork) async -> GraphQLFieldDenial? {
        let caller = ToolContext.current?.sessionID
        let proven = proof.provenWork(of: work).withCallerSession(caller)
        for named in proven.worksByParameterNames.map(\.withProvedSessions) {
            if let denial = await hostCheck.check(named) {
                return denial
            }
            reads.add { [hostCheck] paths in
                if let denial = await hostCheck.check(named.reading(paths)) {
                    throw denial
                }
            }
        }
        return nil
    }

    /// Gives the host check the mutation with no operation, which is a root field.
    ///
    /// - Parameter work: The field and its arguments.
    /// - Returns: The denial of the host check, or `nil`.
    func checkUnresolved(_ work: GraphQLUnresolvedFieldWork) async -> GraphQLFieldDenial? {
        await hostCheck.checkUnresolved(work)
    }
}

extension GraphQLFieldWork {
    /// This work with the files that its call reaches in its arguments, under ``ReadReach/pathsKey``. Each other
    /// value is the same.
    ///
    /// - Parameter paths: The files, each as an absolute path.
    /// - Returns: The work.
    func reading(_ paths: [String]) -> GraphQLFieldWork {
        mappingArguments(
            { ArgumentsObject.json($0, reading: paths) }, operation: operation,
            otherOperations: Array(operations.dropFirst()))
    }

    /// The works that a check gets for this work, each with the arguments in the names of its operations.
    ///
    /// The gate writes the arguments of a work in the names of its first operation. The first operation of a read of a
    /// transcript, and of the page of the messages to a session, is `read session`, whose `id` is a session, as the
    /// `id` of `fork session` and of `add share` is. The `id` of `read message` is a message, and its session is
    /// `sessionId`. So such a work is two works: the other operations with the arguments as they are, and `read
    /// message` with the session as `sessionId` and no `id`.
    var worksByParameterNames: [GraphQLFieldWork] {
        guard [ReadSession.opString, ForkSession.opString, AddShare.opString].contains(operation.op),
            let readMessage = operations.first(where: { $0.op == ReadMessage.opString })
        else {
            return [self]
        }
        let others = operations.dropFirst().filter { $0.op != ReadMessage.opString }
        return [
            mappingArguments({ $0 }, operation: operation, otherOperations: Array(others)),
            mappingArguments(ReadMessage.argumentsJSON(ofSessionRead:), operation: readMessage, otherOperations: []),
        ]
    }

    /// This work with other operations and with each of its two argument texts changed. A rule reads
    /// ``fieldArgumentsJSON`` and ``rootArgumentsJSON``, so a change of the arguments is a change of both.
    ///
    /// - Parameters:
    ///   - change: The change of one argument text.
    ///   - operation: The first operation of the work.
    ///   - otherOperations: The other operations of the work.
    /// - Returns: The work.
    func mappingArguments(
        _ change: (String) -> String, operation: GraphQLFieldOperation, otherOperations: [GraphQLFieldOperation]
    ) -> GraphQLFieldWork {
        GraphQLFieldWork(
            endpoint: endpoint, field: field, operation: operation, fieldArgumentsJSON: change(fieldArgumentsJSON),
            rootArgumentsJSON: change(rootArgumentsJSON), viewer: viewer, groupPath: groupPath,
            otherOperations: otherOperations)
    }
}

/// The arguments of a work or of a call as a JSON object.
enum ArgumentsObject {
    /// Adds the files that a call reaches to its arguments, after the files that they already have.
    ///
    /// - Parameters:
    ///   - json: The arguments, a JSON object.
    ///   - paths: The files, each as an absolute path.
    /// - Returns: The arguments with the files under ``ReadReach/pathsKey``.
    static func json(_ json: String, reading paths: [String]) -> String {
        guard !paths.isEmpty else {
            return json
        }
        var arguments = object(of: json)
        let named = arguments[ReadReach.pathsKey] as? [String] ?? []
        arguments[ReadReach.pathsKey] = ReadReach.pathsOfQuestion(named + paths)
        return Self.json(arguments)
    }

    /// Reads the arguments.
    ///
    /// - Parameter json: The JSON text.
    /// - Returns: The object, or an empty one for a text that is not a JSON object.
    static func object(of json: String) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] ?? [:]
    }

    /// Writes the arguments as the gate writes them: a JSON object with the keys sorted.
    ///
    /// - Parameter object: The object.
    /// - Returns: The JSON text.
    static func json(_ object: [String: Any]) -> String {
        let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
        return String(decoding: data ?? Data("{}".utf8), as: UTF8.self)
    }
}
