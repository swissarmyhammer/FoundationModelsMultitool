// `TouchedPaths` — the files that a file operation touches, which each check of
// the host gets before the operation runs (cards ^6e81a86 and ^gz3trpd).
//
// A check of the host selects a call by the paths of its arguments. The
// arguments name a file by a text that the caller chose: a relative path, a
// path through a symbolic link, or a header of a patch. A rule about a folder
// cannot select the call by such a text. So each door puts the real places of
// the call into the arguments, under `ReadReach.pathsKey` (`readPaths`), before
// it asks the first check:
//
// - the path of the call, as the caller wrote it and as it resolves, made
//   absolute, with each symbolic link of its folders followed, also when
//   nothing is at the path (`reachedPath(_:)`, the resolution of the guard that
//   the operation then uses);
// - each file that a header of a patch names: add, update, delete and the
//   destination of a move;
// - for a removal of a folder, each file and folder in it.
//
// A patch whose headers cannot be read gives no paths, so no rule could see
// them: the call is refused (`PATHS_NOT_CHECKED`).

import Foundation
import FoundationModelsExtras
import GraphQL

/// A tool or an endpoint whose calls touch files, with the guard that resolves
/// their paths.
protocol FileTouching {
    /// The guard of the files of the calls.
    var touchedPathGuard: PathGuard { get }
}

extension GraphQLEndpoint {
    /// The field checks for a call of this endpoint that the host checks
    /// itself with `GraphQLGate.check`, for example a call of a client of the
    /// host: each field that names files then gets them under `readPaths`, the
    /// real absolute path of each file and folder that it touches (a patch:
    /// each header). A patch that cannot be read gives a denial with the code
    /// `PATHS_NOT_CHECKED`.
    ///
    /// The model tool `graphql` and `tools.graphql` use it already. A host
    /// that gates the endpoint `files` or `git` must give `GraphQLGate` these
    /// checks, and not its checks as they are: a rule about a folder does not
    /// see a path in a patch, or a path through a symbolic link, otherwise.
    ///
    /// - Parameter checks: The checks of the host.
    /// - Returns: The checks, in the same order. For an endpoint that touches
    ///   no file, `checks` as they are.
    public func declaringTouchedPaths(_ checks: [any GraphQLFieldCheck]) -> [any GraphQLFieldCheck] {
        guard let touching = self as? any FileTouching else {
            return checks
        }
        return checks.map { check in TouchedPathsCheck(hostCheck: check, pathGuard: touching.touchedPathGuard) }
    }
}

/// The paths of a call, which cannot be read from its arguments.
struct UnreadablePaths: Error, Equatable {
    /// The code of the refusal of such a call.
    static let code = "PATHS_NOT_CHECKED"

    /// Why the paths cannot be read.
    let reason: String

    /// What is wrong, and what the caller can do.
    var message: String {
        "The files that this call touches cannot be read from its arguments, so a rule about a file cannot be "
            + "checked. \(reason)"
    }
}

/// The files that a file operation touches, from its arguments.
enum TouchedPaths {
    /// The names of the arguments that name a file or a folder.
    private static let pathKeys: Set = ["path", "id"]

    /// The name of the argument that holds a patch.
    private static let patchKey = "patch"

    /// The fields of the files group, and of its endpoint, that remove what
    /// their path names.
    private static let removingFields: Set = ["trash", "trashFile", "removeFile", "removeFolder"]

    /// The mutations of the group `files`, each of which names a path or holds a patch.
    private static let pathMutationFields: Set = [
        "add", "update", "removeFile", "trash", "patchFiles", "addFolder", "removeFolder",
    ]

    /// The paths of some arguments: each value of an argument that names a
    /// path or a patch, at each depth.
    ///
    /// - Parameters:
    ///   - arguments: The arguments, as a decoded JSON value.
    ///   - removing: `true` when the operation removes what its path names:
    ///     a folder then gives each file and folder in it.
    ///   - pathGuard: The guard that resolves the paths.
    /// - Returns: The absolute paths, each one time, or none for arguments
    ///   that name no file.
    /// - Throws: ``UnreadablePaths`` for a patch that cannot be read.
    static func paths(
        ofArguments arguments: Any, removing: Bool, using pathGuard: PathGuard
    ) throws(UnreadablePaths) -> [String] {
        var found: [String] = []
        for (key, text) in namedTexts(in: arguments) {
            if key == patchKey {
                switch PatchParser.parse(text) {
                case .success(let hunks):
                    found += hunks.flatMap(\.paths).flatMap { places(of: $0, removing: false, using: pathGuard) }
                case .failure(let failure):
                    throw UnreadablePaths(reason: failure.description)
                }
            } else {
                found += places(of: text, removing: removing, using: pathGuard)
            }
        }
        return found.isEmpty ? [] : ReadReach.pathsOfQuestion(found)
    }

    /// The paths of a document: the paths of the arguments of each field below
    /// a root field that touches files.
    ///
    /// The fields and their arguments are those of
    /// `GraphQLRootFields.select` of FoundationModelsExtras, which applies the
    /// name rewrite of the endpoint and the values of the variables, and which
    /// walks the fragments. That function applies no default of a variable, so
    /// each default of the document is put into the values first
    /// (``withDefaults(_:of:operationName:)``), as the run applies it.
    ///
    /// The document gets the checks of the run first: the limits of the
    /// package, the name rewrite and the validation of the engine. A document
    /// that one of them refuses gives no path: it does not run, and the door
    /// gives its refusal. A fragment cycle is such a document.
    ///
    /// - Parameters:
    ///   - document: The document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil`.
    ///   - schema: The composed schema that the document runs against.
    ///   - rules: The rules of the name rewrite of the schema.
    ///   - groups: The guard of each root field that touches files, by the
    ///     name of the field.
    /// - Returns: The absolute paths, or none.
    /// - Throws: ``UnreadablePaths`` for a document whose arguments cannot be
    ///   determined, so that no check can see its files, and for a patch that
    ///   cannot be read.
    static func paths(
        ofDocument document: String, variables: [String: Map], operationName: String?, schema: GraphQLSchema,
        rules: GraphQLNameRules, groups: [String: PathGuard]
    ) async throws(UnreadablePaths) -> [String] {
        let values = withDefaults(variables, of: document, operationName: operationName)
        guard !groups.isEmpty,
            isRunnable(document, variables: values, operationName: operationName, schema: schema, rules: rules)
        else {
            return []
        }
        let roots: [GraphQLRootField]
        do {
            roots = try GraphQLRootFields.select(
                query: document, variables: values, operationName: operationName, schema: schema, rules: rules)
        } catch {
            throw UnreadablePaths(reason: "The arguments of the document cannot be determined: \(error)")
        }
        var found: [String] = []
        for root in roots {
            guard let pathGuard = groups[root.name] else {
                continue
            }
            for field in root.nestedFields {
                let name = String(field.coordinate.split(separator: ".").last ?? "")
                let named = try paths(
                    ofArguments: try decoded(field.arguments), removing: removingFields.contains(name),
                    using: pathGuard)
                // This `select` gives no error for a variable with no value, so a mutation with no path is the one
                // whose path cannot be determined.
                if named.isEmpty, field.coordinate.hasPrefix("FilesMutation."), pathMutationFields.contains(name) {
                    throw UnreadablePaths(reason: "Give each path of \(name) as a value of the call.")
                }
                found += named
            }
        }
        return found.isEmpty ? [] : ReadReach.pathsOfQuestion(found)
    }

    /// The values of the variables of a document with each default of a
    /// variable that the call gives no value for, as the run of the document
    /// takes them.
    ///
    /// - Parameters:
    ///   - variables: The values of the call.
    ///   - document: The document. One that does not parse gives no default.
    ///   - operationName: The operation of the document to run, or `nil`.
    /// - Returns: The values.
    static func withDefaults(
        _ variables: [String: Map], of document: String, operationName: String?
    ) -> [String: Map] {
        guard let parsed = try? GraphQLDocumentLimits.parse(document) else {
            return variables
        }
        let operations = parsed.definitions.compactMap { $0 as? OperationDefinition }
        let selected = operationName.map { name in operations.filter { $0.name?.value == name } } ?? operations
        let defaults = selected.flatMap(\.variableDefinitions).compactMap { definition -> (String, Map)? in
            guard let literal = definition.defaultValue,
                let value = try? valueFromASTUntyped(valueAST: literal, variables: [:])
            else {
                return nil
            }
            return (definition.variable.name.value, value)
        }
        return variables.merging(defaults) { given, _ in given }
    }

    /// Tells if a document passes the checks that come before its run: the
    /// limits of the package, the name rewrite and the validation of the
    /// engine.
    ///
    /// - Parameters:
    ///   - document: The document.
    ///   - variables: The values of its variables.
    ///   - operationName: The operation to run, or `nil`.
    ///   - schema: The schema.
    ///   - rules: The rules of the name rewrite.
    /// - Returns: `true` when the engine can run the document.
    private static func isRunnable(
        _ document: String, variables: [String: Map], operationName: String?, schema: GraphQLSchema,
        rules: GraphQLNameRules
    ) -> Bool {
        guard
            GraphQLDocumentLimits.refusal(
                query: document, variables: variables, operationName: operationName, rules: rules,
                schema: { schema }) == nil,
            let rewritten = try? GraphQLDocumentLimits.rewrittenQuery(
                by: DocumentRewriter(for: schema, rules: rules), from: document, variables: variables,
                operationName: operationName),
            rewritten.ties.isEmpty,
            let parsed = try? GraphQLDocumentLimits.parse(trusted: rewritten.text)
        else {
            return false
        }
        return validate(schema: schema, ast: parsed).isEmpty
    }

    /// The arguments of a field as decoded JSON values.
    ///
    /// - Parameter arguments: The arguments.
    /// - Returns: The values.
    /// - Throws: ``UnreadablePaths`` for a value with no JSON form.
    private static func decoded(_ arguments: [String: Map]) throws(UnreadablePaths) -> Any {
        do {
            return try JSONSerialization.jsonObject(with: JSONEncoder().encode(arguments))
        } catch {
            throw UnreadablePaths(reason: "An argument of the document has no JSON form.")
        }
    }

    /// The places of one path of a call.
    ///
    /// - Parameters:
    ///   - path: The path as the caller wrote it.
    ///   - removing: Whether the operation removes what the path names.
    ///   - pathGuard: The guard.
    /// - Returns: The path made absolute, its real place, and for a removal of
    ///   a folder each item in it.
    private static func places(of path: String, removing: Bool, using pathGuard: PathGuard) -> [String] {
        guard !path.isEmpty else {
            return []
        }
        let real = pathGuard.realPlace(of: path, actingOnLink: removing)
        let named = [pathGuard.absolutePath(of: path), real]
        // The attributes of a link are those of the link, so a removed link gives no item of its target.
        let type = try? FileManager.default.attributesOfItem(atPath: real)[.type] as? FileAttributeType
        guard removing, type == .typeDirectory,
            let inside = try? FileManager.default.subpathsOfDirectory(atPath: real)
        else {
            return named
        }
        return named + inside.map { (real as NSString).appendingPathComponent($0) }
    }

    /// Each text of an argument that names a path or a patch, at each depth.
    ///
    /// - Parameter value: A decoded JSON value.
    /// - Returns: The name and the text of each such argument.
    private static func namedTexts(in value: Any) -> [(String, String)] {
        switch value {
        case let object as [String: Any]:
            object.keys.sorted().flatMap { key -> [(String, String)] in
                guard let text = object[key] as? String else {
                    return namedTexts(in: object[key] as Any)
                }
                return pathKeys.contains(key) || key == patchKey ? [(key, text)] : []
            }
        case let list as [Any]:
            list.flatMap(namedTexts(in:))
        default:
            []
        }
    }

    /// The fields of a selection set, with the fields of its fragments, at its
    /// own level.
    ///
    /// - Parameters:
    ///   - set: The selection set.
    ///   - fragments: The selection set of each fragment, by its name.
    ///   - spread: The fragments that the walk is in, which end a loop.
    /// - Returns: The fields.
    private static func fields(
        of set: SelectionSet, fragments: [String: SelectionSet], spread: Set<String> = []
    ) -> [Field] {
        set.selections.flatMap { selection -> [Field] in
            switch selection {
            case let field as Field:
                return [field]
            case let inline as InlineFragment:
                return fields(of: inline.selectionSet, fragments: fragments, spread: spread)
            case let named as FragmentSpread:
                let name = named.name.value
                guard !spread.contains(name), let inner = fragments[name] else {
                    return []
                }
                return fields(of: inner, fragments: fragments, spread: spread.union([name]))
            default:
                return []
            }
        }
    }

    /// Each field of a selection set, at each depth.
    ///
    /// - Parameters:
    ///   - set: The selection set.
    ///   - fragments: The selection set of each fragment, by its name.
    /// - Returns: The fields.
    private static func allFields(below set: SelectionSet, fragments: [String: SelectionSet]) -> [Field] {
        fields(of: set, fragments: fragments).flatMap { field in
            [field] + (field.selectionSet.map { allFields(below: $0, fragments: fragments) } ?? [])
        }
    }

    /// The JSON value of the value of an argument.
    ///
    /// - Parameters:
    ///   - value: The value of the document.
    ///   - variables: The values of the variables.
    /// - Returns: The text, the object or the list; `NSNull` for a value that
    ///   holds no text.
    private static func json(of value: any Value, variables: [String: Any]) -> Any {
        switch value {
        case let text as StringValue:
            text.value
        case let variable as Variable:
            variables[variable.name.value] ?? NSNull()
        case let object as ObjectValue:
            Dictionary(
                object.fields.map { ($0.name.value, json(of: $0.value, variables: variables)) },
                uniquingKeysWith: { first, _ in first })
        case let list as ListValue:
            list.values.map { json(of: $0, variables: variables) }
        default:
            NSNull()
        }
    }
}

/// A check of the gate that gets the work of a field of a file group with the files that it touches
/// (``TouchedPaths``) in its arguments.
struct TouchedPathsCheck: GraphQLFieldCheck {
    /// The check of the host.
    let hostCheck: any GraphQLFieldCheck

    /// The guard of the files of the group.
    let pathGuard: PathGuard

    /// The mutations of the endpoint `files`, each of which names a path or holds a patch.
    private static let pathMutations: Set = [
        "addFile", "updateFile", "removeFile", "trashFile", "patchFiles", "addFolder", "removeFolder",
    ]

    /// Gives the host check the work with its files, and refuses a work whose files cannot be read.
    ///
    /// - Parameter work: The work that the gate gives.
    /// - Returns: The denial of the host check, the refusal of the paths, or `nil`.
    func check(_ work: GraphQLFieldWork) async -> GraphQLFieldDenial? {
        let removing = work.operations.contains { $0.op == TrashFile.opString }
        do {
            let paths = try TouchedPaths.paths(
                ofArguments: ArgumentsObject.object(of: work.argumentsJSON), removing: removing, using: pathGuard)
            // A mutation of the files names a path. The gate of FoundationModelsExtras on this line applies no default
            // of a variable, so a host that gates the endpoint itself can give a mutation with no path here.
            guard !paths.isEmpty || !Self.pathMutations.contains(work.field) || work.endpoint != FilesGraph.endpointName
            else {
                let unreadable = UnreadablePaths(reason: "Give each path of \(work.field) as a value of the call.")
                return GraphQLFieldDenial(code: UnreadablePaths.code, message: unreadable.message)
            }
            return await hostCheck.check(paths.isEmpty ? work : work.reading(paths))
        } catch {
            return GraphQLFieldDenial(code: UnreadablePaths.code, message: error.message)
        }
    }

    /// Gives the host check the mutation with no operation, which is a root field.
    ///
    /// - Parameter work: The field and its arguments.
    /// - Returns: The denial of the host check, or `nil`.
    func checkUnresolved(_ work: GraphQLUnresolvedFieldWork) async -> GraphQLFieldDenial? {
        await hostCheck.checkUnresolved(work)
    }
}

// MARK: - The verbs of the files capability

// Each verb of `tools.files` is its engine, so each engine tells the guard of its files.

extension Read: FileTouching {
    /// The guard of the files of the verb.
    var touchedPathGuard: PathGuard {
        context.pathGuard
    }
}

extension Write: FileTouching {
    /// The guard of the files of the verb.
    var touchedPathGuard: PathGuard {
        context.pathGuard
    }
}

extension Edit: FileTouching {
    /// The guard of the files of the verb.
    var touchedPathGuard: PathGuard {
        context.pathGuard
    }
}

extension Patch: FileTouching {
    /// The guard of the files of the verb.
    var touchedPathGuard: PathGuard {
        context.pathGuard
    }
}

extension Delete: FileTouching {
    /// The guard of the files of the verb.
    var touchedPathGuard: PathGuard {
        context.pathGuard
    }
}

extension RemoveDirectory: FileTouching {
    /// The guard of the files of the verb.
    var touchedPathGuard: PathGuard {
        context.pathGuard
    }
}

extension MakeDirectory: FileTouching {
    /// The guard of the files of the verb.
    var touchedPathGuard: PathGuard {
        context.pathGuard
    }
}

extension List: FileTouching {
    /// The guard of the files of the verb.
    var touchedPathGuard: PathGuard {
        context.pathGuard
    }
}

extension Glob: FileTouching {
    /// The guard of the files of the verb.
    var touchedPathGuard: PathGuard {
        context.pathGuard
    }
}

extension Grep: FileTouching {
    /// The guard of the files of the verb.
    var touchedPathGuard: PathGuard {
        context.pathGuard
    }
}
