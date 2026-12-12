// `PageFileName` — the name of the file of a downloaded page.
//
// The name tells a person and a model what the file holds: the host and the
// path of the URL as a slug, then the number of the page in its session, then
// the extension of the form of the content.
//
// `docs.swift.org/swift-book/index.html` read as markdown in the third read of
// a session is `docs-swift-org-swift-book-index-html-3.md`.

import Foundation

/// Makes the file name of a page.
enum PageFileName {
    /// The separator of the parts of a name, and of the words of a slug.
    private static let separator: Character = "-"

    /// The slug of a URL that has no host and no path.
    private static let emptySlug = "page"

    /// The longest name of a file in a folder, in bytes: the `NAME_MAX` of the
    /// system. A slug leaves room for the rest of the name.
    private static let longestName = Int(NAME_MAX)

    /// The name of the file of a page.
    ///
    /// - Parameters:
    ///   - url: The URL that the read asked for.
    ///   - number: The number of the page in its session. It makes the names
    ///     of two reads of one URL different.
    ///   - extension: The extension, with no dot.
    /// - Returns: The name. It has only ASCII letters, digits and `-`, then
    ///   the extension, and it is not longer than the system allows.
    static func make(for url: URL, number: Int, extension: String) -> String {
        let tail = "\(separator)\(number).\(`extension`)"
        let room = max(longestName - tail.utf8.count, 1)
        let slug = slug(of: url).prefix(room)
        return slug.trimmingCharacters(in: CharacterSet(charactersIn: String(separator))) + tail
    }

    /// The host and the path of a URL as one slug: lower case, each run of
    /// characters that are not ASCII letters or digits is one `-`.
    ///
    /// - Parameter url: The URL.
    /// - Returns: The slug, or ``emptySlug``.
    private static func slug(of url: URL) -> String {
        let words = ((url.host() ?? "") + url.path()).lowercased()
            .split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
        return words.isEmpty ? emptySlug : words.joined(separator: String(separator))
    }
}

extension WebPageFormat {
    /// The extension of the page file of this format.
    ///
    /// The markdown and the text formats are `md` and `txt`. The raw format is
    /// the decoded body, thus its extension follows the media type of the
    /// body: `html`, `json`, `xml`, or `txt` for other text.
    ///
    /// - Parameter contentType: The media type of the body, in lower case.
    /// - Returns: The extension, with no dot.
    func fileExtension(forContentType contentType: String) -> String {
        switch self {
        case .markdown: "md"
        case .text: "txt"
        case .raw: Self.rawExtension(forContentType: contentType)
        }
    }

    /// The extension of a raw page.
    ///
    /// - Parameter contentType: The media type of the body, in lower case.
    /// - Returns: The extension, with no dot.
    private static func rawExtension(forContentType contentType: String) -> String {
        if WebPageReader.htmlMediaTypes.contains(contentType) { return "html" }
        if contentType.hasSuffix("json") { return "json" }
        if contentType.hasSuffix("xml") { return "xml" }
        return "txt"
    }
}
