import Synchronization
import ULID

/// The full text of each `runCode` result that the budget of the model cut.
///
/// A snippet reads a text with the `fullText(id)` global. The mark of the cut
/// gives the id to the model.
///
/// **What frees the memory.** The `runCode` tool of a session holds the store.
/// Thus the texts go away when the session ends and the host releases its
/// tools. The store has no limit on the count or on the size: a removed text
/// would be a silent loss. Only a cut text goes in, and the rest of a text that
/// the store already has does not go in again.
///
/// **A fork of a session** has a store of its own (`MultiTool.forked()`). It
/// starts with the texts of that moment, because the copied transcript has their
/// marks. After the fork, neither session reads a new text of the other. There
/// are two cases with another rule:
///
/// - The host gives new tools to the fork (the `surface` of
///   FoundationModelsRouter). The store of the fork is then empty, and a mark in
///   the copied transcript finds no text.
/// - A fork of a fork with no `surface`. Router makes its tools from the tools of
///   the first session again. Thus the second fork can read each text that the
///   first session has at that moment, also a text from after the first fork. It
///   cannot read the texts that the first fork made.
///
/// **A new `runCode` tool** has an empty store, also when the session and its
/// transcript are not new. The host makes one after a restart of the process, and
/// when it closes a session and opens it again in the same process. An id is a
/// ULID, thus an old id never finds another text. `fullText(id)` then throws an
/// error that names no cause, because the store cannot know the cause.
final class FullTextStore: Sendable {
    /// A text of one result, and where it is in a text of the store.
    struct Source: Sendable {
        /// The id of the full text.
        let id: String

        /// The full text.
        let text: String

        /// Where the text of the result starts in ``text``, in UTF-16 units.
        let offset: Int
    }

    /// The texts by id.
    private let texts: Mutex<[String: String]>

    /// Makes a store.
    ///
    /// - Parameter texts: The first texts, by id.
    private init(texts: [String: String]) {
        self.texts = Mutex(texts)
    }

    /// Makes an empty store.
    convenience init() {
        self.init(texts: [:])
    }

    /// Makes a new store with the texts that this store has now. A later text of
    /// one of the two stores is not in the other.
    ///
    /// - Returns: The new store.
    func copy() -> FullTextStore {
        FullTextStore(texts: texts.withLock { $0 })
    }

    /// Finds the source of a text: the text of the store that ends with it, or
    /// the text itself with a new id.
    ///
    /// A snippet that reads the rest of a cut text returns the end of a text
    /// that the store has. The next cut then names the same id, with the offset
    /// in the same text, and the store keeps no second copy.
    ///
    /// - Parameter text: The text of a result.
    /// - Returns: The source. The store does not keep a new text before
    ///   ``keep(_:)``.
    func source(of text: String) -> Source {
        let known = texts.withLock { texts in
            texts.first { _, kept in
                kept.utf8.count >= text.utf8.count
                    && kept.utf8.suffix(text.utf8.count).elementsEqual(text.utf8)
            }
        }
        guard let known else { return Source(id: ULID().ulidString, text: text, offset: 0) }
        return Source(id: known.key, text: known.value, offset: known.value.utf16.count - text.utf16.count)
    }

    /// Keeps the full text of a result that was cut.
    ///
    /// - Parameter source: The source of the cut text.
    func keep(_ source: Source) {
        texts.withLock { $0[source.id] = source.text }
    }

    /// Reads one full text.
    ///
    /// - Parameter id: The id from the mark of the cut.
    /// - Returns: The text, or `nil` when the store does not have it.
    func text(withID id: String) -> String? {
        texts.withLock { $0[id] }
    }
}
