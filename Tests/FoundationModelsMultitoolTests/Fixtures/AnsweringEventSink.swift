import FoundationModelsExtras

/// A sink that answers each question of its run at once, on the run plane of
/// the run, and records each question it got.
///
/// The answer comes from the sink, thus a question that reaches the run ends
/// with no step of the test. A question that does not reach the run ends some
/// other way, for example with a cancel. Thus the test only awaits the call,
/// and no wait of the test can stay open.
actor AnsweringEventSink: OperationEventSink {
    /// The run plane the sink answers on.
    private let runPlane: RunPlane

    /// The answer each question gets.
    private let response: ElicitationResponse

    /// Each question this sink got, in arrival order.
    private(set) var questions: [ElicitationRequest] = []

    /// The Needs Input items of the run plane at each question that this sink
    /// got, before the sink answered it. The run plane opens a question
    /// before it posts the question, thus each question that reached this
    /// sink is an item here.
    private(set) var itemsAtQuestions: [PendingElicitation] = []

    /// Makes a sink that answers each question on `runPlane` with
    /// `response`.
    ///
    /// - Parameters:
    ///   - runPlane: The run plane of the run of the sink.
    ///   - response: The answer each question gets.
    init(answeringOn runPlane: RunPlane, with response: ElicitationResponse) {
        self.runPlane = runPlane
        self.response = response
    }

    /// Records the question that `event` carries and the items of the run
    /// plane, and answers the question. An event that carries no question is
    /// ignored.
    ///
    /// - Parameter event: The posted event.
    func post(event: OperationEvent) async {
        guard let question = event.elicitation else { return }
        questions.append(question)
        itemsAtQuestions += await runPlane.pendingElicitations()
        _ = await runPlane.respond(elicitationId: question.elicitationId, response)
    }
}
