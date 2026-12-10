// The pages of the `git` GraphQL endpoint (task `^21ch58j`): one
// `<Item>Page { items nextCursor total }` type for each list, with the arguments
// `first` and `after` of the Extras conventions (`GraphQLPage`, `ListPaging`).
//
// Two kinds of list give pages:
//
// - A list that a git verb pages itself: the commits of `tools.git.log` and
//   the files of `tools.git.commit`. The cursor is the cursor of the verb
//   (`GitPageCursor`), which holds the sha of the commit, thus a new commit
//   between two calls does not move a page.
// - A list that the endpoint holds whole: the branches, the changed files and
//   the entity changes of a diff. `ListPaging.page(of:id:order:request:)`
//   cuts the page.
//
// The page of a list that the endpoint holds whole has `total`. The page of
// a list that a git verb pages itself has the `total` of the verb: each file of
// a commit, and each commit of a log with no path. A log with a path has a
// null `total`: the count would read the tree diff of each commit.

import Foundation
import FoundationModelsExtras
import Graphiti

/// One page of a list of the `git` endpoint: the `<Item>Page` type.
struct GitGraphPage<Item: Sendable>: Sendable {
    /// The items of the page, in the order of the list.
    let items: [Item]

    /// The cursor of the next page, or `nil` on the last page.
    let nextCursor: String?

    /// The count of the items that match the request (`Page.total`), or
    /// `nil` when the list cannot count them with no extra read: a log with
    /// a path would read the tree diff of each commit.
    let total: Int?
}

extension GitGraphPage {
    /// Cuts one page from a list that the endpoint holds whole.
    ///
    /// - Parameters:
    ///   - items: The list, in its order.
    ///   - arguments: The arguments `first` and `after` of the call.
    ///   - id: Gives the id of an item.
    ///   - order: The order of the list.
    ///   - list: The identity of the list, so that a cursor of another list
    ///     gives `INVALID_CURSOR`.
    /// - Returns: The page.
    /// - Throws: ``PageError`` for a size below 1, or for an `after` that is
    ///   not a cursor of the list.
    static func cut(
        _ items: [Item], arguments: PageArguments, id: (Item) -> String, order: PageOrder<Item>, list: PageList
    ) throws -> GitGraphPage {
        let page = try ListPaging.page(of: items, id: id, order: order, request: arguments.request(), list: list)
        return GitGraphPage(items: page.items, nextCursor: page.nextCursor, total: page.total)
    }

    /// Checks the arguments `first` and `after` of a list that a git verb
    /// pages itself, before the verb reads them.
    ///
    /// The verb gives a correction for a bad size or cursor. The endpoint
    /// gives the coded errors of the Extras pages instead, thus it checks the
    /// two arguments first.
    ///
    /// - Parameters:
    ///   - first: The most items of the page, or `nil` for the default.
    ///   - after: The cursor of the page before, or `nil` for the first page.
    /// - Returns: The cursor of `after`, or `nil` for the first page.
    /// - Throws: ``PageError/pageSizeBelowOne`` for a size below 1, and
    ///   ``PageError/invalidCursor`` for an `after` that is not a cursor of a
    ///   git list.
    static func verbCursor(first: Int?, after: String?) throws -> GitPageCursor? {
        _ = try PageRequest(size: first, cursor: nil)
        guard let after else {
            return nil
        }
        guard let cursor = GitPageCursor(after) else {
            throw PageError.invalidCursor
        }
        return cursor
    }
}

/// The identity of a list of the `git` endpoint whose set of items depends on
/// the arguments of a call, so that a cursor of one call is no cursor of a
/// call with other arguments.
enum GitGraphPageList {
    /// The part of an argument that the call does not give. A given argument
    /// starts with ``givenMark``, thus no value gives this part.
    private static let absentPart = "-"

    /// The mark before the value of a given argument.
    private static let givenMark = "+"

    /// The identity of a list.
    ///
    /// - Parameters:
    ///   - name: The name of the list.
    ///   - arguments: Each argument that changes the set or the order of the
    ///     items, or `nil` for an argument that the call does not give.
    /// - Returns: The identity.
    static func of(_ name: String, arguments: [String?]) -> PageList {
        PageList(name, parts: arguments.map { argument in argument.map { givenMark + $0 } ?? absentPart })
    }
}

extension GitGraphAPI {
    /// The `<Item>Page` type of one item type.
    ///
    /// - Parameters:
    ///   - item: The Swift type of the items.
    ///   - itemType: The GraphQL name of the item type, for example
    ///     `GitCommit`.
    ///   - description: The text of the page type.
    /// - Returns: The type.
    static func pageType<Item: Sendable>(of item: Item.Type, itemType: String, description: String) -> SchemaType {
        Type(GitGraphPage<Item>.self, as: GraphQLPage.typeName(itemType: itemType)) {
            Field(GraphQLPage.itemsField, at: \.items).description("The items of the page, in the order of the list.")
            Field(GraphQLPage.nextCursorField, at: \.nextCursor)
                .description("The cursor of the next page, for the argument after. Null on the last page.")
            Field(GraphQLPage.totalField, at: \.total)
                .description(
                    "The count of the items that match the request, when the list can count them with no extra "
                        + "read. Null when it cannot.")
        }
        .description(description)
    }
}
