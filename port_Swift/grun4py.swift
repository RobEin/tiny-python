import Foundation
#if os(Windows)
import WinSDK
#elseif canImport(CoreFoundation)
import CoreFoundation
#endif
import Antlr4
import PythonParser

/// GRUN (Grammar Unit Test) for Python - Swift implementation
@main
final class grun4py {
    private static let DEFAULT_ENCODING = PythonLexer.DEFAULT_ENCODING // Python 2: ASCII, Python 3: utf-8
    private static let UTF8_BOM: [UInt8] = [0xEF, 0xBB, 0xBF]
    private static let UTF32_BE_BOM: [UInt8] = [0x00, 0x00, 0xFE, 0xFF]
    private static let UTF32_LE_BOM: [UInt8] = [0xFF, 0xFE, 0x00, 0x00]
    private static let UTF16_BE_BOM: [UInt8] = [0xFE, 0xFF]
    private static let UTF16_LE_BOM: [UInt8] = [0xFF, 0xFE]
    private static let MAX_BOM_LENGTH = 4
    private static let MAX_ASCII: UInt8 = 0x7f

    private static let ENCODING_PATTERN = try! NSRegularExpression(
        pattern: "^[ \\t\\f]*#.*?coding[:=][ \\t]*([-_.a-zA-Z0-9]+)")
    private static let COMMENT_PATTERN = try! NSRegularExpression(
        pattern: "^[ \\t\\f]*(#.*)?$")

    private static let ENCODING_MAP: [String: String] = [
        // UTF-8
        "utf8sig": "utf-8",
        "utf8": "utf-8",
        "utf": "utf-8",
        // UTF-16 LE
        "utf16le": "utf-16LE",
        "utf16": "utf-16LE",
        "ucs2": "utf-16LE",
        "ucs2le": "utf-16LE",
        // ISO-8859-1 / Latin-1
        "latin1": "iso-8859-1",
        "latin": "iso-8859-1",
        "iso88591": "iso-8859-1",
        "iso8859": "iso-8859-1",
        "cp819": "iso-8859-1",
        // ASCII
        "ascii": "us-ascii",
        "usascii": "us-ascii",
        "ansix341968": "us-ascii",
        "cp367": "us-ascii",
        // Deprecated alias
        "binary": "iso-8859-1",
    ]

    private struct IOException: Error, CustomStringConvertible {
        let description: String
        init(_ message: String) { description = message }
    }

    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        if args.count < 1 {
            print(
                "\n" +
                "------------------------------\n" +
                "USAGE:\n" +
                "grun4py filename.py\n" +
                "\n" +
                "------------------------------\n" +
                "TOKEN OUTPUT FORMAT:\n" +
                "[@TokenIndex,StartIndex:StopIndex='TokenText',<TokenName>,Channel,Line:Column]\n" +
                "Channel is optional. Lines are 1-based; columns are 0-based.\n" +
                "\n" +
                "------------------------------"
            )
            exit(1)
        }

        let filePath = URL(fileURLWithPath: args[0])
        do {
            let sourceEncoding = try detectEncoding(filePath)
            let text = try readFileWithEncoding(filePath, sourceEncoding)
            let input = ANTLRInputStream(text)

            let lexer = PythonLexer(input)
            lexer.setEncoding(sourceEncoding) // generate ENCODING token

            let tokens = CommonTokenStream(lexer)
            let parser = try PythonParser(tokens)

            try tokens.fill()
            for token in tokens.getTokens() {
                print(formatToken(token))
            }

            _ = try parser.file_input()
            exit(Int32(clamping: parser.getNumberOfSyntaxErrors()))
        } catch let ex {
            FileHandle.standardError.write(Data("Error: \(ex)\n".utf8))
            exit(1)
        }
    }

    private static func readFileWithEncoding(_ filePath: URL, _ sourceEncoding: String) throws -> String {
        // Decode before lexical analysis. Do not silently replace invalid input.
        let data = try Data(contentsOf: filePath)
        let failure = "Failed to decode file with encoding '\(sourceEncoding)': "
        let decoder: String.Encoding
        switch sourceEncoding.lowercased() {
        case "utf-8":
            decoder = .utf8
        case "ascii", "us-ascii":
            guard data.allSatisfy({ $0 <= MAX_ASCII }) else {
                throw IOException(failure + "non-ASCII byte")
            }
            decoder = .utf8
        case "iso-8859-1":
            // Map every byte, including control characters, directly to U+0000...U+00FF.
            var text = ""
            text.reserveCapacity(data.count)
            for byte in data { text.unicodeScalars.append(UnicodeScalar(byte)) }
            return text
        case "utf-16le": decoder = .utf16LittleEndian
        case "utf-16be": decoder = .utf16BigEndian
        case "utf-32le": decoder = .utf32LittleEndian
        case "utf-32be": decoder = .utf32BigEndian
        default:
            func decode() -> String? {
                #if os(Windows)
                let key = sourceEncoding.lowercased().filter { $0 != "-" && $0 != "_" }
                let codePage: UInt32
                switch key {
                case "latin2", "iso88592": codePage = 28592
                case "shiftjis", "sjis": codePage = 932
                case "gbk", "gb2312": codePage = 936
                case "big5": codePage = 950
                case "gb18030": codePage = 54936
                case "eucjp": codePage = 51932
                case "euckr": codePage = 51949
                case "koi8r": codePage = 20866
                case "koi8u": codePage = 21866
                case "iso885915", "latin9": codePage = 28605
                default:
                    if key.hasPrefix("iso8859"), let number = UInt32(key.dropFirst(7)), (1...9).contains(number) {
                        codePage = 28590 + number
                    } else {
                        guard let prefix = ["windows", "cp", "ibm"].first(where: { key.hasPrefix($0) }),
                              let number = UInt32(key.dropFirst(prefix.count)), number > 3 else { return nil }
                        codePage = number
                    }
                }
                guard IsValidCodePage(codePage), let length = Int32(exactly: data.count) else { return nil }
                if data.isEmpty { return "" }
                return data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> String? in
                    let input = bytes.bindMemory(to: CChar.self).baseAddress
                    let count = MultiByteToWideChar(codePage, UInt32(MB_ERR_INVALID_CHARS), input, length, nil, 0)
                    guard count > 0 else { return nil }
                    var result = [UInt16](repeating: 0, count: Int(count))
                    guard MultiByteToWideChar(codePage, UInt32(MB_ERR_INVALID_CHARS), input, length, &result, count) == count else { return nil }
                    return String(decoding: result, as: UTF16.self)
                }
                #elseif canImport(CoreFoundation)
                guard let charset = CFStringCreateWithCString(nil, sourceEncoding, CFStringBuiltInEncodings.UTF8.rawValue) else { return nil }
                let encoding = CFStringConvertIANACharSetNameToEncoding(charset)
                guard encoding != kCFStringEncodingInvalidId else { return nil }
                return String(data: data, encoding: String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(encoding)))
                #else
                return nil
                #endif
            }
            guard let text = decode() else {
                throw IOException(failure + "unsupported charset or invalid byte sequence")
            }
            return text
        }
        guard let text = String(data: data, encoding: decoder) else {
            throw IOException(failure + "invalid byte sequence")
        }
        return text
    }

    // ---------- Token formatting ----------

    private static func formatToken(_ token: Token) -> String {
        let tokenText = escapeSpecialChars(token.getText() ?? "null")
        let tokenName = token.getType() == Lexer.EOF
            ? "EOF"
            : (PythonLexer.VOCABULARY.getSymbolicName(token.getType()) ?? "null")
        let channelName = token.getChannel() == Lexer.DEFAULT_TOKEN_CHANNEL
            ? ""
            : "channel=\(PythonLexer.channelNames[token.getChannel()]),"

        return "[@\(token.getTokenIndex()),\(token.getStartIndex()):\(token.getStopIndex())=" +
               "'\(tokenText)',<\(tokenName)>,\(channelName)\(token.getLine()):\(token.getCharPositionInLine())]"
    }

    private static func escapeSpecialChars(_ text: String) -> String {
        // Literal matching also handles the two scalars of a Windows CRLF separately.
        return text
            .replacingOccurrences(of: "\n", with: "\\n", options: .literal)
            .replacingOccurrences(of: "\r", with: "\\r", options: .literal)
            .replacingOccurrences(of: "\t", with: "\\t", options: .literal)
            .replacingOccurrences(of: "\u{C}", with: "\\f", options: .literal)
    }

    // ---------- Encoding detection ----------

    private static func detectEncoding(_ filePath: URL) throws -> String {
        let hasUTF8BOM = try detectBOM(filePath)
        let commentEncoding = try detectEncodingFromComments(filePath, hasUTF8BOM)
        return try resolveFinalEncoding(filePath, hasUTF8BOM, commentEncoding)
    }

    private static func detectBOM(_ filePath: URL) throws -> Bool {
        let stream = try FileHandle(forReadingFrom: filePath)
        defer { try? stream.close() }
        let buffer = Array(try stream.read(upToCount: MAX_BOM_LENGTH) ?? Data())
        let bytesRead = buffer.count

        if bufferStartsWith(buffer, bytesRead, UTF8_BOM) { return true }
        if bufferStartsWith(buffer, bytesRead, UTF32_BE_BOM) { throw bomError(filePath, "UTF-32 BE BOM") }
        if bufferStartsWith(buffer, bytesRead, UTF32_LE_BOM) { throw bomError(filePath, "UTF-32 LE BOM") }
        if bufferStartsWith(buffer, bytesRead, UTF16_BE_BOM) { throw bomError(filePath, "UTF-16 BE BOM") }
        if bufferStartsWith(buffer, bytesRead, UTF16_LE_BOM) { throw bomError(filePath, "UTF-16 LE BOM") }
        return false
    }

    private static func bufferStartsWith(_ buffer: [UInt8], _ bytesRead: Int, _ bom: [UInt8]) -> Bool {
        if bytesRead < bom.count { return false }
        for i in 0..<bom.count {
            if buffer[i] != bom[i] { return false }
        }
        return true
    }

    private static func bomError(_ filePath: URL, _ msg: String) -> IOException {
        return IOException("Invalid BOM encoding for '\(filePath.lastPathComponent)': \(msg)")
    }

    private static func detectEncodingFromComments(_ filePath: URL, _ hasUTF8BOM: Bool) throws -> String {
        let stream = try FileHandle(forReadingFrom: filePath)
        defer { try? stream.close() }
        if hasUTF8BOM {
            try stream.seek(toOffset: UInt64(UTF8_BOM.count))
        }

        for _ in 0..<2 {
            guard let line = try readAsciiLine(stream) else { return "" }
            let range = NSRange(line.startIndex..<line.endIndex, in: line)
            if COMMENT_PATTERN.firstMatch(in: line, range: range) != nil {
                let enc = extractEncodingFromLine(line)
                if !enc.isEmpty {
                    return enc // encoding found in comment
                }
            } else {
                break // statement or backslash found
            }
        }
        return ""
    }

    private static func readAsciiLine(_ stream: FileHandle) throws -> String? {
        var lineBuilder = ""
        while let ascii = try stream.read(upToCount: 1)?.first {
            if ascii > MAX_ASCII { return nil }
            if ascii == 10 { break }
            if ascii != 13 { lineBuilder.unicodeScalars.append(UnicodeScalar(ascii)) }
        }
        return lineBuilder
    }

    private static func extractEncodingFromLine(_ line: String) -> String {
        let range = NSRange(line.startIndex..<line.endIndex, in: line)
        guard let m = ENCODING_PATTERN.firstMatch(in: line, range: range),
              let group = Range(m.range(at: 1), in: line) else { return "" }
        return normalizeEncoding(String(line[group]))
    }

    private static func normalizeEncoding(_ enc: String) -> String {
        if enc.isEmpty { return enc }
        let normalized = enc
            .lowercased()
            .replacingOccurrences(of: "[_\\-\\s]", with: "", options: .regularExpression)
            .replacingOccurrences(of: "codec$", with: "", options: .regularExpression)
        return ENCODING_MAP[normalized] ?? enc
    }

    private static func resolveFinalEncoding(
        _ filePath: URL,
        _ hasUTF8BOM: Bool,
        _ commentEncoding: String
    ) throws -> String {
        let hasConflict = !commentEncoding.isEmpty
            && hasUTF8BOM
            && !isUTF8(commentEncoding)

        if hasConflict {
            throw IOException("Encoding problem for '\(filePath.lastPathComponent)': " + grun4py.DEFAULT_ENCODING + " BOM")
        }

        return commentEncoding.isEmpty ? grun4py.DEFAULT_ENCODING : commentEncoding
    }

    private static func isUTF8(_ enc: String) -> Bool {
        return enc
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: "_", with: "")
            .lowercased() == "utf8"
    }
}
