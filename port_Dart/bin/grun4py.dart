import 'dart:convert';
import 'dart:io';

import 'package:antlr4/antlr4.dart';
import 'package:charset/charset.dart' show Charset;

import 'PythonLexer.dart';
import 'PythonLexerBase.dart';
import 'PythonParser.dart';

void main(List<String> args) {
    exitCode = Grun4py.run(args);
}

/// GRUN (Grammar Unit Test) for Python
class Grun4py {
    static const String DEFAULT_ENCODING =
        PythonLexerBase.DEFAULT_ENCODING; // Python 2: ASCII, Python 3: utf-8

    static const List<int> UTF8_BOM = [0xEF, 0xBB, 0xBF];
    static const List<int> UTF32_BE_BOM = [0x00, 0x00, 0xFE, 0xFF];
    static const List<int> UTF32_LE_BOM = [0xFF, 0xFE, 0x00, 0x00];
    static const List<int> UTF16_BE_BOM = [0xFE, 0xFF];
    static const List<int> UTF16_LE_BOM = [0xFF, 0xFE];
    static const int MAX_BOM_LENGTH = 4;

    static const int MAX_ASCII = 0x7f;

    static final RegExp ENCODING_PATTERN =
        RegExp(r'^[ \t\f]*#.*?coding[:=][ \t]*([-_.a-zA-Z0-9]+)');

    static final RegExp COMMENT_PATTERN =
        RegExp(r'^[ \t\f]*(#.*)?$');

    static const Map<String, String> ENCODING_MAP = {
        // UTF-8
        'utf8sig': 'utf-8',
        'utf8': 'utf-8',
        'utf': 'utf-8',

        // UTF-16 LE
        'utf16le': 'utf-16LE',
        'utf16': 'utf-16LE',
        'ucs2': 'utf-16LE',
        'ucs2le': 'utf-16LE',

        // ISO-8859-1 / Latin-1
        'latin1': 'iso-8859-1',
        'latin': 'iso-8859-1',
        'iso88591': 'iso-8859-1',
        'iso8859': 'iso-8859-1',
        'cp819': 'iso-8859-1',

        // ASCII
        'ascii': 'us-ascii',
        'usascii': 'us-ascii',
        'ansix341968': 'us-ascii',
        'cp367': 'us-ascii',

        // Deprecated alias
        'binary': 'iso-8859-1',
    };

    static int run(List<String> args) {
        if (args.isEmpty) {
            stdout.writeln(
                '\n'
                '------------------------------\n'
                'USAGE:\n'
                'dart run grun4py.dart filename.py\n'
                '\n'
                '------------------------------\n'
                'TOKEN OUTPUT FORMAT:\n'
                "[@TokenIndex,StartIndex:StopIndex='TokenText',"
                '<TokenName>,Channel,Line:Column]\n'
                'Channel is optional. Lines are 1-based; '
                'columns are 0-based.\n'
                '\n'
                '------------------------------'
            );

            return 1;
        }

        final String filePath = args[0];

        try {
            final String sourceEncoding = _detectEncoding(filePath);
            final String text =
                _readFileWithEncoding(filePath, sourceEncoding);

            final CharStream input = InputStream.fromString(text);

            final PythonLexer lexer = PythonLexer(input);
            lexer.setEncoding(sourceEncoding); // generate ENCODING token

            final CommonTokenStream tokens = CommonTokenStream(lexer);
            final PythonParser parser = PythonParser(tokens);

            tokens.fill();
            for (final Token token in tokens.tokens) {
                stdout.writeln(_formatToken(token, lexer));
            }

            parser.file_input();
            return parser.numberOfSyntaxErrors;
        } catch (ex, stackTrace) {
            stderr.writeln('Error: $ex');
            stderr.writeln(stackTrace);
            return 1;
        }
    }

    static String _readFileWithEncoding(
        String filePath,
        String sourceEncoding
    ) {
        // IMPORTANT: Decode the file using the detected source encoding before
        // creating the ANTLR CharStream. This ensures that encoding errors are
        // detected before lexical analysis and that the lexer receives decoded text.

        final List<int> data = File(filePath).readAsBytesSync();

        try {
            if (_isUTF8(sourceEncoding)) {
                final String text = utf8.decode(
                    data,
                    allowMalformed: false
                );

                // Dart's UTF-8 decoder removes the leading BOM.
                // Restore it so that PythonLexerBase can handle it.
                return _bufferStartsWith(data, data.length, UTF8_BOM)
                    ? '\uFEFF$text'
                    : text;
            }

            switch (sourceEncoding.toLowerCase()) {
                case 'us-ascii':
                case 'ascii':
                    return ascii.decode(data, allowInvalid: false);

                case 'iso-8859-1':
                case 'latin1':
                    return latin1.decode(data, allowInvalid: false);

                case 'utf-16le':
                    return _decodeUTF16(data, true);

                case 'utf-16be':
                    return _decodeUTF16(data, false);

                default:
                    final Encoding? encoding =
                        Charset.getByName(sourceEncoding.toLowerCase());

                    if (encoding == null) {
                        throw FormatException(
                            'Unsupported encoding: $sourceEncoding'
                        );
                    }

                    return encoding.decode(data);
            }
        } catch (ex) {
            throw FileSystemException(
                "Failed to decode file with encoding "
                "'$sourceEncoding': $ex",
                filePath
            );
        }
    }

    static String _decodeUTF16(
        List<int> data,
        bool littleEndian
    ) {
        // Decode UTF-16 with strict surrogate-pair validation.
        if (data.length.isOdd) {
            throw const FormatException(
                'Invalid UTF-16 byte sequence length'
            );
        }

        final List<int> codeUnits = List<int>.generate(
            data.length ~/ 2,
            (int i) {
                final int offset = i * 2;

                return littleEndian
                    ? data[offset] | (data[offset + 1] << 8)
                    : (data[offset] << 8) | data[offset + 1];
            },
            growable: false
        );

        for (int i = 0; i < codeUnits.length; i++) {
            final int ch = codeUnits[i];

            if (ch >= 0xD800 && ch <= 0xDBFF) {
                // High surrogate must be followed by a low surrogate.
                if (i + 1 >= codeUnits.length ||
                    codeUnits[i + 1] < 0xDC00 ||
                    codeUnits[i + 1] > 0xDFFF) {
                    throw const FormatException(
                        'Invalid UTF-16 surrogate pair'
                    );
                }

                i++;
            } else if (ch >= 0xDC00 && ch <= 0xDFFF) {
                throw const FormatException(
                    'Unexpected UTF-16 low surrogate'
                );
            }
        }

        return String.fromCharCodes(codeUnits);
    }

    // ---------- Token formatting ----------

    static String _formatToken(Token token, PythonLexer lexer) {
        final String tokenText = _escapeSpecialChars(token.text!);

        final String? tokenName = token.type == Token.EOF
            ? 'EOF'
            : PythonLexer.VOCABULARY.getSymbolicName(token.type);

        final String channelName = token.channel == Token.DEFAULT_CHANNEL
            ? ''
            : 'channel=${lexer.channelNames[token.channel]},';

        return '[@${token.tokenIndex},'
               '${token.startIndex}:${token.stopIndex}'
               "='$tokenText',"
               '<$tokenName>,'
               '$channelName'
               '${token.line}:${token.charPositionInLine}]';
    }

    static String _escapeSpecialChars(String text) {
        return text
            .replaceAll('\n', r'\n')
            .replaceAll('\r', r'\r')
            .replaceAll('\t', r'\t')
            .replaceAll('\f', r'\f');
    }

    // ---------- Encoding detection ----------

    static String _detectEncoding(String filePath) {
        final bool hasUTF8BOM = _detectBOM(filePath);

        final String commentEncoding =
            _detectEncodingFromComments(filePath, hasUTF8BOM);

        return _resolveFinalEncoding(
            filePath,
            hasUTF8BOM,
            commentEncoding
        );
    }

    static bool _detectBOM(String filePath) {
        final RandomAccessFile stream = File(filePath).openSync();

        final List<int> buffer;

        try {
            buffer = stream.readSync(MAX_BOM_LENGTH);
        } finally {
            stream.closeSync();
        }

        final int bytesRead = buffer.length;

        if (_bufferStartsWith(buffer, bytesRead, UTF8_BOM)) {
            return true;
        }

        if (_bufferStartsWith(buffer, bytesRead, UTF32_BE_BOM)) {
            throw _bomError(filePath, 'UTF-32 BE BOM');
        }

        if (_bufferStartsWith(buffer, bytesRead, UTF32_LE_BOM)) {
            throw _bomError(filePath, 'UTF-32 LE BOM');
        }

        if (_bufferStartsWith(buffer, bytesRead, UTF16_BE_BOM)) {
            throw _bomError(filePath, 'UTF-16 BE BOM');
        }

        if (_bufferStartsWith(buffer, bytesRead, UTF16_LE_BOM)) {
            throw _bomError(filePath, 'UTF-16 LE BOM');
        }

        return false;
    }

    static bool _bufferStartsWith(
        List<int> buffer,
        int bytesRead,
        List<int> bom
    ) {
        if (bytesRead < bom.length) {
            return false; // Not enough bytes to match this BOM
        }

        for (int i = 0; i < bom.length; i++) {
            if (buffer[i] != bom[i]) {
                return false;
            }
        }

        return true;
    }

    static FileSystemException _bomError(
        String filePath,
        String msg
    ) {
        return FileSystemException(
            "Invalid BOM encoding for '${_getFileName(filePath)}': $msg",
            filePath
        );
    }

    static String _detectEncodingFromComments(
        String filePath,
        bool hasUTF8BOM
    ) {
        final RandomAccessFile stream = File(filePath).openSync();

        try {
            if (hasUTF8BOM) {
                stream.setPositionSync(UTF8_BOM.length);
            }

            for (int i = 0; i < 2; i++) {
                final String? line = _readAsciiLine(stream);

                if (line == null) {
                    return '';
                }

                if (COMMENT_PATTERN.hasMatch(line)) {
                    final String enc = _extractEncodingFromLine(line);

                    if (enc.isNotEmpty) {
                        return enc; // encoding found in comment
                    }
                } else {
                    // Statement or backslash found (the line is not
                    // blank, not whitespace(s), not comment).
                    break;
                }
            }

            return '';
        } finally {
            stream.closeSync();
        }
    }

    static String? _readAsciiLine(RandomAccessFile stream) {
        final StringBuffer lineBuilder = StringBuffer();

        int ascii;

        while ((ascii = stream.readByteSync()) != -1) {
            if (ascii > MAX_ASCII) {
                return null;
            }

            if (ascii == 0x0A) { // LF
                break;
            }

            if (ascii != 0x0D) { // CR
                lineBuilder.writeCharCode(ascii);
            }
        }

        return lineBuilder.toString();
    }

    static String _extractEncodingFromLine(String line) {
        final RegExpMatch? match = ENCODING_PATTERN.firstMatch(line);

        if (match == null) {
            return '';
        }

        return _normalizeEncoding(match.group(1)!);
    }

    static String _normalizeEncoding(String enc) {
        if (enc.isEmpty) {
            return enc;
        }

        final String normalized = enc
            .toLowerCase()
            .replaceAll(RegExp(r'[_\-\s]'), '')
            .replaceAll(RegExp(r'codec$'), '');

        return ENCODING_MAP[normalized] ?? enc;
    }

    static String _resolveFinalEncoding(
        String filePath,
        bool hasUTF8BOM,
        String commentEncoding
    ) {
        final bool hasConflict =
            commentEncoding.isNotEmpty &&
            hasUTF8BOM &&
            !_isUTF8(commentEncoding);

        if (hasConflict) {
            throw FileSystemException(
                "Encoding conflict for '${_getFileName(filePath)}': "
                '$DEFAULT_ENCODING BOM',
                filePath
            );
        }

        return commentEncoding.isEmpty
            ? DEFAULT_ENCODING
            : commentEncoding;
    }

    static bool _isUTF8(String enc) {
        return enc
            .replaceAll('-', '')
            .replaceAll('_', '')
            .toLowerCase() == 'utf8';
    }

    static String _getFileName(String filePath) {
        return filePath.split(RegExp(r'[/\\]')).last;
    }
}