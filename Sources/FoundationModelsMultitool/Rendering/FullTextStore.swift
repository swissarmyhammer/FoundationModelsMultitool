import Synchronization
import ULID

/// The full text of each `runCode` result that the budget of the model cut.
///
/// A snippet reads a text with the `fullText(id)` global. The mark of the cut
/// gives the id to the model.
///
/// **What frees the memory.** The store belongs to the `RegistryHolder` of one
/// session. Only the tools of the session and its `RegistryStaging` hold that
/// box. Thus the texts go away when the session ends and the host releases
/// them. The store has no limit
/// on the count or on the size: a removed text would be a silent loss. Only a
/// cut text goes in, and the rest of a text that the store already has does
/// not go in again.
///
/// **After a restart of the process** the store is empty. An id is a ULID, thus
/// an old id never finds another text, and `fullText(id)` throws an error that
/// says that the text is gone.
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
    private let texts = Mutex<[String: String]>([:])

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
