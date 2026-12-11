// The forms in which a text that cannot be read as JSON or as a GraphQL
// document can name a field of a secret value: for example a `runCode`
// snippet (card ^aa43s01). The suite of the redaction and the suite of the
// inner-call check read the same list.

/// The key forms of a text that give a secret value.
enum SecretKeyForms {
    /// The secret value of each form.
    static let token = MCPSecretValueRefusalTests.token

    /// Texts that give ``token`` under a name of a field of a secret value. None of them is JSON or a GraphQL
    /// document.
    static let texts: [String] = [
        // A computed key.
        #"const input = {["header_secrets"]: [{value: "\#(token)"}]}"#,
        #"const input = {['HeaderSecrets']: [{value: "\#(token)"}]}"#,
        "const input = {[`env_secrets`]: [{value: \"\(token)\"}]}",
        // A key in an assignment, a pair or a call.
        #"input["HeaderSecrets"] ??= [{name: "A", value: "\#(token)"}]"#,
        #"const input = Object.fromEntries([["header_secrets", [{value: "\#(token)"}]]])"#,
        #"input.set("header-secrets", "\#(token)")"#,
        #"Object.defineProperty(input, "env_secrets", {value: "\#(token)"})"#,
        #"$header_secrets ??= "\#(token)""#,
        "$header_secrets=\(token)",
        // A key in a JSON text in a string.
        #"JSON.parse("{\"header_secrets\":[{\"value\":\"\#(token)\"}]}")"#,
        // A key with escapes.
        #"const input = {headerSecrets: "\#(token)"}"#,
        #"const input = {"header\u{53}ecrets": "\#(token)"}"#,
        #"const input = {"\x68eader\x53ecrets": "\#(token)"}"#,
        #"const input = {"header\123ecrets": "\#(token)"}"#,
        #"const input = {"head\erSecrets": "\#(token)"}"#,
        "const input = {\"head\\\nerSecrets\": \"\(token)\"}",
        #"JSON.parse("{\"head\\u0065rSecrets\": \"\#(token)\"}")"#,
        // A key that is joined from string literals.
        #"const input = {["header" + "Secrets"]: "\#(token)"}"#,
        #"const input = {["head" + 'erSecr' + "ets"]: "\#(token)"}"#,
        #"const input = {["head".concat("erSecrets")]: "\#(token)"}"#,
        "const input = {[`head${\"er\"}Secrets`]: \"\(token)\"}",
        // A `$` word that is a part of a name of two words, not a reference of the whole name.
        #"$header.secrets = "\#(token)""#,
        #"$env.secrets = {"K":"\#(token)"}"#,
        "$env-secrets: \(token)",
        "$header secrets: \(token)",
        #"${env} secrets = "\#(token)""#,
        // A `$` variable with the name, that a member, an index or a comment follows.
        #"$env_secrets["API_KEY"] = "\#(token)";"#,
        #"$header_secrets["Authorization"] = "Bearer \#(token)""#,
        #"$envSecret.API_KEY = "\#(token)""#,
        #"$envSecret.push({name:"K", value:"\#(token)"})"#,
        #"let $env_secrets /* the token */ = "\#(token)""#,
        // A name that follows a letter that is not ASCII.
        "请设置header secrets: \(token)",
        "éheader-secrets: \(token)",
        // A name of two words with a full stop or a new line between them, as a key or in quotes.
        "env.secrets: \(token)",
        #"input.set("header.secrets", "\#(token)")"#,
        "header\nsecrets: \(token)",
        // Joined string literals with a comment between them.
        #"({["head" /*a*/ + "erSecrets"]: "\#(token)"})"#,
        "({[\"head\" + // a\n \"erSecrets\"]: \"\(token)\"})",
        // A comment on a line that ends with a carriage return.
        "({[\"head\" + // a\r\n \"erSecrets\"]: \"\(token)\"})",
        // A `//` or a `/*` in a string literal, which starts no comment.
        #"const u = "http://x"; const o = {["head" /*a*/ + "erSecrets"]: "\#(token)"}"#,
        #"const g = "src/*"; const o = {["head" /*a*/ + "erSecrets"]: "\#(token)"}"#,
        // A quote in ordinary text before a comment.
        #"it's: {["head" /*a*/ + "erSecrets"]: "\#(token)"}"#,
        // A dotted name that an index, a member or an assignment follows.
        #"env.secrets["API_KEY"] = "\#(token)""#,
        #"env.secrets.push({value: "\#(token)"})"#,
        #"$header.secrets["Authorization"] = "Bearer \#(token)""#,
        #"env.secrets ??= "\#(token)""#,
        #"env.secrets.api.key = "\#(token)""#,
        // A `$` variable that an assignment follows, after an operator or on the next line.
        #"$env_secrets ||= "\#(token)""#,
        "$env_secrets\n= \"\(token)\"",
        "$env_secrets\n  ||= \"\(token)\"",
        #"($env_secrets)["K"] = "\#(token)""#,
        // A `$` variable with the name, that an assignment or a value follows after a bracket.
        #"($env_secrets) ||= "\#(token)""#,
        #"($env_secrets) ??= "\#(token)""#,
        "$env_secrets\n(\"\(token)\")",
        "[$env_secrets\n] = [\"\(token)\"]",
        // A join of more than one argument.
        #"const input = {["head".concat("er", "Secrets")]: "\#(token)"}"#,
        #"const input = {["hea".concat("de", "rSec", "rets")]: "\#(token)"}"#,
        // A chain of joins, and a joined name that is one argument of a join.
        #"const input = {["head".concat("er").concat("Secrets")]: "\#(token)"}"#,
        #"const input = {[x.concat("abc", "he" + "ad" + "erSecrets")]: "\#(token)"}"#,
        // A `$` variable that another assignment operator, a comment or a template follows.
        #"($env_secrets) %= "\#(token)""#,
        #"($env_secrets) ^= "\#(token)""#,
        #"($env_secrets) /* c */ = "\#(token)""#,
        "$env_secrets\n%= \"\(token)\"",
        "$env_secrets\n`\(token)`",
        // A comment on a line that ends with a line separator of Unicode.
        "({[\"head\" + // a\u{2028} \"erSecrets\"]: \"\(token)\"})",
        // A quote in a regular expression before a `//` in a string literal.
        #"r=/"/;u="http://x";o={["head" /*a*/ + "erSecrets"]:"\#(token)"}"#,
        // A document that does not parse.
        #"mutation { addMCPServer(input: {id: "x", HeaderSecrets,: [{value: "\#(token)"}]"#,
        "mutation { addMCPServer(input: {header_secrets #c\n : [{value: \"\(token)\"}]",
        #"add --header-secrets 'Authorization: \#(token)'"#,
    ]
}
