import Foundation
import FoundationModels
import MachO

/// Reads the types that conform to the `Tool` protocol from the records of the
/// Swift runtime in the test process. It needs no list of protocols and no read
/// of the sources, and it makes no type.
///
/// It finds each struct and each enum of a module that conforms to `Tool`: also
/// a generic, nested or private type, a type whose conformance is in an
/// extension or has a condition, and a type that names only a protocol that
/// refines `Tool`. It also finds a class and an actor of the module that
/// conforms by itself (``ConformingType/isClass``), and the check of the tool
/// types fails for it.
///
/// It does not find these two forms, and the sources of this package have
/// neither of them today:
///
/// - A type of another module that gets its conformance in our module. Its
///   record is there, but its type is not a type of our module.
/// - A subclass of a tool class of another module. It inherits the conformance
///   and has no record, so the failure for a class does not find it.
///
/// The identity of a type is the address of its type descriptor. A conformance
/// record points to the descriptor, and the metadata of each struct and each
/// enum points to the same one. The address is the same for each form of a
/// generic type, and it is different for two types with the same name. A name is
/// only for the message of a failure.
enum ToolConformances {
    /// A type with a conformance record for `Tool`.
    struct ConformingType {
        /// The address of the type descriptor: the identity of the type.
        let descriptor: UnsafeRawPointer

        /// The name of the type, with no outer type, for a message.
        let name: String

        /// True for a class and for an actor.
        let isClass: Bool
    }

    /// The types of a module that conform to `Tool` of FoundationModels.
    ///
    /// - Parameter module: The name of the module.
    /// - Returns: The types.
    static func types(in module: String) -> [ConformingType] {
        (0..<_dyld_image_count()).flatMap { image in conformances(ofImage: image) }
            .filter { name(ofContext: $0.conformedProtocol) == ContextName(module: "FoundationModels", name: "Tool") }
            .compactMap { conformance in
                guard let name = name(ofContext: conformance.type), name.module == module else { return nil }
                return ConformingType(
                    descriptor: conformance.type, name: name.name,
                    isClass: kind(ofContext: conformance.type) == ContextKind.classType)
            }
    }

    /// The address of the type descriptor of a type.
    ///
    /// - Parameter type: The type.
    /// - Returns: The address, or `nil` for a type that is not a struct or an
    ///   enum.
    static func descriptor(of type: any Any.Type) -> UnsafeRawPointer? {
        let metadata = unsafeBitCast(type, to: UnsafePointer<ValueMetadata>.self)
        guard ValueMetadata.kinds.contains(metadata.pointee.kind) else { return nil }
        return metadata.pointee.descriptor
    }

    /// The start of the metadata of a struct or an enum.
    private struct ValueMetadata {
        /// The kinds of the metadata of a struct and of an enum.
        static let kinds: Set<Int> = [structKind, enumKind]

        /// The kind of a struct.
        private static let structKind = 0x200

        /// The kind of an enum.
        private static let enumKind = 0x201

        /// The kind of the metadata.
        let kind: Int

        /// The type descriptor.
        let descriptor: UnsafeRawPointer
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

        /// A class or an actor.
        static let classType: UInt32 = 16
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
    /// - Returns: The context descriptors of the type and of the protocol of
    ///   each record.
    private static func conformances(
        ofImage index: UInt32
    ) -> [(type: UnsafeRawPointer, conformedProtocol: UnsafeRawPointer)] {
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
            guard let type, let conformedProtocol else { return nil }
            return (type, conformedProtocol)
        }
    }

    /// The kind of a context descriptor.
    ///
    /// - Parameter context: The context descriptor.
    /// - Returns: The kind.
    private static func kind(ofContext context: UnsafeRawPointer) -> UInt32 {
        address(of: ContextField.flags, in: context).loadUnaligned(as: UInt32.self) & ContextKind.mask
    }

    /// The name of a type or a protocol.
    ///
    /// - Parameter context: The context descriptor.
    /// - Returns: The name with no outer type, or `nil` for a context with no
    ///   module.
    private static func name(ofContext context: UnsafeRawPointer) -> ContextName? {
        var module = context
        while kind(ofContext: module) != ContextKind.module {
            guard let parent = indirectTarget(of: address(of: ContextField.parent, in: module)) else { return nil }
            module = parent
        }
        return ContextName(module: text(ofContext: module), name: text(ofContext: context))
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
