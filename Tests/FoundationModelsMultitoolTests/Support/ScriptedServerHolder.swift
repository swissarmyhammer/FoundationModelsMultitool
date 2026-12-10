// `ScriptedServerHolder` — keeps each `ScriptedServer` that a transport
// factory of a test built alive for the life of the test.

import MCPTestServer

/// Keeps every `ScriptedServer` a factory built alive for the life of a test
/// — the method handlers of a scripted server capture `self` weakly, so a
/// server released after connect answers nothing.
actor ScriptedServerHolder {
    /// The servers retained so far.
    private var servers: [ScriptedServer] = []

    /// The servers retained so far, in the order of the retains.
    var retained: [ScriptedServer] {
        servers
    }

    /// Retains `server`.
    ///
    /// - Parameter server: The server to keep alive.
    func retain(_ server: ScriptedServer) {
        servers.append(server)
    }

    /// Makes a new scripted server with the echo tool, and retains it.
    ///
    /// - Returns: The server, not yet started.
    func makeEchoServer() async -> ScriptedServer {
        let server = ScriptedServer()
        await server.addTool(ScriptedServer.echoTool())
        servers.append(server)
        return server
    }
}
