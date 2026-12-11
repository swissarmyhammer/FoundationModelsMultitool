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

    /// The arguments of `git diff` that each name a file, as `path` or `path@ref`.
    private static let diffSideKeys: Set = ["left", "right"]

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
        guard !groups.isEmpty,
            let rewritten = runnable(
                document, variables: variables, operationName: operationName, schema: schema, rules: rules)
        else {
            return []
        }
        let roots: [GraphQLRootField]
        do {
            // Only the part of the document that touches files, in the names of the rewrite: `select` reads each value
            // of a document that it gets, so a value of another group must not decide whether the files of this call
            // can be read.
            let parsed = try GraphQLDocumentLimits.parse(trusted: rewritten.text)
            let values = withDefaults(rewritten.variables, of: parsed, operationName: operationName)
            guard
                let part = try fileDocument(of: parsed, operationName: operationName, variables: values, groups: groups)
            else {
                return []
            }
            roots = try await GraphQLRootFields.select(
                query: part.query, variables: part.variables, operationName: nil, schema: schema, rules: rules)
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
                // `select` gives no error for a nullable variable with no value, so a mutation with no path is the one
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
    ///   - parsed: The document as it runs, after the name rewrite, which also
    ///     repairs a raw line break in a string.
    ///   - operationName: The operation of the document to run, or `nil`.
    /// - Returns: The values.
    static func withDefaults(
        _ variables: [String: Map], of parsed: Document, operationName: String?
    ) -> [String: Map] {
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

    /// The part of a document that touches files: the operation that runs, with only its root fields of a file
    /// group, the fragments that those fields spread, and the variables that they read.
    ///
    /// The root fields of the operation are read through each inline fragment and fragment spread at the root, with no
    /// rule about a directive, so no field of a file group is left out.
    ///
    /// - Parameters:
    ///   - parsed: The document, which passed the validation, so no fragment spreads itself.
    ///   - operationName: The operation to run, or `nil`.
    ///   - variables: The values of the variables of the document.
    ///   - groups: The guard of each root field that touches files, by the name of the field.
    /// - Returns: The text of the part and the values that it reads, or `nil` when the operation that runs has no
    ///   field of a file group, or the document gives no one operation to run.
    /// - Throws: The error of the parse of the written part.
    private static func fileDocument(
        of parsed: Document, operationName: String?, variables: [String: Map], groups: [String: PathGuard]
    ) throws -> (query: String, variables: [String: Map])? {
        let operations = parsed.definitions.compactMap { $0 as? OperationDefinition }
        let named = operations.filter { operationName == nil || $0.name?.value == operationName }
        guard named.count == 1, let operation = named.first else {
            return nil
        }
        let fragments = Dictionary(
            parsed.definitions.compactMap { $0 as? FragmentDefinition }.map { ($0.name.value, $0) },
            uniquingKeysWith: { first, _ in first })
        var spread: Set<String> = []
        var selections = operation.selectionSet.selections
        var roots: [Field] = []
        var index = 0
        while index < selections.count {
            switch selections[index] {
            case let field as Field where groups[field.name.value] != nil:
                roots.append(field)
            case let inline as InlineFragment:
                selections += inline.selectionSet.selections
            case let reference as FragmentSpread:
                if spread.insert(reference.name.value).inserted, let fragment = fragments[reference.name.value] {
                    selections += fragment.selectionSet.selections
                }
            default:
                break
            }
            index += 1
        }
        guard !roots.isEmpty else {
            return nil
        }
        let body = "{ " + roots.map { GraphQL.print(ast: $0) }.joined(separator: " ") + " }"
        let definitions = spreadFragments(below: roots, fragments: fragments)
            .map { " " + GraphQL.print(ast: $0) }.joined()
        let keyword = operation.operation.rawValue
        let written = try GraphQLDocumentLimits.parse(trusted: keyword + " " + body + definitions)
        let read = Set(
            written.definitions.compactMap { $0 as? OperationDefinition }
                .flatMap { VariableReads.variables(readBy: $0, in: written) }
                .map(\.name.value))
        let declared = operation.variableDefinitions
            .filter { read.contains($0.variable.name.value) }
            .map { GraphQL.print(ast: $0) }
        let declaration = declared.isEmpty ? "" : " (" + declared.joined(separator: ", ") + ")"
        return (keyword + declaration + " " + body + definitions, variables.filter { read.contains($0.key) })
    }

    /// The fragments that some fields spread, at each depth, each one time.
    ///
    /// - Parameters:
    ///   - fields: The fields.
    ///   - fragments: Each fragment of the document, by its name.
    /// - Returns: The fragments, in the order of their first spread.
    private static func spreadFragments(
        below fields: [Field], fragments: [String: FragmentDefinition]
    ) -> [FragmentDefinition] {
        var found: [FragmentDefinition] = []
        var seen: Set<String> = []
        var sets = fields.compactMap(\.selectionSet)
        while let set = sets.popLast() {
            for selection in set.selections {
                switch selection {
                case let field as Field:
                    sets += [field.selectionSet].compactMap { $0 }
                case let inline as InlineFragment:
                    sets.append(inline.selectionSet)
                case let reference as FragmentSpread:
                    if seen.insert(reference.name.value).inserted, let fragment = fragments[reference.name.value] {
                        found.append(fragment)
                        sets.append(fragment.selectionSet)
                    }
                default:
                    break
                }
            }
        }
        return found
    }

    /// The document as it runs, when it passes the checks that come before its run: the limits of the package, the
    /// name rewrite and the validation of the engine.
    ///
    /// - Parameters:
    ///   - document: The document.
    ///   - variables: The values of its variables.
    ///   - operationName: The operation to run, or `nil`.
    ///   - schema: The schema.
    ///   - rules: The rules of the name rewrite.
    /// - Returns: The rewritten document, or `nil` when the engine cannot run it.
    private static func runnable(
        _ document: String, variables: [String: Map], operationName: String?, schema: GraphQLSchema,
        rules: GraphQLNameRules
    ) -> RewrittenDocument? {
        guard
            GraphQLDocumentLimits.refusal(
                query: document, variables: variables, operationName: operationName, rules: rules,
                schema: { schema }) == nil,
            let rewritten = try? GraphQLDocumentLimits.rewrittenQuery(
                by: DocumentRewriter(for: schema, rules: rules), from: document, variables: variables,
                operationName: operationName),
            rewritten.ties.isEmpty,
            let parsed = try? GraphQLDocumentLimits.parse(trusted: rewritten.text),
            validate(schema: schema, ast: parsed).isEmpty
        else {
            return nil
        }
        return rewritten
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
                if diffSideKeys.contains(key) {
                    return [("path", DiffFileSpec(parsing: text).path)]
                }
                return pathKeys.contains(key) || key == patchKey ? [(key, text)] : []
            }
        case let list as [Any]:
            list.flatMap(namedTexts(in:))
        default:
            []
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
                ofArguments: [
                    ArgumentsObject.object(of: work.fieldArgumentsJSON),
                    ArgumentsObject.object(of: work.rootArgumentsJSON),
                ], removing: removing, using: pathGuard)
            // A mutation of the files names a path. A mutation with no path here has a variable with no value and no
            // default (the arguments are those that the resolver gets), and its path cannot be determined.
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

extension Blame: FileTouching {
    /// The guard of the files that the verb names.
    var touchedPathGuard: PathGuard {
        context.pathGuard
    }
}

extension Log: FileTouching {
    /// The guard of the files that the verb names.
    var touchedPathGuard: PathGuard {
        context.pathGuard
    }
}

extension Show: FileTouching {
    /// The guard of the files that the verb names.
    var touchedPathGuard: PathGuard {
        context.pathGuard
    }
}

extension Diff: FileTouching {
    /// The guard of the files that the verb names.
    var touchedPathGuard: PathGuard {
        context.pathGuard
    }
}
