// The printed GraphQL text that the composer writes in more than one place.

import GraphQL

extension [Directive] {
    /// The text of the directives, each after a space, for example ` @include(if: $more)`, or the empty text for no
    /// directive.
    var printedText: String {
        map { directive in " " + GraphQL.print(ast: directive) }.joined()
    }
}

extension Array where Element: Node {
    /// The text of the arguments or of the argument definitions between `(` and `)`, with `, ` between two, for
    /// example `(first: 1, after: "2")`, or the empty text for none.
    var printedArgumentList: String {
        isEmpty ? "" : "(" + map { argument in GraphQL.print(ast: argument) }.joined(separator: ", ") + ")"
    }
}
