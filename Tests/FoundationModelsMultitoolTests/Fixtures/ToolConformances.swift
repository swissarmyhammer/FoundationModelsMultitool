import Foundation
import MachO

/// Reads the types that conform to the `Tool` protocol from the records of the
/// Swift runtime in the test process.
///
/// The compiler writes one conformance record for each type and each protocol
/// that the type conforms to, also when the type names only a protocol that
/// refines `Tool`, when an extension adds the conformance, and for a private or
/// generic type. So this needs no list of protocols and no read of the sources.
/// It reads only the names in the records, and it makes no type.
enum ToolConformances {
    /// The names of the types of a module that conform to `Tool` of
    /// FoundationModels.
    ///
    /// - Parameter module: The name of the module.
    /// - Returns: The names, with no module and no outer type.
    static func typeNames(in module: String) -> Set<String> {
        Set((0..<_dyld_image_count()).flatMap { image in conformances(ofImage: image) }
            .filter { $0.protocolName == ContextName(module: "FoundationModels", name: "Tool") }
            .filter { $0.typeName.module == module }
            .map(\.typeName.name))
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
            // The record has the protocol, the type, the witness table and the
            // flags. Bits 3 to 5 of the flags are the kind of the reference to
            // the type: 0 is a pointer, and 1 is a pointer to a pointer.
            let flags = (record + 3 * fieldSize).loadUnaligned(as: UInt32.self)
            let typeField = record + fieldSize
            let type: UnsafeRawPointer? =
                switch flags >> 3 & 7 {
                case 0: relativeTarget(of: typeField)
                case 1: relativeTarget(of: typeField).loadUnaligned(as: UnsafeRawPointer?.self)
                default: nil
                }
            guard let typeName = type.flatMap(name(ofContext:)),
                let protocolName = indirectTarget(of: record).flatMap(name(ofContext:))
            else { return nil }
            return (typeName, protocolName)
        }
    }

    /// The name of a type or a protocol.
    ///
    /// - Parameter context: The context descriptor: the flags, the parent and
    ///   the name.
    /// - Returns: The name, or `nil` for a context with no module.
    private static func name(ofContext context: UnsafeRawPointer) -> ContextName? {
        var module = context
        while !isModule(module) {
            guard let parent = indirectTarget(of: module + fieldSize) else { return nil }
            module = parent
        }
        return ContextName(module: text(ofContext: module), name: text(ofContext: context))
    }

    /// Tells if a context descriptor is the descriptor of a module: the kind in
    /// the low five bits of its flags is 0.
    ///
    /// - Parameter context: The context descriptor.
    /// - Returns: `true` for a module.
    private static func isModule(_ context: UnsafeRawPointer) -> Bool {
        context.loadUnaligned(as: UInt32.self) & 0x1F == 0
    }

    /// The name field of the context descriptor of a module, a type or a
    /// protocol.
    ///
    /// - Parameter context: The context descriptor.
    /// - Returns: The name.
    private static func text(ofContext context: UnsafeRawPointer) -> String {
        String(cString: relativeTarget(of: context + 2 * fieldSize).assumingMemoryBound(to: CChar.self))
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
        let target = field + (offset & ~1)
        return offset & 1 == 0 ? target : target.loadUnaligned(as: UnsafeRawPointer?.self)
    }
}
