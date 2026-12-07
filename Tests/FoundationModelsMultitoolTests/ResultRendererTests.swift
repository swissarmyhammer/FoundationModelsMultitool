import Testing

@testable import FoundationModelsMultitool

/// M5 coverage for `ResultRenderer`: turning an `InterpreterResult` (or a
/// thrown `InterpreterError`) into the text handed back to the model —
/// the return value, the console output, and repairable-error rendering
/// that preserves a `ToolInvoker` validation
/// error's field/constraint text. No model is needed for any of this;
/// `JSCInterpreter` (M1) supplies real `InterpreterResult`/`InterpreterError`
/// values so the exception-fidelity test is a genuine round trip, not a
/// hand-built stand-in.
@Suite("ResultRenderer")
struct ResultRendererTests {
    // MARK: - Clean run: return-value-only, no error scaffolding

    @Test("a clean run with no console output renders return-value-only")
    func cleanRunRendersReturnValueOnly() {
        let result = InterpreterResult(returnValue: .object(["tempC": .number(20)]), consoleLines: [])

        let rendered = ResultRenderer.render(result)

        #expect(rendered == "{\"tempC\":20}")
        #expect(!rendered.lowercased().contains("error"))
        #expect(!rendered.lowercased().contains("fix"))
        #expect(!rendered.lowercased().contains("retry"))
    }

    // MARK: - No limit

    /// The host owns the limit of the text that a model reads, and
    /// `RunCodeBudgetTests` covers it.
    @Test("the renderer gives a long return value and a long console output in full")
    func longTextsAreWhole() {
        let long = String(repeating: "a", count: 10_000)

        let rendered = ResultRenderer.render(InterpreterResult(returnValue: .string(long), consoleLines: [long]))

        #expect(rendered == "\"\(long)\"" + ResultRenderer.consoleSectionSeparator + long)
    }

    // MARK: - Console output

    @Test("console output is appended after the return value")
    func consoleOutputIsAppendedAfterReturnValue() {
        let result = InterpreterResult(returnValue: .number(1), consoleLines: ["first", "second"])

        let rendered = ResultRenderer.render(result)

        #expect(rendered.contains("1"))
        #expect(rendered.contains("first"))
        #expect(rendered.contains("second"))
        // The return value appears before the console output.
        let returnRange = rendered.range(of: "1")
        let consoleRange = rendered.range(of: "first")
        #expect(returnRange != nil && consoleRange != nil)
        if let returnRange, let consoleRange {
            #expect(returnRange.lowerBound < consoleRange.lowerBound)
        }
    }

    // MARK: - Repairable errors

    @Test("an InterpreterError renders as a repairable error with an instruction to retry")
    func interpreterErrorRendersAsRepairableError() {
        let error = InterpreterError(kind: .exception, message: "boom", line: 3)

        let rendered = ResultRenderer.render(error)

        #expect(rendered.contains("boom"))
        #expect(rendered.contains("3"))
        #expect(rendered.lowercased().contains("fix"))
        #expect(rendered.lowercased().contains("retry") || rendered.lowercased().contains("again"))
    }

    @Test("a ToolInvoker validation error's field and constraint text survive rendering intact")
    func toolInvokerValidationErrorFieldTextSurvivesRendering() async throws {
        // Mirrors the real pipeline exactly: `JSCInterpreter.install` wraps
        // any thrown Swift error (here, a `ToolInvokerError` a host function
        // representing a wrapped tool would throw) as a JS exception whose
        // message is `"<hostFunctionName>: \(error)"`, which JSC then
        // surfaces back out as an `InterpreterError`. So this is a genuine
        // round trip through the real interpreter, not a hand-built stand-in.
        let interpreter = JSCInterpreter()
        let failingTool = HostFunction(name: "getWeather") { _ in
            throw ToolInvokerError(
                kind: .missingRequiredField,
                field: "city",
                message: "Tool \"getWeather\" is missing its required argument \"city\"."
            )
        }

        var caught: InterpreterError?
        do {
            _ = try await interpreter.run(code: "return getWeather({});", installing: [failingTool])
        } catch let error as InterpreterError {
            caught = error
        }
        let interpreterError = try #require(caught)

        let rendered = ResultRenderer.render(interpreterError)

        #expect(rendered.contains("city"))
        #expect(rendered.contains("Tool \"getWeather\" is missing its required argument \"city\"."))
        #expect(rendered.lowercased().contains("fix"))
    }
}
