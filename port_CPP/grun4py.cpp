#include "PythonLexerBase.h"
#include "PythonLexer.h"
#include "PythonParser.h"
#ifdef _WIN32
#ifndef NOMINMAX
#define NOMINMAX
#endif
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#ifdef EOF
#undef EOF
#endif
#else
#include <iconv.h>
#endif

#include <algorithm>
#include <cerrno>
#include <cctype>
#include <cstdint>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <regex>
#include <stdexcept>
#include <string_view>
#include <type_traits>
#include <optional>
#include <unordered_map>

#include <iostream>
#include <limits>
#include <sstream>
#include <string>

using namespace antlr4;

namespace {

constexpr std::string_view UTF8_BOM = "\xef\xbb\xbf";

bool startsWith(std::string_view text, std::string_view prefix) {
    return text.size() >= prefix.size() && text.substr(0, prefix.size()) == prefix;
}

std::string readBytes(const std::filesystem::path& filePath) {
    std::ifstream stream(filePath, std::ios::binary);
    if (!stream) {
        throw std::runtime_error("Cannot open file: " + filePath.string());
    }
    std::string bytes((std::istreambuf_iterator<char>(stream)),
                      std::istreambuf_iterator<char>());
    if (stream.bad()) {
        throw std::runtime_error("Cannot read file: " + filePath.string());
    }
    return bytes;
}

const std::regex ENCODING_PATTERN(R"(^[ \t\f]*#.*?coding[:=][ \t]*([-_.a-zA-Z0-9]+))");
const std::regex COMMENT_PATTERN(R"(^[ \t\f]*(#.*)?$)");

std::string lowerAscii(std::string text) {
    std::transform(text.begin(), text.end(), text.begin(), [](unsigned char ch) {
        return static_cast<char>(std::tolower(ch));
    });
    return text;
}

std::string normalizeEncoding(const std::string& encoding) {
    static const std::unordered_map<std::string, std::string> ENCODING_MAP = {
        {"utf8sig", "utf-8"}, {"utf8", "utf-8"}, {"utf", "utf-8"},
        {"utf16le", "utf-16LE"}, {"utf16", "utf-16LE"},
        {"ucs2", "utf-16LE"}, {"ucs2le", "utf-16LE"},
        {"latin1", "iso-8859-1"}, {"latin", "iso-8859-1"},
        {"iso88591", "iso-8859-1"}, {"iso8859", "iso-8859-1"},
        {"cp819", "iso-8859-1"},
        {"ascii", "us-ascii"}, {"usascii", "us-ascii"},
        {"ansix341968", "us-ascii"}, {"cp367", "us-ascii"},
        {"binary", "iso-8859-1"}
    };

    auto normalized = lowerAscii(encoding);
    normalized.erase(std::remove_if(normalized.begin(), normalized.end(),
        [](unsigned char ch) { return ch == '_' || ch == '-' || std::isspace(ch); }),
        normalized.end());
    if (normalized.size() >= 5 && normalized.substr(normalized.size() - 5) == "codec") {
        normalized.resize(normalized.size() - 5);
    }
    const auto found = ENCODING_MAP.find(normalized);
    return found == ENCODING_MAP.end() ? encoding : found->second;
}

// Same detection rules as grun4py.java: examine at most two ASCII lines.
std::optional<std::string> readAsciiLine(const std::string& data, size_t& pos) {
    std::string line;
    while (pos < data.size()) {
        const auto ch = static_cast<unsigned char>(data[pos++]);
        if (ch > 0x7f) return std::nullopt;
        if (ch == '\n') break;
        if (ch != '\r') line += static_cast<char>(ch);
    }
    return line;
}

std::string extractEncodingFromLine(const std::string& line) {
    std::smatch match;
    return std::regex_search(line, match, ENCODING_PATTERN) ? match[1].str() : "";
}

std::string detectEncoding(const std::filesystem::path& filePath,
                           const std::string& data) {
    const bool hasUTF8BOM = startsWith(data, UTF8_BOM);
    const auto rejectBOM = [&](std::string_view bom, const char* name) {
        if (startsWith(data, bom)) {
            throw std::runtime_error("Invalid BOM encoding for '" +
                                     filePath.filename().string() + "': " + name);
        }
    };
    rejectBOM(std::string_view("\x00\x00\xfe\xff", 4), "UTF-32 BE BOM");
    rejectBOM(std::string_view("\xff\xfe\x00\x00", 4), "UTF-32 LE BOM");
    rejectBOM("\xfe\xff", "UTF-16 BE BOM");
    rejectBOM("\xff\xfe", "UTF-16 LE BOM");

    std::string commentEncoding;
    size_t pos = hasUTF8BOM ? UTF8_BOM.size() : 0;
    for (int i = 0; i < 2; ++i) {
        const auto line = readAsciiLine(data, pos);
        if (!line || !std::regex_match(*line, COMMENT_PATTERN)) break;
        commentEncoding = normalizeEncoding(extractEncodingFromLine(*line));
        if (!commentEncoding.empty()) break;
    }

    if (hasUTF8BOM && !commentEncoding.empty() && lowerAscii(commentEncoding) != "utf-8") {
        throw std::runtime_error("Encoding problem for '" + filePath.filename().string() +
                                 "': " + PythonLexerBase::DEFAULT_ENCODING + " BOM");
    }
    return commentEncoding.empty() ? PythonLexerBase::DEFAULT_ENCODING : commentEncoding;
}

#ifdef _WIN32

// Windows already provides native code-page conversion. No third-party
// character conversion library is needed.
UINT windowsCodePage(const std::string& encoding) {
    auto name = lowerAscii(encoding);
    name.erase(std::remove_if(name.begin(), name.end(), [](unsigned char ch) {
        return ch == '-' || ch == '_' || ch == ' ' || ch == '.';
    }), name.end());

    static const std::unordered_map<std::string, UINT> aliases = {
        {"utf8", CP_UTF8}, {"utf8sig", CP_UTF8}, {"utf", CP_UTF8},
        {"utf16", 1201}, {"utf16le", 1200}, {"utf16be", 1201},
        {"ucs2", 1200}, {"ucs2le", 1200}, {"ucs2be", 1201},
        {"utf32", 12001}, {"utf32le", 12000}, {"utf32be", 12001},
        {"ascii", 20127}, {"usascii", 20127}, {"ansix341968", 20127},
        {"latin", 28591}, {"latin1", 28591}, {"iso8859", 28591},
        {"cp819", 28591}, {"binary", 28591},
        {"latin2", 28592}, {"latin3", 28593}, {"latin4", 28594},
        {"latin5", 28599}, {"latin9", 28605},
        {"koi8r", 20866}, {"koi8u", 21866},
        {"macroman", 10000}, {"macintosh", 10000},
        {"shiftjis", 932}, {"sjis", 932}, {"mskanji", 932},
        {"ms932", 932}, {"eucjp", 51932}, {"euckr", 51949},
        {"gb2312", 936}, {"gbk", 936}, {"gb18030", 54936},
        {"big5", 950}, {"tis620", 874}, {"utf7", 65000},
        {"iso2022jp", 50220}, {"iso2022kr", 50225}
    };
    if (const auto it = aliases.find(name); it != aliases.end()) {
        return it->second;
    }

    auto parseNumber = [](std::string_view text) -> UINT {
        if (text.empty() || text.size() > 5) return 0;
        UINT result = 0;
        for (const char ch : text) {
            if (ch < '0' || ch > '9') return 0;
            result = result * 10 + static_cast<UINT>(ch - '0');
        }
        return result;
    };

    UINT result = 0;
    if (startsWith(name, "iso8859")) {
        const auto n = parseNumber(std::string_view(name).substr(7));
        if ((n >= 1 && n <= 9) || n == 13 || n == 15) result = 28590 + n;
    } else if (startsWith(name, "windows")) {
        result = parseNumber(std::string_view(name).substr(7));
    } else if (startsWith(name, "cp")) {
        result = parseNumber(std::string_view(name).substr(2));
    } else if (startsWith(name, "ibm")) {
        result = parseNumber(std::string_view(name).substr(3));
    }

    if (result == 0) throw std::runtime_error("Unsupported encoding: " + encoding);
    return result;
}

std::string decodeBytes(const std::string& bytes, const std::string& encoding,
                        bool strict = true) {
    const UINT codePage = windowsCodePage(encoding);
    const auto invalid = [&]() {
        return std::runtime_error("Invalid byte sequence in encoding '" + encoding + "'");
    };

    // Win32 conversion functions take lengths as int, not size_t.
    if (bytes.size() > static_cast<size_t>(std::numeric_limits<int>::max())) {
        throw std::runtime_error("Source file is too large for Win32 encoding conversion");
    }

    std::wstring wide;
    if (codePage == 20127 || codePage == 28591) {
        // Explicit ASCII and ISO-8859-1 decoding avoids code-page-specific
        // substitutions and preserves every Latin-1 byte exactly.
        wide.reserve(bytes.size());
        for (unsigned char ch : bytes) {
            if (codePage == 20127 && ch > 0x7f) {
                if (strict) throw invalid();
                wide += L'\uFFFD';
            } else {
                wide += static_cast<wchar_t>(ch);
            }
        }
    } else if (codePage == 1200 || codePage == 1201 ||
               codePage == 12000 || codePage == 12001) {
        // The UTF-16/32 code-page identifiers are not supported by
        // MultiByteToWideChar; handle the byte order explicitly.
        const bool utf32 = codePage >= 12000;
        const bool littleEndian = codePage == 1200 || codePage == 12000;
        const size_t unitSize = utf32 ? 4 : 2;
        size_t pos = 0;
        while (bytes.size() - pos >= unitSize) {
            uint32_t value = 0;
            for (size_t i = 0; i < unitSize; ++i) {
                const size_t offset = littleEndian ? unitSize - 1 - i : i;
                value = (value << 8) | static_cast<unsigned char>(bytes[pos + offset]);
            }
            pos += unitSize;
            if (!utf32) {
                wide += static_cast<wchar_t>(value);
            } else if (value <= 0xffff && !(value >= 0xd800 && value <= 0xdfff)) {
                wide += static_cast<wchar_t>(value);
            } else if (value >= 0x10000 && value <= 0x10ffff) {
                value -= 0x10000;
                wide += static_cast<wchar_t>(0xd800 + (value >> 10));
                wide += static_cast<wchar_t>(0xdc00 + (value & 0x3ff));
            } else {
                if (strict) throw invalid();
                wide += L'\uFFFD';
            }
        }
        if (pos != bytes.size()) {
            if (strict) throw invalid();
            wide += L'\uFFFD';
        }
    } else {
        if (!IsValidCodePage(codePage)) {
            throw std::runtime_error("Unsupported encoding: " + encoding);
        }
        if (bytes.empty()) return "";

        // Some stateful code pages cannot use MB_ERR_INVALID_CHARS. In
        // strict mode do not silently accept potentially malformed input.
        const DWORD flags = strict ? MB_ERR_INVALID_CHARS : 0;
        const int size = static_cast<int>(bytes.size());
        const int length = MultiByteToWideChar(codePage, flags, bytes.data(), size, nullptr, 0);
        if (length == 0) {
            if (GetLastError() == ERROR_INVALID_FLAGS) {
                throw std::runtime_error("Strict conversion is not supported for encoding '" + encoding + "'");
            }
            throw invalid();
        }
        wide.resize(static_cast<size_t>(length));
        if (MultiByteToWideChar(codePage, flags, bytes.data(), size, wide.data(), length) == 0) {
            throw invalid();
        }
    }

    if (wide.empty()) return "";
    const DWORD flags = strict ? WC_ERR_INVALID_CHARS : 0;
    const int size = static_cast<int>(wide.size());
    const int length = WideCharToMultiByte(CP_UTF8, flags, wide.data(), size,
                                          nullptr, 0, nullptr, nullptr);
    if (length == 0) throw invalid();
    std::string result(static_cast<size_t>(length), '\0');
    if (WideCharToMultiByte(CP_UTF8, flags, wide.data(), size, result.data(), length,
                            nullptr, nullptr) == 0) {
        throw invalid();
    }
    return result;
}

#else

// iconv's input pointer is char** on POSIX and may be const char** on other
// implementations (including some GNU libiconv builds).
template<class Convert>
size_t convertChunk(Convert convert, iconv_t cd, char*& input, size_t& inputLeft,
                    char*& output, size_t& outputLeft) {
    if constexpr (std::is_invocable_v<Convert, iconv_t, char**, size_t*, char**, size_t*>) {
        return convert(cd, &input, &inputLeft, &output, &outputLeft);
    } else {
        const char* src = input;
        const auto result = convert(cd, &src, &inputLeft, &output, &outputLeft);
        input = const_cast<char*>(src);
        return result;
    }
}

class Converter {
public:
    explicit Converter(const std::string& encoding)
        : cd(iconv_open("UTF-8", encoding.c_str())) {
        if (cd == (iconv_t)-1) {
            throw std::runtime_error("Unsupported encoding: " + encoding);
        }
    }
    ~Converter() { iconv_close(cd); }
    Converter(const Converter&) = delete;
    Converter& operator=(const Converter&) = delete;
    iconv_t cd;
};

std::string decodeBytes(const std::string& bytes, const std::string& encoding,
                        bool strict = true) {
    Converter converter(encoding);
    std::string result;
    result.reserve(bytes.size());

    char* input = const_cast<char*>(bytes.data()); // iconv advances pointer, not input bytes
    size_t inputLeft = bytes.size();
    while (inputLeft != 0) {
        char buffer[4096];
        char* output = buffer;
        size_t outputLeft = sizeof(buffer);
        const auto status = convertChunk(&iconv, converter.cd, input, inputLeft,
                                         output, outputLeft);
        const auto error = errno;
        result.append(buffer, sizeof(buffer) - outputLeft);
        if (status != static_cast<size_t>(-1)) continue;
        if (error == E2BIG) continue;

        if (!strict && (error == EILSEQ || error == EINVAL)) {
            result += "\xef\xbf\xbd"; // replacement character
            if (error == EINVAL) break; // incomplete final sequence
            ++input;
            --inputLeft;
            continue;
        }
        throw std::runtime_error("Invalid byte sequence in encoding '" + encoding + "'");
    }

    // Finalize stateful encodings.
    for (;;) {
        char buffer[64];
        char* output = buffer;
        size_t outputLeft = sizeof(buffer);
        const auto status = iconv(converter.cd, nullptr, nullptr, &output, &outputLeft);
        const auto error = errno;
        result.append(buffer, sizeof(buffer) - outputLeft);
        if (status != static_cast<size_t>(-1)) break;
        if (error != E2BIG) throw std::runtime_error("Failed to finish decoding '" + encoding + "'");
    }
    return result;
}

#endif // _WIN32

// ANTLRInputStream strips the leading UTF-8 BOM; preserve it for Java-compatible
// token positions and let PythonLexerBase handle it.
class PythonInputStream : public ANTLRInputStream {
public:
    explicit PythonInputStream(const std::string& text) : ANTLRInputStream(text) {
        if (startsWith(text, UTF8_BOM)) {
            _data.insert(_data.begin(), U'\uFEFF');
        }
    }
};

std::string escapeSpecialChars(const std::string& text) {
    std::string result;
    for (const char ch : text) {
        switch (ch) {
            case '\n': result += "\\n"; break;
            case '\r': result += "\\r"; break;
            case '\t': result += "\\t"; break;
            case '\f': result += "\\f"; break;
            default: result += ch;
        }
    }
    return result;
}

// ANTLR's size_t representation of Java's -1.
std::string formatIndex(size_t index) {
    return index == std::numeric_limits<size_t>::max() ? "-1" : std::to_string(index);
}

std::string formatToken(const Token& token, const PythonLexer& lexer) {
    const std::string tokenName = token.getType() == Token::EOF
                                  ? "EOF"
                                  : std::string(lexer.getVocabulary().getSymbolicName(token.getType()));
    std::ostringstream result;
    result << "[@" << formatIndex(token.getTokenIndex())
           << "," << formatIndex(token.getStartIndex())
           << ":" << formatIndex(token.getStopIndex())
           << "='" << escapeSpecialChars(token.getText())
           << "',<" << tokenName << ">,";
    if (token.getChannel() != Token::DEFAULT_CHANNEL) {
        result << "channel=" << lexer.getChannelNames().at(token.getChannel()) << ",";
    }
    result << token.getLine() << ":" << formatIndex(token.getCharPositionInLine()) << "]";
    return result.str();
}

} // namespace

int main(int argc, char* argv[]) {
    if (argc < 2) {
        std::cout << "\n------------------------------\n"
                     "USAGE:\n"
                     "grun4py filename.py\n\n"
                     "------------------------------\n"
                     "TOKEN OUTPUT FORMAT:\n"
                     "[@TokenIndex,StartIndex:StopIndex='TokenText',<TokenName>,Channel,Line:Column]\n"
                     "Channel is optional. Lines are 1-based; columns are 0-based.\n\n"
                     "------------------------------\n";
        return 1;
    }

    try {
        const std::filesystem::path filePath(argv[1]);
        const auto data = readBytes(filePath);
        const auto encoding = detectEncoding(filePath, data);
        const auto text = decodeBytes(data, encoding);
        PythonInputStream input(text);
        PythonLexer lexer(&input);
        lexer.setEncoding(encoding);
        CommonTokenStream tokens(&lexer);
        PythonParser parser(&tokens);

        tokens.fill();
        for (const auto* token : tokens.getTokens()) {
            std::cout << formatToken(*token, lexer) << '\n';
        }

        parser.file_input();
        return static_cast<int>(parser.getNumberOfSyntaxErrors());
    } catch (const std::exception& ex) {
        std::cerr << "Error: " << ex.what() << '\n';
        return 1;
    }
}
