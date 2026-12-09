// The field `total` of each page type of the endpoints of this package
// (Extras `GraphQLPage.totalField`, paging 0ccc52d): the count of the items
// of the whole list after the filter, not of the page.

/// The one text of the field `total` of a page.
enum PageTotal {
    /// The description of the field `total`.
    static let text =
        "The number of the items of the whole list after the filter, not of this page, or null when the list does "
        + "not count them."
}
