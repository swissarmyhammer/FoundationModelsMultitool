// `SuggestionList` — the size of a list of names that a hint or a refusal
// gives a model.
//
// The source is the rule of the user (2026-12-07, card
// 01M988B2M8R3ZCWRV2Z9W21DQJ, the contract TestudoApp 83eb5bfb, the search
// section): each list that goes to a model or a client gives pages of 10. A
// hint shows the first page. A hint that cuts the list says how many names it
// does not show, or points at a search that gives the rest.

/// The size of a list of suggested names.
enum SuggestionList {
    /// The count of names on one page: 10, the page of the rule of the user —
    /// see the header of this file.
    static let pageSize = 10
}
