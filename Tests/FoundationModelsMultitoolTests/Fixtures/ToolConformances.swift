import Foundation
import FoundationModels
import MachO

/// Reads the types that conform to the `Tool` protocol from the records of the
/// Swift runtime in the test process.
///
/// The compiler writes one conformance record for each type and each protocol
/// that the type conforms to, also when the type names only a protocol that
/// refines `Tool`, when an extension adds the conformance, and for a private or
/// generic type. So this needs no list of protocols and no read of the sources.
/// It reads only the names in the records, and it makes no type.
///
/// A subclass of a tool class has no record of its own, because it inherits the
/// conformance. The sources of this package have no such class.
enum ToolConformances {
    /// The names of the types of a module that conform to `Tool` of
    /// FoundationModels.
    ///
    /// - Parameter module: The name of the module.
    /// - Returns: The names, with each outer type and with no module, as
    ///   ``typeName(of:)`` gives them.
    static func typeNames(in module: String) -> Set<String> {
        Set((0..<_dyld_image_count()).flatMap { image in conformances(ofImage: image) }
            .filter { $0.protocolName == ContextName(module: "FoundationModels", name: "Tool") }
            .filter { $0.typeName.module == module }
            .map(\.typeName.name))
    }

    /// The name of the type of a tool, with each outer type, and with no module
    /// and no generic argument.
    ///
    /// - Parameter tool: The tool.
    /// - Returns: The name.
    static func typeName(of tool: any Tool) -> String {
        String(reflecting: type(of: tool)).replacing(#/\(unknown context at [^)]*\)\./#, with: "")
            .prefix { $0 != "<" }.split(separator: ".").dropFirst().joined(separator: ".")
    }

    /// The name of a type or a protocol, with the name of its module.
    private struct ContextName: Equatable {
        /// The name of the module.
        let module: String

        /// The name of the type or the protocol.
        let name: String
    }

    /// The size of one relative pointer and of one field of a record.
    private static let fieldSize = MemoryLayout<Int32>.size

    /// The fields of a conformance record, in their order.
    private enum RecordField: Int {
        case conformedProtocol, type, witnessTable, flags
    }

    /// The fields at the start of a context descriptor, in their order.
    private enum ContextField: Int {
        case flags, parent, name
    }

    /// The kinds of the reference to the type of a conformance record.
    private enum TypeReference: UInt32 {
        /// A relative pointer to the type.
        case direct

        /// A relative pointer to the pointer to the type.
        case indirect

        /// The first bit of the kind in the flags of the record.
        static let shift: UInt32 = 3

        /// The bits of the kind, after the shift.
        static let mask: UInt32 = 0b111
    }

    /// The kinds of a context descriptor, in the low bits of its flags.
    private enum ContextKind {
        /// The bits of the kind.
        static let mask: UInt32 = 0b1_1111

        /// A module.
        static let module: UInt32 = 0

        /// The contexts with a name that is in the name of a type: the
        /// protocols, the classes, the structs and the enums.
        static let named: Set<UInt32> = [3, 16, 17, 18]
    }

    /// The low bit of a relative pointer, which is 1 for an indirect pointer.
    private static let indirectBit = 1

    /// The address of a field.
    ///
    /// - Parameters:
    ///   - field: The index of the field.
    ///   - start: The start of the record or of the descriptor.
    /// - Returns: The address.
    private static func address<Field: RawRepresentable<Int>>(
        of field: Field, in start: UnsafeRawPointer
    ) -> UnsafeRawPointer {
        start + field.rawValue * fieldSize
    }

    /// The conformance records of one loaded image.
    ///
    /// - Parameter index: The index of the image.
    /// - Returns: The names of the type and the protocol of each record.
    private static func conformances(
        ofImage index: UInt32
    ) -> [(typeName: ContextName, protocolName: ContextName)] {
        var size: UInt = 0
        guard let header = _dyld_get_image_header(index) else { return [] }
        let start = header.withMemoryRebound(to: mach_header_64.self, capacity: 1) { header in
            getsectiondata(header, "__TEXT", "__swift5_proto", &size)
        }
        guard let start else { return [] }
        return stride(from: 0, to: Int(size), by: fieldSize).compactMap { offset in
            let record = relativeTarget(of: UnsafeRawPointer(start) + offset)
            let flags = address(of: RecordField.flags, in: record).loadUnaligned(as: UInt32.self)
            let typeTarget = relativeTarget(of: address(of: RecordField.type, in: record))
            let type: UnsafeRawPointer? =
                switch TypeReference(rawValue: flags >> TypeReference.shift & TypeReference.mask) {
                case .direct: typeTarget
                case .indirect: typeTarget.loadUnaligned(as: UnsafeRawPointer?.self)
                case nil: nil
                }
            let conformedProtocol = indirectTarget(of: address(of: RecordField.conformedProtocol, in: record))
            guard let typeName = type.flatMap(name(ofContext:)),
                let protocolName = conformedProtocol.flatMap(name(ofContext:))
            else { return nil }
            return (typeName, protocolName)
        }
    }

    /// The name of a type or a protocol.
    ///
    /// - Parameter context: The context descriptor.
    /// - Returns: The name with each outer type, or `nil` for a context with no
    ///   module.
    private static func name(ofContext context: UnsafeRawPointer) -> ContextName? {
        var names: [String] = []
        var current = context
        while true {
            let kind =
                address(of: ContextField.flags, in: current).loadUnaligned(as: UInt32.self) & ContextKind.mask
            if kind == ContextKind.module {
                return ContextName(module: text(ofContext: current), name: names.joined(separator: "."))
            }
            if ContextKind.named.contains(kind) {
                names.insert(text(ofContext: current), at: 0)
            }
            guard let parent = indirectTarget(of: address(of: ContextField.parent, in: current)) else { return nil }
            current = parent
        }
    }

    /// The name field of the context descriptor of a module, a type or a
    /// protocol.
    ///
    /// - Parameter context: The context descriptor.
    /// - Returns: The name.
    private static func text(ofContext context: UnsafeRawPointer) -> String {
        let name = relativeTarget(of: address(of: ContextField.name, in: context))
        return String(cString: name.assumingMemoryBound(to: CChar.self))
    }

    /// The target of a relative pointer.
    ///
    /// - Parameter field: The address of the pointer.
    /// - Returns: The target.
    private static func relativeTarget(of field: UnsafeRawPointer) -> UnsafeRawPointer {
        field + Int(field.loadUnaligned(as: Int32.self))
    }

    /// The target of a relative pointer that can be indirect: when its low bit
    /// is 1, the pointer names the place of the pointer to the target.
    ///
    /// - Parameter field: The address of the pointer.
    /// - Returns: The target, or `nil` for none.
    private static func indirectTarget(of field: UnsafeRawPointer) -> UnsafeRawPointer? {
        let offset = Int(field.loadUnaligned(as: Int32.self))
        guard offset != 0 else { return nil }
        let target = field + (offset & ~indirectBit)
        return offset & indirectBit == 0 ? target : target.loadUnaligned(as: UnsafeRawPointer?.self)
    }
}
