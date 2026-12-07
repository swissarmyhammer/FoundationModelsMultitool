// `ToolContentRenderer` — a `tools/call` result becomes one string.
//
// A behavioral port of `../FoundationModelsMCP/Sources/FoundationModelsMCP/
// ToolContentRenderer.swift`. eventplan.md § "Consolidation of the siblings"
// moves "`ToolContentRenderer` with its `RenderBudget`" into this folder; the
// budget did not stay (see below). The
// renderer turns a `CallTool.Result` — its `content` items, its
// `structuredContent`, and its `isError` flag — into the `String` an MCP verb
// hands back as its output.
//
// **The renderer has no limit.** The text is always complete. The session of
// the call owns the limit of the text that a model reads, and `MCPTool` makes
// the text fit in it (`ModelTextRoom`). A snippet reads the full text.
//
// **An error result is in-band.** `isError == true` prepends an `"Error:"`
// paragraph and renders the content in full. Nothing is thrown. This agrees
// with the corrective contract of the other capabilities: the model reads what
// went wrong in the same string it reads a success in.
//
// **The types are internal.** The Shell capability keeps its types internal,
// and this folder does the same: `MCPTool` is the one production caller, and
// the tests reach the renderer with `@testable import`. `jsonString(for:)` is
// private here. The sibling kept it
// internal for `MCPElicitationTool`, which is not in this package.

import Foundation
import MCP

/// Renders a `tools/call` result — `Tool.Content` items, `isError`, and an
/// optional `structuredContent` — into the `String` a `FoundationModels.Tool`
/// adapter hands back as its `call(arguments:)` `Output`.
///
/// `String` already conforms to `PromptRepresentable`, so no bespoke output
/// type is needed to satisfy `Tool`'s associated type.
///
/// Rendering is deterministic and lossy by design: binary payloads
/// (`.image`/`.audio`/resource blobs) are described, never inlined, and
/// `.resourceLink` is described from its own declared metadata only — the
/// link is never fetched to learn more about it.
enum ToolContentRenderer {

    /// Renders a `tools/call` result for the model.
    ///
    /// Output shape: each `content` item is rendered (see the per-case rules
    /// below) and the results are joined with newlines; a `structuredContent`
    /// section (see `renderStructuredContent(_:outputSchema:)`) is
    /// appended after a blank line, if present. If `isError == true`, an
    /// `"Error:"` paragraph is prepended — the failure is marked, never
    /// hidden, and the content/structuredContent that accompanies it is
    /// still rendered in full.
    ///
    /// Per-content-case rendering:
    /// - `.text`: the text.
    /// - `.image` / `.audio`: a `"[image: <mimeType>]"` / `"[audio:
    ///   <mimeType>]"` placeholder — the base64 payload is never rendered.
    /// - `.resource`: the embedded `text`, prefixed with its `uri`, when the
    ///   resource carries text; otherwise a
    ///   placeholder naming the `uri` and `mimeType` — a binary `blob` is
    ///   never decoded or rendered.
    /// - `.resourceLink`: a `"[resource link: <title-or-name> <uri>]"`
    ///   descriptor built only from the link's own fields (`uri`, `name`,
    ///   `title`, `mimeType`) — the link is never dereferenced, so its
    ///   `description` (which describes the *target*, not the link itself)
    ///   and any other information that would require fetching it are not
    ///   part of the rendered output.
    ///
    /// - Parameters:
    ///   - result: The `tools/call` result to render.
    ///   - outputSchema: The tool's declared `outputSchema` (`Tool.outputSchema`),
    ///     used to validate `result.structuredContent` against the pinned
    ///     subset in `renderStructuredContent(_:outputSchema:)`.
    ///     `nil` skips validation entirely.
    /// - Returns: The rendered text.
    static func render(result: CallTool.Result, outputSchema: Value? = nil) -> String {
        var sections: [String] = []

        let body = result.content.map(render(content:)).joined(separator: "\n")
        if !body.isEmpty {
            sections.append(body)
        }

        if let structuredContent = result.structuredContent {
            sections.append(renderStructuredContent(structuredContent, outputSchema: outputSchema))
        }

        if result.isError == true {
            sections.insert("Error:", at: 0)
        }

        return sections.joined(separator: "\n\n")
    }

    // MARK: - Content

    /// Renders one `Tool.Content` item.
    ///
    /// See ``render(result:outputSchema:)``
    /// for the documented per-case format.
    ///
    /// - Parameter content: The content item to render.
    /// - Returns: The rendered text for `content`.
    private static func render(content: Tool.Content) -> String {
        switch content {
        case .text(let text, _, _):
            return text
        case .image(_, let mimeType, _, _):
            return "[image: \(mimeType)]"
        case .audio(_, let mimeType, _, _):
            return "[audio: \(mimeType)]"
        case .resource(let resource, _, _):
            return renderResource(resource: resource)
        case .resourceLink(let uri, let name, let title, _, let mimeType, _):
            return renderResourceLink(uri: uri, name: name, title: title, mimeType: mimeType)
        }
    }

    /// Renders an embedded resource (`EmbeddedResource`).
    ///
    /// Text resources are rendered in full; binary resources (only a `blob`) are described, not decoded — see
    /// ``render(result:outputSchema:)``.
    ///
    /// - Parameter resource: The embedded resource to render.
    /// - Returns: The rendered text for `resource`.
    private static func renderResource(resource: Resource.Content) -> String {
        if let text = resource.text {
            return "[resource: \(resource.uri)]\n\(text)"
        }
        let mimeType = resource.mimeType ?? "application/octet-stream"
        return "[resource: \(resource.uri) (\(mimeType))]"
    }

    /// Renders a `.resourceLink` from its own declared fields only.
    ///
    /// Never fetches `uri` — see
    /// ``render(result:outputSchema:)``.
    ///
    /// - Parameters:
    ///   - uri: The link's own `uri`, rendered inside angle brackets.
    ///   - name: The link's `name`, the label when `title` is absent.
    ///   - title: The link's `title`, the label when present.
    ///   - mimeType: The link's declared `mimeType`, appended when present.
    /// - Returns: The rendered descriptor for the link.
    private static func renderResourceLink(
        uri: String, name: String, title: String?, mimeType: String?
    ) -> String {
        let label = title ?? name
        if let mimeType {
            return "[resource link: \(label) <\(uri)> (\(mimeType))]"
        }
        return "[resource link: \(label) <\(uri)>]"
    }

    // MARK: - structuredContent + outputSchema validation

    /// Renders and validates structured content as sorted-key JSON.
    ///
    /// Renders `structuredContent` as sorted-key JSON under a
    /// `"Structured result:"` header, then — when `outputSchema` is supplied —
    /// validates the value against the **pinned shallow-validation subset**
    /// documented on ``validate(value:against:)`` and appends any failures as a
    /// `"Note:"` list. A validation failure never hides
    /// `structuredContent`; it is always appended alongside the content it
    /// describes.
    ///
    /// - Parameters:
    ///   - value: The `structuredContent` value to render.
    ///   - outputSchema: The tool's declared `outputSchema`, or `nil` to skip
    ///     validation.
    /// - Returns: The rendered `"Structured result:"` section.
    private static func renderStructuredContent(_ value: Value, outputSchema: Value?) -> String {
        var lines = ["Structured result:", jsonString(for: value)]

        if let outputSchema {
            let issues = validate(value: value, against: outputSchema)
            if !issues.isEmpty {
                lines.append("Note: structuredContent does not match the declared outputSchema:")
                lines.append(contentsOf: issues.map { "- \($0)" })
            }
        }

        return lines.joined(separator: "\n")
    }

    /// Renders a Value as sorted-key JSON text with deterministic output.
    ///
    /// The sorted keys make the result diffable across runs. A value the
    /// encoder refuses falls back to the value's own `description`.
    ///
    /// - Parameter value: The value to render.
    /// - Returns: The sorted-key JSON text of `value`.
    private static func jsonString(for value: Value) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(value),
            let string = String(data: data, encoding: .utf8)
        else {
            return value.description
        }
        return string
    }

    /// Validates a value against a pinned shallow subset of JSON Schema.
    ///
    /// This is *not* a full JSON Schema validator.
    ///
    /// Exactly four checks are performed:
    ///
    /// 1. **Top-level `type`**: if `schema.type` is present, it must match
    ///    `value`'s JSON type (`"object"`/`"array"`/`"string"`/`"integer"`/
    ///    `"number"`/`"boolean"`/`"null"`). An `.int` value also satisfies a
    ///    `"number"` schema type.
    /// 2. **`required`**: every name in `schema.required` must be a key of
    ///    `value` (checked only when `value` is an object).
    /// 3. **Per-property `type`**: for each key in `schema.properties` that
    ///    is also a key of `value`, that property's own `type` (if declared)
    ///    must match the corresponding value's JSON type — one level deep;
    ///    the property schema's own nested keywords are not recursed into.
    /// 4. **Per-property `enum`**: for each key in `schema.properties` that
    ///    declares an `enum`, the corresponding value (in its scalar string
    ///    form) must be a member.
    ///
    /// Every other JSON Schema keyword — `additionalProperties`, `pattern`,
    /// `format`, `minimum`/`maximum`, `items`, a property's own nested
    /// `properties`/`required`, `$ref`, `oneOf`/`anyOf`, etc. — is outside
    /// this subset and is never inspected: a schema that relies on them
    /// validates exactly as if they were absent, neither enforced nor
    /// rejected.
    ///
    /// - Parameters:
    ///   - value: The `structuredContent` value to validate.
    ///   - schema: The tool's declared `outputSchema`.
    /// - Returns: Human-readable descriptions of every subset rule violated,
    ///   or an empty array if `value` satisfies all of them (or `schema` is
    ///   not an object node, in which case nothing in the subset applies).
    private static func validate(value: Value, against schema: Value) -> [String] {
        guard case .object(let schemaFields) = schema else { return [] }
        var issues: [String] = []

        if let topLevelIssue = validateTopLevelType(value: value, against: schemaFields) {
            issues.append(topLevelIssue)
        }

        guard case .object(let objectFields) = value else {
            // `required`/`properties` only apply when `value` is itself an
            // object — nothing further in the subset applies otherwise.
            return issues
        }

        issues.append(contentsOf: validateRequiredFields(objectFields: objectFields, against: schemaFields))
        issues.append(contentsOf: validatePropertyTypes(objectFields: objectFields, against: schemaFields))
        issues.append(contentsOf: validatePropertyEnums(objectFields: objectFields, against: schemaFields))

        return issues
    }

    /// Validates check 1 of ``validate(value:against:)``'s subset: `value`'s
    /// top-level JSON type against `schema`'s `type` keyword.
    ///
    /// - Parameters:
    ///   - value: The `structuredContent` value being validated.
    ///   - schemaFields: `schema`'s own fields, already unwrapped from its `.object` case.
    /// - Returns: A human-readable "expected type" issue if `schemaFields` declares
    ///   a `type` that `value` does not match; `nil` if `schemaFields` declares no
    ///   `type` or `value` satisfies it.
    private static func validateTopLevelType(value: Value, against schemaFields: [String: Value]) -> String? {
        guard let expectedType = schemaFields["type"]?.stringValue,
            !matchesType(typeName: expectedType, against: value)
        else { return nil }
        return "expected type \"\(expectedType)\", got \"\(jsonType(of: value))\""
    }

    /// Validates check 2 of ``validate(value:against:)``'s subset: every name in
    /// `schema`'s `required` array is a key of `objectFields`.
    ///
    /// - Parameters:
    ///   - objectFields: `value`'s own fields, already unwrapped from its `.object` case.
    ///   - schemaFields: `schema`'s own fields.
    /// - Returns: One "missing required property" issue per name in `schemaFields`'s
    ///   `required` array that is absent from `objectFields`; empty if `schemaFields`
    ///   declares no `required` array or every name is present.
    private static func validateRequiredFields(
        objectFields: [String: Value], against schemaFields: [String: Value]
    ) -> [String] {
        guard case .array(let requiredValues)? = schemaFields["required"] else { return [] }
        return requiredValues.compactMap { requiredValue in
            guard let requiredName = requiredValue.stringValue, objectFields[requiredName] == nil else {
                return nil
            }
            return "missing required property \"\(requiredName)\""
        }
    }

    /// Validates check 3 of ``validate(value:against:)``'s subset: each declared
    /// property's own `type` keyword, one level deep.
    ///
    /// - Parameters:
    ///   - objectFields: `value`'s own fields, already unwrapped from its `.object` case.
    ///   - schemaFields: `schema`'s own fields.
    /// - Returns: One "expected type" issue per property (sorted by name) whose
    ///   value's JSON type doesn't match its schema's declared `type`; a property
    ///   absent from `objectFields`, or whose own schema isn't an object node, is
    ///   skipped. Empty if `schemaFields` declares no `properties`.
    private static func validatePropertyTypes(
        objectFields: [String: Value], against schemaFields: [String: Value]
    ) -> [String] {
        validateProperties(objectFields: objectFields, against: schemaFields) {
            propertyName, propertyValue, propertySchemaFields in
            guard let expectedType = propertySchemaFields["type"]?.stringValue,
                !matchesType(typeName: expectedType, against: propertyValue)
            else { return nil }
            return "property \"\(propertyName)\" expected type \"\(expectedType)\", got \"\(jsonType(of: propertyValue))\""
        }
    }

    /// Validates check 4 of ``validate(value:against:)``'s subset: each declared
    /// property's `enum` membership, in scalar string form.
    ///
    /// - Parameters:
    ///   - objectFields: `value`'s own fields, already unwrapped from its `.object` case.
    ///   - schemaFields: `schema`'s own fields.
    /// - Returns: One "is not one of" issue per property (sorted by name) whose
    ///   value isn't among its schema's declared `enum` members; a property absent
    ///   from `objectFields`, without a scalar string form, or without a declared
    ///   `enum`, is skipped. Empty if `schemaFields` declares no `properties`.
    private static func validatePropertyEnums(
        objectFields: [String: Value], against schemaFields: [String: Value]
    ) -> [String] {
        validateProperties(objectFields: objectFields, against: schemaFields) {
            propertyName, propertyValue, propertySchemaFields in
            guard case .array(let enumValues)? = propertySchemaFields["enum"],
                let actual = scalarString(propertyValue)
            else { return nil }
            let allowed = enumValues.compactMap(scalarString)
            guard !allowed.contains(actual) else { return nil }
            return "property \"\(propertyName)\" value \"\(actual)\" is not one of \(allowed)"
        }
    }

    /// The shared per-property iteration behind ``validatePropertyTypes(objectFields:against:)``
    /// and ``validatePropertyEnums(objectFields:against:)``: walks `schemaFields`'s
    /// declared `properties`, sorted by name, pairing each with its corresponding
    /// `objectFields` value, and collects whatever issue `validate` reports for it.
    ///
    /// - Parameters:
    ///   - objectFields: `value`'s own fields, already unwrapped from its `.object` case.
    ///   - schemaFields: `schema`'s own fields.
    ///   - validate: Called once per declared property present in both `objectFields`
    ///     and `schemaFields["properties"]`, with that property's name, value, and own
    ///     (already-unwrapped) schema fields. Returns the issue text to report, or `nil`
    ///     if the property satisfies whatever this closure checks.
    /// - Returns: Every non-`nil` issue `validate` returned, in sorted-by-name order.
    ///   A property absent from `objectFields`, or whose own schema isn't an object
    ///   node, is skipped before `validate` is ever called. Empty if `schemaFields`
    ///   declares no `properties`.
    private static func validateProperties(
        objectFields: [String: Value], against schemaFields: [String: Value],
        validate: (_ propertyName: String, _ propertyValue: Value, _ propertySchemaFields: [String: Value]) -> String?
    ) -> [String] {
        guard case .object(let propertySchemas)? = schemaFields["properties"] else { return [] }
        var issues: [String] = []
        for (propertyName, propertySchemaValue) in propertySchemas.sorted(by: { $0.key < $1.key }) {
            guard let propertyValue = objectFields[propertyName],
                case .object(let propertySchemaFields) = propertySchemaValue
            else { continue }
            if let issue = validate(propertyName, propertyValue, propertySchemaFields) {
                issues.append(issue)
            }
        }
        return issues
    }

    /// Whether `value`'s JSON type matches the JSON Schema primitive `type`
    /// keyword string `typeName`.
    ///
    /// An `.int` value satisfies both `"integer"` and `"number"`; a
    /// `.double` value only satisfies `"number"`. An unrecognized
    /// `typeName` is outside the validated subset and is treated as
    /// satisfied (never a failure).
    ///
    /// Looked up from ``jsonTypeTable`` by name — the same table
    /// ``jsonType(of:)`` uses to name a value's canonical type, reused here
    /// to test membership against a schema-declared type name instead of a
    /// parallel switch.
    ///
    /// - Parameters:
    ///   - typeName: The schema-declared JSON Schema primitive type name.
    ///   - value: The value whose JSON type is tested.
    /// - Returns: `true` when `value` satisfies `typeName`, or when
    ///   `typeName` is outside the table.
    private static func matchesType(typeName: String, against value: Value) -> Bool {
        guard let entry = jsonTypeTable.first(where: { $0.name == typeName }) else {
            return true
        }
        return entry.matches(value)
    }

    /// The JSON Schema primitive type name for `value`'s case, used to
    /// report a ``matchesType(typeName:against:)`` mismatch.
    ///
    /// Looked up from ``jsonTypeTable`` instead of a switch, since every
    /// case differs only in the constant type-name string it maps to.
    ///
    /// - Parameter value: The value whose canonical type name is wanted.
    /// - Returns: The first ``jsonTypeTable`` name whose predicate accepts
    ///   `value`.
    private static func jsonType(of value: Value) -> String {
        guard let entry = jsonTypeTable.first(where: { $0.matches(value) }) else {
            preconditionFailure("Value case not covered by jsonTypeTable")
        }
        return entry.name
    }

    /// `Value` case → JSON Schema primitive type name and membership test,
    /// checked in order using the case-testing accessors `Value` already
    /// exposes (`isNull`, `boolValue`, `intValue`, etc.) instead of
    /// pattern-matching again.
    ///
    /// Shared by both consumers: ``jsonType(of:)`` takes the first entry
    /// whose `matches` predicate accepts a value, in table order, to get
    /// its canonical type name; ``matchesType(typeName:against:)`` looks up the
    /// entry by `name` and evaluates its `matches` predicate against a
    /// schema-declared type name instead.
    ///
    /// `"number"` also matches `.int` (in addition to `"integer"`'s own
    /// entry) so an `.int` value satisfies both, per
    /// ``matchesType(typeName:against:)``; `.int` still resolves to the canonical
    /// name `"integer"` in ``jsonType(of:)`` because `"integer"` is checked
    /// first. `"string"` also matches `.data` — which decodes from a JSON
    /// string (a data URL) — so it is reported as `"string"` too.
    private static let jsonTypeTable: [(name: String, matches: @Sendable (Value) -> Bool)] = [
        ("null", { $0.isNull }),
        ("boolean", { $0.boolValue != nil }),
        ("integer", { $0.intValue != nil }),
        ("number", { $0.intValue != nil || $0.doubleValue != nil }),
        ("string", { $0.stringValue != nil || $0.dataValue != nil }),
        ("array", { $0.arrayValue != nil }),
        ("object", { $0.objectValue != nil }),
    ]

}
