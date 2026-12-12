// The one decode of JSON text into a `Map` of GraphQL (card ^pv9dcj6).
//
// `Map.init(from:)` of GraphQL 4.4.0 decodes each object two times: first as
// `[String: Map]`, whose result it drops, then key by key. So an object that is
// `n` levels deep costs 2 to the power of `n` decodes: 200 bytes of JSON that
// are 30 levels deep take about a billion. This decode reads each value one
// time. Do not decode a `Map` in another way.
//
// It calls itself for each level of the JSON. It reads text that this package
// writes or that its package endpoints answer, and no text of a model or of a
// client.

import Foundation
import GraphQL

extension Map {
    /// Decodes JSON in a time that grows with its size, not with 2 to the power of its depth.
    ///
    /// It calls itself for each level of the JSON. It reads text that this package writes or that its package
    /// endpoints answer, and no text of a model or of a client.
    ///
    /// This moves to FoundationModelsExtras; it is removed here then.
    ///
    /// - Parameter data: The JSON, as UTF-8.
    /// - Returns: The value. The keys of an object are in the order that the decoder of JSON gives them.
    /// - Throws: The error of the JSON decoder.
    public static func decodingJSON(_ data: Data) throws -> Map {
        try JSONDecoder().decode(OnceDecodedJSON.self, from: data).value
    }
}

/// A JSON value whose decode reads each value one time.
private struct OnceDecodedJSON: Decodable {
    /// The value.
    let value: Map

    /// Decodes one value.
    ///
    /// - Parameter decoder: The decoder of the value.
    /// - Throws: The error of the decoder.
    init(from decoder: any Decoder) throws {
        // A string is a coding key (a conformance of GraphQL). Only an object gives a keyed container, and the pattern
        // gives the empty object of a `Map`.
        if let object = try? decoder.container(keyedBy: String.self), case .dictionary(var fields) = [:] as Map {
            for key in object.allKeys {
                fields[key.stringValue] = try object.decode(OnceDecodedJSON.self, forKey: key).value
            }
            value = .dictionary(fields)
            return
        }
        let single = try decoder.singleValueContainer()
        if single.decodeNil() {
            value = .null
        } else if let bool = try? single.decode(Bool.self) {
            value = .bool(bool)
        } else if let number = try? single.decode(Double.self) {
            value = Map(number)
        } else if let text = try? single.decode(String.self) {
            value = .string(text)
        } else {
            value = .array(try single.decode([OnceDecodedJSON].self).map(\.value))
        }
    }
}
