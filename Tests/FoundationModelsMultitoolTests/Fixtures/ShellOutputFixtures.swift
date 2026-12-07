import Foundation

@testable import FoundationModelsMultitool

extension ShellState {
    /// Writes lines as the output of a command, the same way as the runner
    /// does: each `stdout` line, and then each `stderr` line.
    ///
    /// - Parameters:
    ///   - commandID: The completion token of a command that started.
    ///   - stdout: The standard-output lines.
    ///   - stderr: The standard-error lines.
    /// - Throws: `ShellStateError.unknownCommand` for a token no command
    ///   started under, or the error of the write.
    func appendLines(commandID: String, stdout: [String] = [], stderr: [String] = []) throws {
        guard let output = record(commandID: commandID)?.output else {
            throw ShellStateError.unknownCommand(commandID)
        }
        for (lines, stream) in [(stdout, ShellOutputStream.stdout), (stderr, .stderr)] where !lines.isEmpty {
            try output.append(Array(lines.map { $0 + "\n" }.joined().utf8), from: stream)
        }
        outputGrew(commandID: commandID)
    }
}
