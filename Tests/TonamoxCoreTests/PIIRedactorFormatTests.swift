import Foundation
import Testing
@testable import TonamoxCore

/// Samples are invented and joined from pieces, so no scanner takes them for real keys.
@Suite struct PIIRedactorFormatTests {
    private static let body = "a1B2c3D4e5F6g7H8i9J0k1L2m3N4o5P6"
    private static let keyLine = "MIIE" + String(repeating: "aB3dE5gH7jK9", count: 5)
    private static let lastLine = "Zz9yXx8w=="

    private static func marker(_ edge: String, _ kind: String = "PRIVATE KEY") -> String {
        "-----" + edge + " " + kind + "-----"
    }

    struct Sample: Sendable, CustomTestStringConvertible {
        let name: String
        let text: String
        let expected: String
        var testDescription: String { name }
    }

    private static let samples: [Sample] = [
        Sample(name: "Anthropic", text: "key sk-" + "ant-api03-" + body + "-_x", expected: "key [REDACTED_KEY]"),
        Sample(name: "OpenAI project", text: "key sk-" + "proj-" + body + "_" + body, expected: "key [REDACTED_KEY]"),
        Sample(name: "OpenRouter", text: "key sk-" + "or-v1-" + body, expected: "key [REDACTED_KEY]"),
        Sample(name: "Stripe secret", text: "key sk_" + "live_" + body, expected: "key [REDACTED_KEY]"),
        Sample(name: "Stripe restricted", text: "key rk_" + "live_" + body, expected: "key [REDACTED_KEY]"),
        Sample(name: "Hugging Face", text: "key hf_" + body, expected: "key [REDACTED_TOKEN]"),
        Sample(name: "GitHub fine-grained", text: "key github" + "_pat_" + body + "_" + body,
               expected: "key [REDACTED_TOKEN]"),
        Sample(name: "Tonamox server", text: "key tnx_" + body + "-_" + body, expected: "key [REDACTED_KEY]"),
        Sample(name: "Google", text: "key AIza" + body + "-_x", expected: "key [REDACTED_KEY]"),
        Sample(name: "xAI", text: "key xai-" + body, expected: "key [REDACTED_KEY]"),
        Sample(name: "Groq", text: "key gsk_" + body, expected: "key [REDACTED_KEY]"),
        Sample(name: "JWT", text: "t=eyJ" + body + ".eyJ" + body + "." + body + "-_ ok",
               expected: "t=[REDACTED_TOKEN] ok"),
        Sample(name: "Bearer JWT", text: "Authorization: Bearer eyJ" + body + ".eyJ" + body + "." + body,
               expected: "Authorization: Bearer [REDACTED_TOKEN]"),
        Sample(name: "URL password, host without a dot", text: "postgres://admin:hunter2" + "pass@localhost:5432/app",
               expected: "postgres://admin:[REDACTED_PASSWORD]@localhost:5432/app"),
        Sample(name: "URL password with symbols", text: "amqp://admin:p#s!s@" + "w?rd@db.example.com/v",
               expected: "amqp://admin:[REDACTED_PASSWORD]@db.example.com/v"),
        Sample(name: "URL password without a user", text: "redis://:hunter2" + "pass@cache:6379",
               expected: "redis://:[REDACTED_PASSWORD]@cache:6379"),
        Sample(name: "URL password that is a key", text: "https://me:ghp_" + body + "@github.com/a/b",
               expected: "https://me:[REDACTED_PASSWORD]@github.com/a/b"),
        Sample(name: "Secret assignment", text: "export AWS_SECRET_ACCESS_KEY=" + body + "/+x",
               expected: "export AWS_SECRET_ACCESS_KEY=[REDACTED_SECRET]"),
        Sample(name: "Quoted token assignment", text: "let BOT_TOKEN: String = \"" + body + ";(x)\"",
               expected: "let BOT_TOKEN: String = \"[REDACTED_SECRET]\""),
        Sample(name: "JSON assignment", text: "{\"CLIENT_SECRET\": \"" + body + "\"}",
               expected: "{\"CLIENT_SECRET\": \"[REDACTED_SECRET]\"}"),
        Sample(name: "YAML password", text: "DB_PASSWORD: hunter2" + "pass\nnext: 1",
               expected: "DB_PASSWORD: [REDACTED_SECRET]\nnext: 1"),
        Sample(name: "Assignment of a known key", text: "ANTHROPIC_API_KEY=sk-" + "ant-api03-" + body,
               expected: "ANTHROPIC_API_KEY=[REDACTED_KEY]"),
        Sample(name: "Assignment of a URL", text: "DATABASE_SECRET=postgres://administrator1:hunter2" + "pass@db/app",
               expected: "DATABASE_SECRET=postgres://administrator1:[REDACTED_PASSWORD]@db/app")
    ]

    @Test(arguments: samples) func aKnownFormatIsMaskedOnce(_ sample: Sample) {
        let result = PIIRedactor().redact(sample.text)
        #expect(result.redacted == sample.expected)
        #expect(result.count == 1)
    }

    private static let keyBlocks: [Sample] = [
        Sample(name: "PEM", text: [marker("BEGIN"), keyLine, keyLine, lastLine, marker("END")].joined(separator: "\n"),
               expected: "[REDACTED_PRIVATE_KEY]"),
        Sample(name: "OpenSSH, CRLF", text: [marker("BEGIN", "OPENSSH PRIVATE KEY"), keyLine, lastLine,
                                             marker("END", "OPENSSH PRIVATE KEY")].joined(separator: "\r\n"),
               expected: "[REDACTED_PRIVATE_KEY]"),
        Sample(name: "Encrypted PEM", text: [marker("BEGIN", "RSA PRIVATE KEY"), "Proc-Type: 4,ENCRYPTED",
                                             "DEK-Info: AES-256-CBC,0A1B", "", keyLine, lastLine,
                                             marker("END", "RSA PRIVATE KEY")].joined(separator: "\n"),
               expected: "[REDACTED_PRIVATE_KEY]"),
        Sample(name: "PGP", text: [marker("BEGIN", "PGP PRIVATE KEY BLOCK"), "", keyLine, lastLine, "=aB3d",
                                   marker("END", "PGP PRIVATE KEY BLOCK")].joined(separator: "\n"),
               expected: "[REDACTED_PRIVATE_KEY]"),
        Sample(name: "JSON escapes", text: "{\"private_key\": \""
               + [marker("BEGIN"), keyLine, lastLine, marker("END")].joined(separator: "\\n") + "\\n\"}",
               expected: "{\"private_key\": \"[REDACTED_PRIVATE_KEY]\\n\"}"),
        Sample(name: "Lines joined by spaces",
               text: "fix " + [marker("BEGIN"), keyLine, keyLine, lastLine, marker("END")].joined(separator: " ") + " now",
               expected: "fix [REDACTED_PRIVATE_KEY] now"),
        Sample(name: "Cut before BEGIN",
               text: "<<<SALIDA-0a1b2c3d\n" + [lastLine, keyLine, keyLine, lastLine, marker("END")].joined(separator: "\n")
               + "\nSALIDA-0a1b2c3d>>>\n¿Qué es?",
               expected: "<<<SALIDA-0a1b2c3d\n[REDACTED_PRIVATE_KEY]\nSALIDA-0a1b2c3d>>>\n¿Qué es?"),
        Sample(name: "Cut before BEGIN, one line left", text: keyLine + "\n" + marker("END"),
               expected: "[REDACTED_PRIVATE_KEY]"),
        Sample(name: "Cut inside BEGIN", text: "TE KEY-----\n" + keyLine + "\n" + lastLine + "\n" + marker("END"),
               expected: "TE KEY-----\n[REDACTED_PRIVATE_KEY]"),
        Sample(name: "Cut before END",
               text: "<<<SALIDA-0a1b2c3d\n" + [marker("BEGIN"), keyLine, keyLine, "aB3"].joined(separator: "\n")
               + "\nSALIDA-0a1b2c3d>>>\n¿Qué es?",
               expected: "<<<SALIDA-0a1b2c3d\n[REDACTED_PRIVATE_KEY]\nSALIDA-0a1b2c3d>>>\n¿Qué es?"),
        Sample(name: "Cut on a full line", text: [marker("BEGIN"), keyLine, "SALIDA-0a1b2c3d>>>"].joined(separator: "\n"),
               expected: "[REDACTED_PRIVATE_KEY]\nSALIDA-0a1b2c3d>>>")
    ]

    @Test(arguments: keyBlocks) func aPrivateKeyIsMaskedWholeOrCut(_ sample: Sample) {
        let result = PIIRedactor().redact(sample.text)
        #expect(result.redacted == sample.expected)
        #expect(result.count == 1)
    }

    private static func block(_ prefix: (Int) -> String, separator: String = "\n", from start: Int = 0,
                              dropLast: Int = 0) -> String {
        let lines = [marker("BEGIN"), keyLine, keyLine, keyLine, lastLine, marker("END")]
        return lines.enumerated().dropFirst(start).dropLast(dropLast).map { prefix($0.offset) + $0.element }
            .joined(separator: separator)
    }

    private static let prefixedKeyBlocks: [Sample] = [
        Sample(name: "cat -n", text: "$ cat -n id_rsa\n" + block { "     \($0 + 8)\t" } + "\n$ ls",
               expected: "$ cat -n id_rsa\n     8\t[REDACTED_PRIVATE_KEY]\n$ ls"),
        Sample(name: "grep -n", text: block { "id_rsa:\($0 + 1):" }, expected: "id_rsa:1:[REDACTED_PRIVATE_KEY]"),
        Sample(name: "grep -A", text: block { "id_rsa\($0 == 0 ? ":" : "-")" },
               expected: "id_rsa:[REDACTED_PRIVATE_KEY]"),
        Sample(name: "grep with a path that looks like base64", text: block { _ in "/home/user/keys/id_rsa:" },
               expected: "/home/user/keys/id_rsa:[REDACTED_PRIVATE_KEY]"),
        Sample(name: "docker compose logs", text: block { _ in "app-1  | " } + "\napp-1  | listening on 8080",
               expected: "app-1  | [REDACTED_PRIVATE_KEY]\napp-1  | listening on 8080"),
        Sample(name: "A long service name", text: block { _ in "internationalization | " },
               expected: "internationalization | [REDACTED_PRIVATE_KEY]"),
        Sample(name: "Timestamps", text: block { "2026-12-22T10:00:0\($0).12\($0)Z " },
               expected: "2026-12-22T10:00:00.120Z [REDACTED_PRIVATE_KEY]"),
        Sample(name: "Commented with #", text: block { _ in "# " } + "\nPORT=8080",
               expected: "# [REDACTED_PRIVATE_KEY]\nPORT=8080"),
        Sample(name: "Commented with //", text: block { _ in "    // " }, expected: "    // [REDACTED_PRIVATE_KEY]"),
        Sample(name: "Removed lines of a diff", text: block { _ in "-" } + "\n+PORT=8080",
               expected: "-[REDACTED_PRIVATE_KEY]\n+PORT=8080"),
        Sample(name: "In a box", text: block { _ in "│ " }.replacingOccurrences(of: "\n", with: " │\n") + " │",
               expected: "│ [REDACTED_PRIVATE_KEY] │"),
        Sample(name: "One line in a numbered diff, cut before END",
               text: "10 +" + marker("BEGIN") + "\n11 +" + keyLine.prefix(30), expected: "10 +[REDACTED_PRIVATE_KEY]"),
        Sample(name: "Escaped twice", text: "\"{\\\"key\\\": \\\"" + block({ _ in "" }, separator: "\\\\n") + "\\\\n\\\"}\"",
               expected: "\"{\\\"key\\\": \\\"[REDACTED_PRIVATE_KEY]\\\\n\\\"}\""),
        Sample(name: "cat -n, cut before BEGIN", text: block({ "     \($0 + 8)\t" }, from: 2),
               expected: "     10\t[REDACTED_PRIVATE_KEY]"),
        Sample(name: "docker compose logs, cut before END",
               text: block({ _ in "app-1  | " }, dropLast: 2) + "\nSALIDA-0a1b2c3d>>>",
               expected: "app-1  | [REDACTED_PRIVATE_KEY]\nSALIDA-0a1b2c3d>>>"),
        Sample(name: "Encrypted, with line numbers",
               text: [marker("BEGIN", "RSA PRIVATE KEY"), "Proc-Type: 4,ENCRYPTED", "DEK-Info: AES-256-CBC,0A1B", "",
                      keyLine, lastLine, marker("END", "RSA PRIVATE KEY")].enumerated()
                   .map { "\($0.offset + 1): " + $0.element }.joined(separator: "\n"),
               expected: "1: [REDACTED_PRIVATE_KEY]"),
        Sample(name: "Added PGP key in a diff, with a header",
               text: pgpBlock { _ in "+" } + "\ndiff --git a/README.md b/README.md\nindex 12..34",
               expected: "+[REDACTED_PRIVATE_KEY]\ndiff --git a/README.md b/README.md\nindex 12..34"),
        Sample(name: "Added PGP key in a diff, nothing after it", text: pgpBlock { _ in "+" },
               expected: "+[REDACTED_PRIVATE_KEY]"),
        Sample(name: "Added PGP key in a diff, cut before BEGIN", text: pgpBlock({ _ in "+" }, from: 3),
               expected: "[REDACTED_PRIVATE_KEY]"),
        Sample(name: "Commented PGP key, cut before BEGIN", text: pgpBlock({ _ in "# " }, from: 4),
               expected: "# [REDACTED_PRIVATE_KEY]"),
        Sample(name: "cat -n, cut before BEGIN, last line with only padding",
               text: "    10\t" + keyLine + "\n    11\t==\n    12\t" + marker("END"), expected: "    10\t[REDACTED_PRIVATE_KEY]"),
        Sample(name: "cat -n, one line and dots", text: "     1\t" + marker("BEGIN") + "\n     2\t" + keyLine + "...",
               expected: "     1\t[REDACTED_PRIVATE_KEY]..."),
        Sample(name: "A label, one line and an ellipsis", text: "1: key: " + marker("BEGIN") + "\n2: " + keyLine + "…",
               expected: "1: key: [REDACTED_PRIVATE_KEY]…"),
        Sample(name: "Commented, a label, one line and dots", text: "// key: " + marker("BEGIN") + "\n// " + keyLine + "...",
               expected: "// key: [REDACTED_PRIVATE_KEY]..."),
        Sample(name: "Commented, a sentence after the last line",
               text: block({ _ in "# " }, dropLast: 2) + ". Es mi clave", expected: "# [REDACTED_PRIVATE_KEY]. Es mi clave")
    ]

    private static func pgpBlock(_ prefix: (Int) -> String, from start: Int = 0) -> String {
        let kind = "PGP PRIVATE KEY BLOCK"
        let lines = [marker("BEGIN", kind), "Version: GnuPG v2", "", keyLine, keyLine, lastLine, "=aB3d", marker("END", kind)]
        return lines.enumerated().dropFirst(start).map { prefix($0.offset) + $0.element }.joined(separator: "\n")
    }

    @Test(arguments: ["", "# ", "    // ", "+", "-", "> ", "12 +", "app-1  | ", "id_rsa:", "/home/user/keys/id_rsa:"],
          ["", "\"", "(", "key: \""])
    func aWholeKeyIsMaskedAfterAnyPrefixAndLabel(prefix: String, label: String) {
        for block in [Self.block { _ in prefix }, Self.pgpBlock { _ in prefix }] {
            let expected = label + prefix + "[REDACTED_PRIVATE_KEY]"
            let before = PIIRedactor().redact(label + block + "\nPORT=8080")
            #expect(before.redacted == expected + "\nPORT=8080" && before.count == 1)
            let between = PIIRedactor().redact(prefix + label + block.dropFirst(prefix.count) + "\nPORT=8080")
            #expect(between.redacted == prefix + label + "[REDACTED_PRIVATE_KEY]\nPORT=8080" && between.count == 1)
        }
    }

    @Test(arguments: prefixedKeyBlocks) func aPrivateKeyWithALinePrefixIsMasked(_ sample: Sample) {
        let result = PIIRedactor().redact(sample.text)
        #expect(result.redacted == sample.expected)
        #expect(result.count == 1)
    }

    private static let awsSecret = "wJalrXUtnFEMI/K7MDENG" + "/bPxRfiCYab12cd34ef"
    private static let slashSecret = "/bqx/rXUtnFEMI/K7MDENG" + "/bPxRfiCYab12cd34e"

    private static let assignments: [Sample] = [
        Sample(name: "Comma in the value", text: "DB_PASSWORD=hunter2!,tail99secret\nA=1",
               expected: "DB_PASSWORD=[REDACTED_SECRET]\nA=1"),
        Sample(name: "Semicolon in the value", text: "export DB_PASSWORD=hunter2!;tail99secret",
               expected: "export DB_PASSWORD=[REDACTED_SECRET]"),
        Sample(name: "Angle bracket in the value", text: "DB_PASSWORD=hunter2!<tail99secret>",
               expected: "DB_PASSWORD=[REDACTED_SECRET]"),
        Sample(name: "Parenthesis in the value", text: "DB_PASSWORD=Secret123(x", expected: "DB_PASSWORD=[REDACTED_SECRET]"),
        Sample(name: "Quote in the value", text: "DB_PASSWORD=Secret123\"x'y`z", expected: "DB_PASSWORD=[REDACTED_SECRET]"),
        Sample(name: "YAML value with punctuation", text: "  DB_PASSWORD: hunter2!,it's(99\n",
               expected: "  DB_PASSWORD: [REDACTED_SECRET]\n"),
        Sample(name: "Dollar in single quotes", text: "DB_PASSWORD='$uper-S3cret!'",
               expected: "DB_PASSWORD='[REDACTED_SECRET]'"),
        Sample(name: "Percent first", text: "DB_PASSWORD=%tG7!kkq2", expected: "DB_PASSWORD=[REDACTED_SECRET]"),
        Sample(name: "The other quote inside quotes", text: "DB_PASSWORD=\"it's-8-chars\"",
               expected: "DB_PASSWORD=\"[REDACTED_SECRET]\""),
        Sample(name: "An escaped quote inside quotes", text: "DB_PASSWORD = \"ab\\\"cd1234\"",
               expected: "DB_PASSWORD = \"[REDACTED_SECRET]\""),
        Sample(name: "Words joined by hyphens in a setting", text: "DB_PASSWORD=correct-horse-battery",
               expected: "DB_PASSWORD=[REDACTED_SECRET]"),
        Sample(name: "A secret made of words in a setting", text: "JWT_SECRET=my_super_secret_key_2024",
               expected: "JWT_SECRET=[REDACTED_SECRET]"),
        Sample(name: "A secret made of words in quotes", text: "let JWT_SECRET = \"my-super-secret-key-2024\"",
               expected: "let JWT_SECRET = \"[REDACTED_SECRET]\""),
        Sample(name: "A password among arguments", text: "connect(DB_PASSWORD=hunter2" + "pass, x=1)",
               expected: "connect(DB_PASSWORD=[REDACTED_SECRET], x=1)"),
        Sample(name: "Letters and digits in turns", text: "let STRIPE_KEY = \"pk1234abcd5678" + "efgh90ij\"",
               expected: "let STRIPE_KEY = \"[REDACTED_SECRET]\""),
        Sample(name: "docker -e in quotes", text: "docker run -e \"API_KEY=" + body + "\" app",
               expected: "docker run -e \"API_KEY=[REDACTED_SECRET]\" app"),
        Sample(name: "AWS secret that looks like a path", text: "AWS_SECRET_ACCESS_KEY=" + slashSecret,
               expected: "AWS_SECRET_ACCESS_KEY=[REDACTED_SECRET]"),
        Sample(name: "Secret that looks like a path", text: "SIGNING_KEY=" + slashSecret + "+x",
               expected: "SIGNING_KEY=[REDACTED_SECRET]"),
        Sample(name: "AWS credentials file", text: "[default]\naws_secret_access_key = " + awsSecret + "\nregion = x",
               expected: "[default]\naws_secret_access_key = [REDACTED_SECRET]\nregion = x"),
        Sample(name: "aws sts secret", text: "\"SecretAccessKey\": \"" + awsSecret + "\",",
               expected: "\"SecretAccessKey\": \"[REDACTED_SECRET]\","),
        Sample(name: "aws sts session token", text: "\"SessionToken\": \"" + String(repeating: "aB3/", count: 40) + "==\",",
               expected: "\"SessionToken\": \"[REDACTED_SECRET]\","),
        Sample(name: "AWS temporary id", text: "id ASIA" + "ABCDEFGH12345678", expected: "id [REDACTED_KEY]"),
        Sample(name: "GitLab", text: "key glpat-" + body, expected: "key [REDACTED_TOKEN]"),
        Sample(name: "npm", text: "key npm_" + body + "aB3d", expected: "key [REDACTED_TOKEN]"),
        Sample(name: "Rails secret", text: "SECRET_KEY_BASE=" + body, expected: "SECRET_KEY_BASE=[REDACTED_SECRET]"),
        Sample(name: "Dockerfile ENV", text: "FROM a\nENV API_KEY " + body + "\nRUN b",
               expected: "FROM a\nENV API_KEY [REDACTED_SECRET]\nRUN b"),
        Sample(name: "Python environment", text: "os.environ[\"API_KEY\"] = \"" + body + "\"",
               expected: "os.environ[\"API_KEY\"] = \"[REDACTED_SECRET]\""),
        Sample(name: "A key format that ends early", text: "API_KEY=sk-" + body + "-tail99secret",
               expected: "API_KEY=[REDACTED_SECRET]"),
        Sample(name: "Assignment after an escaped line break", text: #"{"env":"A=1\nAPI_TOKEN="# + body + #"\nB=2"}"#,
               expected: #"{"env":"A=1\nAPI_TOKEN=[REDACTED_SECRET]\nB=2"}"#),
        Sample(name: "Last assignment of an escaped file", text: #"{"env":"A=1\r\nDB_PASSWORD=ab\"cd1234"}"#,
               expected: #"{"env":"A=1\r\nDB_PASSWORD=[REDACTED_SECRET]"}"#),
        Sample(name: "Quoted assignment in an escaped file", text: #"{"env":"A=1\nAPI_KEY=\""# + body + #"\"\nB=2"}"#,
               expected: #"{"env":"A=1\nAPI_KEY=\"[REDACTED_SECRET]\"\nB=2"}"#),
        Sample(name: "First assignment of an escaped file", text: #"{"env":"API_TOKEN="# + body + #"\nB=2"}"#,
               expected: #"{"env":"API_TOKEN=[REDACTED_SECRET]\nB=2"}"#),
        Sample(name: "Key after an escaped line break", text: #"{"log":"ok\nsk-"# + "ant-api03-" + body + #"\nend"}"#,
               expected: #"{"log":"ok\n[REDACTED_KEY]\nend"}"#),
        Sample(name: "JWT after an escaped line break", text: #"ok\neyJ"# + body + ".eyJ" + body + "." + body,
               expected: #"ok\n[REDACTED_TOKEN]"#),
        Sample(name: "Key in colour", text: "\u{1B}[1;31msk-" + "ant-api03-" + body + "\u{1B}[0m",
               expected: "\u{1B}[1;31m[REDACTED_KEY]\u{1B}[0m"),
        Sample(name: "Assignment in colour", text: "\u{1B}[31mAPI_TOKEN=" + body + "\u{1B}[0m",
               expected: "\u{1B}[31mAPI_TOKEN=[REDACTED_SECRET]\u{1B}[0m"),
        Sample(name: "Key next to Korean", text: "내 키는sk-" + body + "입니다", expected: "내 키는[REDACTED_KEY]입니다"),
        Sample(name: "Token next to Chinese", text: "密钥是hf_" + body + "，请检查", expected: "密钥是[REDACTED_TOKEN]，请检查"),
        Sample(name: "JWT in a removed line of a diff", text: "-eyJ" + body + ".eyJ" + body + "." + body,
               expected: "-[REDACTED_TOKEN]"),
        Sample(name: "Capitals and digits in groups", text: "LICENSE_KEY = \"ABCD1234_EFGH5678_JKLM9012\"",
               expected: "LICENSE_KEY = \"[REDACTED_SECRET]\""),
        Sample(name: "A year after a dot", text: "DB_PASSWORD: hunter.2024", expected: "DB_PASSWORD: [REDACTED_SECRET]"),
        Sample(name: "Capitals in YAML", text: "DB_PASSWORD: MY_2024_PASSWORD", expected: "DB_PASSWORD: [REDACTED_SECRET]"),
        Sample(name: "Capitals and digits in groups, unquoted", text: "API_SECRET: ABCD1234_EFGH5678_JKLM9012",
               expected: "API_SECRET: [REDACTED_SECRET]"),
        Sample(name: "JWT after a word and a hyphen", text: "session-eyJ" + body + ".eyJ" + body + "." + body,
               expected: "session-[REDACTED_TOKEN]")
    ]

    @Test(arguments: assignments) func aSecretValueIsMaskedWhole(_ sample: Sample) {
        let result = PIIRedactor().redact(sample.text)
        #expect(result.redacted == sample.expected)
        #expect(result.count == 1)
    }

    @Test(arguments: [
        "RESET_PASSWORD: \"/reset-password\"",
        "CHANGE_PASSWORD = \"auth/change-password\"",
        "WRONG_PASSWORD = \"auth/wrong-password\"",
        "RESET_PASSWORD = \"/v2/reset-password\"",
        "static let ACCESS_TOKEN = \"com.example.app.token.v1\"",
        "const NEXT_TOKEN = nextToken2FromQueue;",
        "NEXT_TOKEN: nextToken2FromQueue,",
        "KEY = hash_table_lookup_v2;",
        "API_KEY: getKey2(\"abc1234567890defgh\"),",
        "connect(DB_PASSWORD=dbPassword2, x=1)",
        "WRONG_PASSWORD = \"error.wrong_password.v2\"",
        "SETTINGS_KEY = \"user_profile_settings_v2\"",
        "API_TOKEN = settings.tokens2.current",
        "SSL_KEY=certs/server1/privkey.pem",
        "S3_KEY=uploads/2026/photo.png",
        "TLS_KEY=/etc/letsencrypt/live/example.com/privkey1.pem",
        "KMS_KEY=arn:aws:kms:us-east-1:111122223333:key/abc",
        "f\"postgres://{user}:{password}@{host}/db\"",
        "mysql://%s:%s@%s:%d",
        "mysql://%s:%s@db.example.com/app",
        "mysql://%(user)s:%(password)s@db.example.com/app",
        "postgres://%(user)s:%(password)s@localhost/db",
        "amqp://#{user}:#{pass}@#{host}",
        "https://user:{{ password }}@host",
        "API_KEY='${OPENAI_API_KEY_2}'",
        "API_KEY=%OPENAI_API_KEY_2%",
        "PASSWORD=getPassword(1234)",
        "API_KEY: process.env.S3_API_KEY,",
        "const API_KEY=process.env.S3_API_KEY;",
        "CLIENT_SECRET: process.env.AUTH0_CLIENT_SECRET,",
        "API_SECRET = Config.OAUTH2_CLIENT_SECRET",
        "DB_PASSWORD: process.env.DB2_PASSWORD,",
        "DB_PASSWORD = Config.DB_PASSWORD_V2;",
        "DB_PASSWORD: DB2_PASSWORD,",
        "SIGNING_KEY = Keys.HS256_SIGNING_KEY",
        "// -----BEGIN PRIVATE KEY-----\n// decodeBase64StringOfTheKey2(lines) reads them\n// -----END PRIVATE KEY-----",
        "let start = \"-----BEGIN PRIVATE KEY-----\"\nlet name2WithSixteenLetters = start.count",
        "// -----BEGIN PRIVATE KEY-----\nlet decoded = decodeBase64(lines)\n// -----END PRIVATE KEY-----"
    ]) func sourceCodeStaysAsItIs(_ text: String) {
        let result = PIIRedactor().redact(text)
        #expect(result.redacted == text)
        #expect(result.count == 0)
    }

    /// Each of these took quadratic time in a rule, or would in a careless one.
    @Test(arguments: [
        "-eyJabcdefghijkl", "eyJabcdefghijkl.", "-eyJabcdefghijkl.x", "KEY=$", "A_KEY=\"x", "KEY=KEY:", "KEY=a1/",
        "+\n", "+\r\n", "+ \"", "'+\n", "-----BEGIN PRIVATE KEY-----\n", "# aB3dE5gH7jK9aB3dE5gH7jK9\n", "\\", "://a:"
    ]) func aLongCraftedTextTakesLittleTime(_ piece: String) {
        let text = String(repeating: piece, count: 200_000 / piece.count) + "\n-----END PRIVATE KEY-----"
        let elapsed = ContinuousClock().measure { _ = PIIRedactor().redact(text) }
        #expect(elapsed < .seconds(5))
    }

    @Test func theCountIsNeverLessThanTheKeysFound() {
        let redactor = PIIRedactor()
        let key = "sk-" + Self.body
        #expect(redactor.redact("API_KEY=\(key),\(key),x").count == 2)
        #expect(redactor.redact("API_KEY=[REDACTED_KEY],[REDACTED_KEY],x and \(key)").count == 1)
    }

    @Test func twoKeysKeepTheTextBetweenThem() {
        let block = [Self.marker("BEGIN"), Self.keyLine, Self.lastLine, Self.marker("END")].joined(separator: "\n")
        let result = PIIRedactor().redact(block + "\nand the other one:\n" + block)
        #expect(result.redacted == "[REDACTED_PRIVATE_KEY]\nand the other one:\n[REDACTED_PRIVATE_KEY]")
        #expect(result.count == 2)
    }

    @Test func aKeyLongerThanAnyRealOneIsStillMasked() {
        let lines = Array(repeating: Self.keyLine, count: 3_000)
        let result = PIIRedactor().redact(([Self.marker("BEGIN")] + lines + [Self.marker("END")]).joined(separator: "\n"))
        #expect(!result.redacted.contains(Self.keyLine))
    }

    @Test(arguments: [
        "password = foo()",
        "let token = parser.next()",
        "TOKEN=$VAR",
        "KEY=$(cmd --with-a-long-argument-1)",
        "API_KEY=\"${OPENAI_API_KEY_2}\"",
        "API_KEY=<your-api-key-goes-here-1>",
        "API_KEY = os.environ[\"OPENAI_API_KEY_2\"]",
        "API_KEY = process.env.OPENAI_API_KEY",
        "PASSWORD = readPassword(from: input2)",
        "DB_PASSWORD = settings.database.password",
        "PASSWORD: required",
        "if TOKEN == expected1234567890abc { }",
        "TOKEN=\nnext1234567890abcdef",
        "CACHE_KEY=user_profile_settings_v2_2026",
        "PUBLIC_KEY=ssh-ed25519-a1B2c3D4e5F6g7H8",
        "PRIMARY_KEY = \"customer_id_2026_region\"",
        "SSH_KEY=~/.ssh/id_ed25519_work",
        "SSL_KEY=/etc/ssl/private/server1.key",
        "MAX_TOKEN=4096",
        "commit 14d69c7f0e2b3a4c5d6e7f8091a2b3c4d5e6f708",
        "id 3F2504E0-4F89-11D3-9A0C-0305E82C3301",
        "http://localhost:8080/@user and https://a.test:443?mail=x@localhost",
        "task-or-something-long-enough-1 disk-ant-colony-optimizer-2",
        "text.contains(\"-----BEGIN PRIVATE KEY-----\") && !text.contains(\"-----END PRIVATE KEY-----\")",
        "<<<TONAMOX-UNTRUSTED-0123456789abcdef0123456789abcdef\nhello\nTONAMOX-UNTRUSTED-0123456789abcdef0123456789abcdef>>>",
        "func add(a: Int, b: Int) -> Int { return a + b }  // id 12345, ratio 3.14"
    ]) func ordinaryTextStaysAsItIs(_ text: String) {
        let result = PIIRedactor().redact(text)
        #expect(result.redacted == text)
        #expect(result.count == 0)
    }

    // MARK: Korean and Chinese

    private static let surroundings = [
        ("내 키는", "입니다"), ("키: ", "를 확인해 주세요"), ("密钥是", "，请检查"), ("令牌", "泄露了"), ("（", "）"), ("：", "。"),
        ("「", "」"), ("\u{1102}\u{1173}\u{11AB}", "\u{110B}\u{1175}")
    ]
    private static let token = "eyJ" + body + ".eyJ" + body + "." + body

    /// One per rule, without a password, whose end next to a letter is not known.
    private static let touchable: [Sample] = [
        Sample(name: "Email", text: "john.doe@example.com", expected: "[REDACTED_EMAIL]"),
        Sample(name: "URL password", text: "postgres://admin:hunter2" + "pass@localhost:5432/app",
               expected: "postgres://admin:[REDACTED_PASSWORD]@localhost:5432/app"),
        Sample(name: "sk", text: "sk-" + body, expected: "[REDACTED_KEY]"),
        Sample(name: "Bearer", text: "Bearer " + body, expected: "Bearer [REDACTED_TOKEN]"),
        Sample(name: "Slack", text: "xoxb-" + body, expected: "[REDACTED_TOKEN]"),
        Sample(name: "AWS id", text: "AKIA" + "ABCDEFGH12345678", expected: "[REDACTED_KEY]"),
        Sample(name: "GitHub", text: "ghp_" + body, expected: "[REDACTED_TOKEN]"),
        Sample(name: "GitHub fine-grained", text: "github" + "_pat_" + body, expected: "[REDACTED_TOKEN]"),
        Sample(name: "Anthropic", text: "sk-" + "ant-api03-" + body, expected: "[REDACTED_KEY]"),
        Sample(name: "Stripe", text: "sk_" + "live_" + body, expected: "[REDACTED_KEY]"),
        Sample(name: "Google", text: "AIza" + body, expected: "[REDACTED_KEY]"),
        Sample(name: "xAI", text: "xai-" + body, expected: "[REDACTED_KEY]"),
        Sample(name: "Groq", text: "gsk_" + body, expected: "[REDACTED_KEY]"),
        Sample(name: "Tonamox server", text: "tnx_" + body, expected: "[REDACTED_KEY]"),
        Sample(name: "Hugging Face", text: "hf_" + body, expected: "[REDACTED_TOKEN]"),
        Sample(name: "GitLab", text: "glpat-" + body, expected: "[REDACTED_TOKEN]"),
        Sample(name: "npm", text: "npm_" + body + "aB3d", expected: "[REDACTED_TOKEN]"),
        Sample(name: "JWT", text: token, expected: "[REDACTED_TOKEN]"),
        Sample(name: "AWS secret", text: "aws_secret_access_key = " + awsSecret,
               expected: "aws_secret_access_key = [REDACTED_SECRET]"),
        Sample(name: "AWS secret, full-width colon", text: "aws_secret_access_key：" + awsSecret,
               expected: "aws_secret_access_key：[REDACTED_SECRET]"),
        Sample(name: "AWS session token", text: "SessionToken=" + String(repeating: "aB3/", count: 40),
               expected: "SessionToken=[REDACTED_SECRET]"),
        Sample(name: "Setting", text: "API_KEY=" + body, expected: "API_KEY=[REDACTED_SECRET]"),
        Sample(name: "Setting made of words", text: "JWT_SECRET=my_super_secret_key_2024",
               expected: "JWT_SECRET=[REDACTED_SECRET]"),
        Sample(name: "Setting with a known key", text: "API_KEY=sk-" + "ant-api03-" + body,
               expected: "API_KEY=[REDACTED_KEY]"),
        Sample(name: "Code", text: "API_KEY = " + body, expected: "API_KEY = [REDACTED_SECRET]"),
        Sample(name: "Quoted", text: "API_KEY=\"" + body + "\"", expected: "API_KEY=\"[REDACTED_SECRET]\""),
        Sample(name: "Colon", text: "API_KEY: " + body, expected: "API_KEY: [REDACTED_SECRET]"),
        Sample(name: "Full-width colon", text: "API_KEY：" + body, expected: "API_KEY：[REDACTED_SECRET]"),
        Sample(name: "Full-width equals sign", text: "API_KEY＝" + body, expected: "API_KEY＝[REDACTED_SECRET]"),
        Sample(name: "Private key", text: [marker("BEGIN"), keyLine, lastLine, marker("END")].joined(separator: "\n"),
               expected: "[REDACTED_PRIVATE_KEY]"),
        Sample(name: "Private key cut before END", text: [marker("BEGIN"), keyLine, lastLine].joined(separator: "\n"),
               expected: "[REDACTED_PRIVATE_KEY]"),
        Sample(name: "Commented private key cut before END",
               text: [marker("BEGIN"), keyLine, lastLine].map { "# " + $0 }.joined(separator: "\n"),
               expected: "# [REDACTED_PRIVATE_KEY]")
    ]

    @Test(arguments: touchable) func aSecretThatTouchesKoreanOrChineseIsMasked(_ sample: Sample) {
        let redactor = PIIRedactor()
        for (before, after) in Self.surroundings {
            let result = redactor.redact(before + sample.text + after)
            #expect(result.redacted == before + sample.expected + after)
            #expect(result.count == 1)
        }
    }

    private static let sentences: [Sample] = [
        Sample(name: "Password, full-width comma", text: "密码是DB_PASSWORD=correct-horse-battery，请检查",
               expected: "密码是DB_PASSWORD=[REDACTED_SECRET]，请检查"),
        Sample(name: "Password, full-width colon", text: "（DB_PASSWORD：Secret123x）", expected: "（DB_PASSWORD：[REDACTED_SECRET]）"),
        Sample(name: "A password may end in Korean", text: "비밀번호는DB_PASSWORD=Secret123입니다 확인",
               expected: "비밀번호는DB_PASSWORD=[REDACTED_SECRET] 확인"),
        Sample(name: "Korean inside a secret", text: "JWT_SECRET=my2024가나다secretvalue", expected: "JWT_SECRET=[REDACTED_SECRET]"),
        Sample(name: "Port before Chinese", text: "请打开http://localhost:3000，然后联系ops@example.com",
               expected: "请打开http://localhost:3000，然后联系[REDACTED_EMAIL]"),
        Sample(name: "Port before Korean", text: "http://localhost:3000에서ops@example.com",
               expected: "http://localhost:3000에서[REDACTED_EMAIL]"),
        Sample(name: "URL password and an email", text: "redis://:Secret123@cache，联系ops@example.com",
               expected: "redis://:[REDACTED_PASSWORD]@cache，联系[REDACTED_EMAIL]"),
        Sample(name: "URL password with Korean", text: "redis://:p@ss가나Secret123@cache",
               expected: "redis://:[REDACTED_PASSWORD]@cache")
    ]

    @Test(arguments: sentences) func theTextAroundASecretStaysAndNoPartOfItDoes(_ sample: Sample) {
        #expect(PIIRedactor().redact(sample.text).redacted == sample.expected)
    }

    private static let quoteMarks = [("「", "」"), ("『", "』"), ("【", "】"), ("（", "）"), ("《", "》"), ("\u{3000}", ""), ("「『", "』」")]

    @Test(arguments: ["=", ": ", " = ", "：", "＝"]) func aSecretBetweenFullWidthMarksIsMasked(_ sign: String) {
        let secrets = [("DB_PASSWORD", "hunter2" + "pass99"), ("API_KEY", Self.body), ("JWT_SECRET", Self.body)]
        for (name, secret) in secrets {
            for (open, close) in Self.quoteMarks {
                let result = PIIRedactor().redact(name + sign + open + secret + close + " 확인")
                #expect(!result.redacted.contains(secret), "\(name)\(sign)\(open)")
                #expect(result.redacted.hasPrefix(name + sign) && result.redacted.hasSuffix(" 확인"))
                #expect(result.count == 1)
            }
        }
    }

    /// Full-width marks that are part of a password, or that leave too little of it to judge alone.
    private static let markedPasswords: [Sample] = [
        Sample(name: "Mark inside", text: "DB_PASSWORD=Pass！2026xyz", expected: "DB_PASSWORD=[REDACTED_SECRET]"),
        Sample(name: "Long start, mark inside", text: "DB_PASSWORD=Passw0rd！2026xyz", expected: "DB_PASSWORD=[REDACTED_SECRET]"),
        Sample(name: "Mark inside, then a sentence", text: "DB_PASSWORD=Pass！2026xyz，请检查",
               expected: "DB_PASSWORD=[REDACTED_SECRET]，请检查"),
        Sample(name: "URL after the mark", text: "DB_PASSWORD=Secret123（postgres://admin:hunter2" + "@db.example.com/app",
               expected: "DB_PASSWORD=[REDACTED_SECRET]（postgres://admin:[REDACTED_PASSWORD]@db.example.com/app"),
        Sample(name: "Another name after the mark", text: "DB_PASSWORD=Pw1！，API_KEY = " + body,
               expected: "DB_PASSWORD=Pw1！，API_KEY = [REDACTED_SECRET]"),
        Sample(name: "Two passwords", text: "DB_PASSWORD=Secret123，PASSWORD=Hunter2！x",
               expected: "DB_PASSWORD=[REDACTED_SECRET]，PASSWORD=[REDACTED_SECRET]"),
        Sample(name: "Another name after a full-width sign", text: "DB_PASSWORD：Secret123,API_KEY = " + body,
               expected: "DB_PASSWORD：[REDACTED_SECRET]API_KEY = [REDACTED_SECRET]"),
        Sample(name: "Mark at the end", text: "PASSWORD=Secret1！ ok", expected: "PASSWORD=[REDACTED_SECRET] ok"),
        Sample(name: "Digit only after the mark", text: "PASSWORD=HunterPass！가2026", expected: "PASSWORD=[REDACTED_SECRET]"),
        Sample(name: "Short between marks", text: "PASSWORD=「Pass12」", expected: "PASSWORD=[REDACTED_SECRET]"),
        Sample(name: "Mark between marks", text: "PASSWORD=「Passw0rd！가2026」입니다", expected: "PASSWORD=「[REDACTED_SECRET]」입니다"),
        Sample(name: "Marks not closed", text: "API_KEY=「" + body + "，请检查", expected: "API_KEY=「[REDACTED_SECRET]，请检查"),
        Sample(name: "Mark inside a secret", text: "JWT_SECRET=ab12！cd34ef56gh78", expected: "JWT_SECRET=[REDACTED_SECRET]"),
        Sample(name: "Known key between marks", text: "API_KEY=「[REDACTED_KEY]」", expected: "API_KEY=「[REDACTED_KEY]」")
    ]

    @Test(arguments: markedPasswords) func fullWidthMarksDoNotUncoverASecret(_ sample: Sample) {
        #expect(PIIRedactor().redact(sample.text).redacted == sample.expected)
    }

    /// The low byte of 비 is that of the letter D; the one of 키 is not that of any letter.
    @Test(arguments: ["비", "키"]) func aKoreanSyllableIsNotTakenForALatinLetter(_ syllable: String) {
        let redactor = PIIRedactor()
        #expect(redactor.redact(syllable + "DB_PASSWORD=Secret\"12345").redacted
            == syllable + "DB_PASSWORD=[REDACTED_SECRET]")
        #expect(redactor.redact("DB_PASSWORD=Passw0rd！" + syllable + "번").redacted
            == "DB_PASSWORD=[REDACTED_SECRET]！" + syllable + "번")
    }

    @Test func aPasswordFollowedByAMarkAndMoreTextIsMaskedWhole() {
        #expect(PIIRedactor().redact("PASSWORD=Hunter2（prod）").redacted.hasPrefix("PASSWORD=[REDACTED_SECRET]"))
    }

    @Test(arguments: [
        "TOKEN：最大4096个token以内的输入文本才可以", "API_KEY：请在2024年之前登录控制台申请新的API密钥",
        "PASSWORD：변경하려면1번을누르세요", "TOKEN：4096个token以内的输入文本才可以", "TOKEN：「最大4096个token以内的输入文本」",
        "API_KEY：从https://console.example.com/v2/keys获取", "API_KEY=abc123，请在2024年之前登录控制台申请新的密钥",
        "TOKEN=abc，然后联系管理员申请2024年的新令牌", "DB_PASSWORD=${DB_PASSWORD}，请在2024年之前更新",
        "PASSWORD=/etc/secrets/db，请在2024年之前更新"
    ]) func aSentenceAfterANameStaysAsItIs(_ text: String) {
        #expect(PIIRedactor().redact(text).redacted == text)
    }

    @Test(arguments: [".", "!", "?", "...", ","]) func theWordsAfterASecretStayWithTheirPunctuation(_ mark: String) {
        let result = PIIRedactor().redact("API_KEY=" + Self.body + "입니다" + mark)
        #expect(result.redacted == "API_KEY=[REDACTED_SECRET]입니다" + mark)
    }

    private static let urlPasswords: [Sample] = [
        Sample(name: "Digits, then Korean", text: "postgres://admin:12345비밀번호@db.example.com/app",
               expected: "postgres://admin:[REDACTED_PASSWORD]@db.example.com/app"),
        Sample(name: "Digits, Chinese and Latin", text: "postgres://admin:2024密码abc@db.example.com/app",
               expected: "postgres://admin:[REDACTED_PASSWORD]@db.example.com/app"),
        Sample(name: "No path", text: "redis://:2024，密码abc@cache.example.com",
               expected: "redis://:[REDACTED_PASSWORD]@cache.example.com"),
        Sample(name: "Web address with a user", text: "https://admin:2024密码@git.example.com",
               expected: "https://admin:[REDACTED_PASSWORD]@git.example.com"),
        Sample(name: "User with a dot", text: "https://john.doe:2024密码@git.example.com/app.git",
               expected: "https://john.doe:[REDACTED_PASSWORD]@git.example.com/app.git"),
        Sample(name: "At sign and a mark", text: "postgres://admin:pa@ss，word1@db.example.com/app",
               expected: "postgres://admin:[REDACTED_PASSWORD]@db.example.com/app"),
        Sample(name: "At sign, a mark and Chinese", text: "postgres://admin:pa@ss，密码1@db.example.com:5432",
               expected: "postgres://admin:[REDACTED_PASSWORD]@db.example.com:5432"),
        Sample(name: "User with a dot, no path", text: "https://john.doe:2024密码@git.example.com",
               expected: "https://john.doe:[REDACTED_PASSWORD]@git.example.com"),
        Sample(name: "Port of a host with dots", text: "http://api.example.com:8080에서ops@example.com",
               expected: "http://api.example.com:8080에서[REDACTED_EMAIL]"),
        Sample(name: "Port after the password", text: "redis://:Secret123@cache:6379，联系ops@example.com",
               expected: "redis://:[REDACTED_PASSWORD]@cache:6379，联系[REDACTED_EMAIL]")
    ]

    @Test(arguments: urlPasswords) func aURLPasswordWithKoreanOrChineseIsNotAPort(_ sample: Sample) {
        #expect(PIIRedactor().redact(sample.text).redacted == sample.expected)
    }

    @Test(arguments: ["clavesk-", "키_sk-", "xsk-"]) func aLatinPrefixStillMakesItPartOfAWord(_ prefix: String) {
        let text = prefix + Self.body + "입니다"
        #expect(PIIRedactor().redact(text).redacted == text)
    }

    @Test func aBearerTokenKeepsThePeriodOfItsSentence() {
        #expect(PIIRedactor().redact("토큰은Bearer " + Self.body + ".").redacted == "토큰은Bearer [REDACTED_TOKEN].")
    }

    @Test func aMaskedTextIsNotMaskedAgain() {
        let redactor = PIIRedactor()
        for sample in Self.samples + Self.keyBlocks + Self.prefixedKeyBlocks + Self.assignments {
            let again = redactor.redact(sample.expected)
            #expect(again.redacted == sample.expected)
            #expect(again.count == 0)
        }
    }
}
