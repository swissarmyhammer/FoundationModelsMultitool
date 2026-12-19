// `FieldChange` — the change of one field of an update: keep the field, or set
// it to a value. An input of a client (an operation or a mutation) gives an
// optional field, where a value that is not given keeps the field; the edge
// resolves it to a `FieldChange`, so an update holds no `nil` with a meaning.

/// The change of one field of an update.
public enum FieldChange<Value> {
    /// The field keeps its value.
    case keep

    /// The field gets the value.
    case set(Value)

    /// The change of a field of an input, where a value that is not given keeps the field.
    ///
    /// - Parameter given: The value of the input, or `nil` when the input does not give it.
    public init(_ given: Value?) {
        self = given.map(Self.set) ?? .keep
    }

    /// The value of the field after the change.
    ///
    /// - Parameter current: The value of the field before the change.
    /// - Returns: The value of ``set(_:)``, or `current` for ``keep``.
    public func resolved(keeping current: Value) -> Value {
        switch self {
        case .keep: current
        case .set(let value): value
        }
    }

    /// The change with its value transformed: a check or a conversion of the value that a change sets.
    ///
    /// - Parameter transform: Transforms the value of ``set(_:)``.
    /// - Returns: ``set(_:)`` with the transformed value, or ``keep``.
    /// - Throws: What `transform` throws.
    public func map<Transformed>(
        _ transform: (Value) throws -> Transformed
    ) rethrows -> FieldChange<Transformed> {
        switch self {
        case .keep: .keep
        case .set(let value): .set(try transform(value))
        }
    }

    /// True when the change sets the field.
    public var isSet: Bool {
        switch self {
        case .keep: false
        case .set: true
        }
    }
}

extension FieldChange: Equatable where Value: Equatable {}

extension FieldChange: Sendable where Value: Sendable {}
