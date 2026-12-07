// `MCPServerFinding` — the finding of a stored MCP server that breaks a rule
// of the registry, as a catalog diagnostic of the `mcpServers` tool and
// endpoint.

import Foundation
import FoundationModelsExtras

/// The finding of a stored server that breaks a rule of the registry, as a
/// catalog diagnostic.
struct MCPServerFinding {
    /// The code of the finding.
    let code: String

    /// The severity of the finding.
    let severity: CatalogDiagnostic.Severity

    /// The text of the finding.
    let message: String

    /// Makes the finding of an error of the rules.
    ///
    /// - Parameter error: The error of the check.
    init(_ error: any Error) {
        message = "\(error)"
        guard let error = error as? MCPServerRegistryError else {
            code = "INVALID_MCP_SERVER"
            severity = .error
            return
        }
        switch error {
        case .invalidName: (code, severity) = ("INVALID_NAME", .error)
        case .reservedName: (code, severity) = ("RESERVED_NAME", .error)
        case .relativeCommand: (code, severity) = ("RELATIVE_COMMAND", .error)
        case .invalidURL: (code, severity) = ("INVALID_URL", .error)
        case .literalSecret: (code, severity) = ("LITERAL_SECRET", .warning)
        default: (code, severity) = ("INVALID_MCP_SERVER", .error)
        }
    }

    /// The finding as a diagnostic of one server.
    ///
    /// - Parameter name: The name of the server.
    /// - Returns: The diagnostic, with no path: the servers are a list of the
    ///   settings, not files.
    func diagnostic(of name: String) -> CatalogDiagnostic {
        CatalogDiagnostic(code: code, severity: severity, id: ToolkitID(name), path: nil, message: message)
    }
}
