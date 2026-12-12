package main

import (
	"bufio"
	"bytes"
	"encoding/binary"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"unicode/utf16"
	"unicode/utf8"

	"github.com/antlr4-go/antlr/v4"
	"golang.org/x/text/encoding/htmlindex"
	"golang.org/x/text/encoding/ianaindex"
	"golang.org/x/text/transform"

	"grun4py/parser" // Adjust to the module path in go.mod.
)

// GRUN (Grammar Unit Test) for Python - Go implementation.
const DEFAULT_ENCODING = parser.DEFAULT_ENCODING // Python 2: ASCII, Python 3: utf-8
const MAX_BOM_LENGTH = 4
const MAX_ASCII = 0x7f

var (
	UTF8_BOM           = []byte{0xef, 0xbb, 0xbf}
	UTF32_BE_BOM       = []byte{0x00, 0x00, 0xfe, 0xff}
	UTF32_LE_BOM       = []byte{0xff, 0xfe, 0x00, 0x00}
	UTF16_BE_BOM       = []byte{0xfe, 0xff}
	UTF16_LE_BOM       = []byte{0xff, 0xfe}
	ENCODING_PATTERN   = regexp.MustCompile(`^[ \t\f]*#.*?coding[:=][ \t]*([-_.a-zA-Z0-9]+)`)
	COMMENT_PATTERN    = regexp.MustCompile(`^[ \t\f]*(#.*)?$`)
	encodingSeparators = regexp.MustCompile(`[_\-\s]`)
	ENCODING_MAP       = map[string]string{
		// UTF-8
		"utf8sig": "utf-8", "utf8": "utf-8", "utf": "utf-8",
		// UTF-16 LE
		"utf16le": "utf-16LE", "utf16": "utf-16LE", "ucs2": "utf-16LE", "ucs2le": "utf-16LE",
		// ISO-8859-1 / Latin-1
		"latin1": "iso-8859-1", "latin": "iso-8859-1", "iso88591": "iso-8859-1", "iso8859": "iso-8859-1", "cp819": "iso-8859-1",
		// ASCII
		"ascii": "us-ascii", "usascii": "us-ascii", "ansix341968": "us-ascii", "cp367": "us-ascii",
		// Deprecated alias
		"binary": "iso-8859-1",
	}
)

type syntaxErrorCounter struct {
	*antlr.DefaultErrorListener
	count int
}

func (l *syntaxErrorCounter) SyntaxError(_ antlr.Recognizer, _ interface{}, _, _ int, _ string, _ antlr.RecognitionException) {
	l.count++
}

func main() {
	if len(os.Args) < 2 {
		fmt.Println(`
------------------------------
USAGE:
grun4py filename.py

------------------------------
TOKEN OUTPUT FORMAT:
[@TokenIndex,StartIndex:StopIndex='TokenText',<TokenName>,Channel,Line:Column]
Channel is optional. Lines are 1-based; columns are 0-based.

------------------------------`)
		os.Exit(1)
	}
	os.Exit(run(os.Args[1]))
}

func run(filePath string) int {
	sourceEncoding, err := detectEncoding(filePath)
	if err != nil {
		fmt.Fprintln(os.Stderr, "Error:", err)
		return 1
	}
	text, err := readFileWithEncoding(filePath, sourceEncoding)
	if err != nil {
		fmt.Fprintln(os.Stderr, "Error:", err)
		return 1
	}
	input := antlr.NewInputStream(text)
	lexer := parser.NewPythonLexer(input)
	lexer.SetEncoding(sourceEncoding) // generate ENCODING token
	tokens := antlr.NewCommonTokenStream(lexer, antlr.TokenDefaultChannel)
	pythonParser := parser.NewPythonParser(tokens)
	listener := &syntaxErrorCounter{DefaultErrorListener: antlr.NewDefaultErrorListener()}
	pythonParser.AddErrorListener(listener)
	tokens.Fill()
	for _, token := range tokens.GetAllTokens() {
		fmt.Println(formatToken(token, lexer))
	}
	pythonParser.File_input()
	return listener.count
}

func readFileWithEncoding(filePath, sourceEncoding string) (string, error) {
	// IMPORTANT: Decode the file using the detected source encoding before
	// creating the ANTLR CharStream. This ensures that encoding errors are
	// detected before lexical analysis and that the lexer receives decoded text.
	data, err := os.ReadFile(filePath)
	if err != nil {
		return "", err
	}
	text, err := decodeBytes(data, sourceEncoding)
	if err != nil {
		return "", fmt.Errorf("Failed to decode file with encoding '%s': %w", sourceEncoding, err)
	}
	return text, nil
}

func decodeBytes(data []byte, sourceEncoding string) (string, error) {
	key := encodingSeparators.ReplaceAllString(strings.ToLower(sourceEncoding), "")
	switch key {
	case "utf8", "utf8sig", "utf":
		if !utf8.Valid(data) {
			return "", fmt.Errorf("invalid UTF-8 sequence")
		}
		return string(data), nil // Preserve UTF-8 BOM for the lexer.
	case "ascii", "usascii":
		for _, b := range data {
			if b > MAX_ASCII {
				return "", fmt.Errorf("invalid ASCII byte 0x%02x", b)
			}
		}
		return string(data), nil
	case "iso88591", "latin1":
		var text strings.Builder
		for _, b := range data {
			text.WriteRune(rune(b))
		}
		return text.String(), nil
	case "utf16le", "utf16be", "utf16":
		var order binary.ByteOrder = binary.LittleEndian
		if key == "utf16be" {
			order = binary.BigEndian
		}
		if len(data)%2 != 0 {
			return "", fmt.Errorf("incomplete UTF-16 code unit")
		}
		units := make([]uint16, len(data)/2)
		for i := range units {
			units[i] = order.Uint16(data[2*i:])
		}
		for i := 0; i < len(units); i++ {
			u := units[i]
			if u >= 0xd800 && u <= 0xdbff {
				if i+1 == len(units) || units[i+1] < 0xdc00 || units[i+1] > 0xdfff {
					return "", fmt.Errorf("invalid UTF-16 surrogate pair")
				}
				i++
			} else if u >= 0xdc00 && u <= 0xdfff {
				return "", fmt.Errorf("unexpected UTF-16 low surrogate")
			}
		}
		return string(utf16.Decode(units)), nil
	default:
		enc, err := ianaindex.IANA.Encoding(sourceEncoding)
		if err != nil || enc == nil {
			enc, err = htmlindex.Get(sourceEncoding)
		}
		if err != nil || enc == nil {
			return "", fmt.Errorf("unsupported encoding %q", sourceEncoding)
		}
		decoded, _, err := transform.Bytes(enc.NewDecoder(), data)
		if err != nil {
			return "", err
		}
		// Some x/text decoders silently replace malformed input with U+FFFD.
		// Reject ambiguous replacement output rather than silently accepting it.
		if bytes.Contains(decoded, []byte("\uFFFD")) {
			return "", fmt.Errorf("decoder produced a replacement character (U+FFFD)")
		}
		return string(decoded), nil
	}
}

// ---------- Token formatting ----------

func formatToken(token antlr.Token, lexer antlr.Lexer) string {
	tokenText := escapeSpecialChars(token.GetText())
	tokenName := "EOF"
	if token.GetTokenType() != antlr.TokenEOF {
		tokenName = lexer.GetSymbolicNames()[token.GetTokenType()]
	}
	channelName := ""
	if token.GetChannel() != antlr.TokenDefaultChannel {
		channelName = fmt.Sprintf("channel=%d,", token.GetChannel())
	}
	return fmt.Sprintf("[@%d,%d:%d='%s',<%s>,%s%d:%d]", token.GetTokenIndex(), token.GetStart(), token.GetStop(), tokenText, tokenName, channelName, token.GetLine(), token.GetColumn())
}

func escapeSpecialChars(text string) string {
	return strings.NewReplacer("\n", `\n`, "\r", `\r`, "\t", `\t`, "\f", `\f`).Replace(text)
}

// ---------- Encoding detection ----------

func detectEncoding(filePath string) (string, error) {
	hasUTF8BOM, err := detectBOM(filePath)
	if err != nil {
		return "", err
	}
	commentEncoding, err := detectEncodingFromComments(filePath, hasUTF8BOM)
	if err != nil {
		return "", err
	}
	return resolveFinalEncoding(filePath, hasUTF8BOM, commentEncoding)
}

func detectBOM(filePath string) (bool, error) {
	stream, err := os.Open(filePath)
	if err != nil {
		return false, err
	}
	defer stream.Close()
	buffer := make([]byte, MAX_BOM_LENGTH)
	bytesRead, err := io.ReadFull(stream, buffer)
	if err != nil && err != io.EOF && err != io.ErrUnexpectedEOF {
		return false, err
	}
	if bufferStartsWith(buffer, bytesRead, UTF8_BOM) {
		return true, nil
	}
	if bufferStartsWith(buffer, bytesRead, UTF32_BE_BOM) {
		return false, bomError(filePath, "UTF-32 BE BOM")
	}
	if bufferStartsWith(buffer, bytesRead, UTF32_LE_BOM) {
		return false, bomError(filePath, "UTF-32 LE BOM")
	}
	if bufferStartsWith(buffer, bytesRead, UTF16_BE_BOM) {
		return false, bomError(filePath, "UTF-16 BE BOM")
	}
	if bufferStartsWith(buffer, bytesRead, UTF16_LE_BOM) {
		return false, bomError(filePath, "UTF-16 LE BOM")
	}
	return false, nil
}

func bufferStartsWith(buffer []byte, bytesRead int, bom []byte) bool {
	return bytesRead >= len(bom) && bytes.HasPrefix(buffer[:bytesRead], bom)
}

func bomError(filePath, msg string) error {
	return fmt.Errorf("Invalid BOM encoding for '%s': %s", filepath.Base(filePath), msg)
}

func detectEncodingFromComments(filePath string, hasUTF8BOM bool) (string, error) {
	stream, err := os.Open(filePath)
	if err != nil {
		return "", err
	}
	defer stream.Close()
	reader := bufio.NewReader(stream)
	if hasUTF8BOM {
		if _, err := reader.Discard(len(UTF8_BOM)); err != nil {
			return "", err
		}
	}
	for i := 0; i < 2; i++ {
		line, isASCII, err := readAsciiLine(reader)
		if err != nil {
			return "", err
		}
		if !isASCII {
			return "", nil
		}
		if COMMENT_PATTERN.MatchString(line) {
			enc := extractEncodingFromLine(line)
			if enc != "" {
				return enc, nil
			} // encoding found in comment
		} else {
			break
		} // statement or backslash found
	}
	return "", nil
}

func readAsciiLine(stream *bufio.Reader) (string, bool, error) {
	var lineBuilder strings.Builder
	for {
		ascii, err := stream.ReadByte()
		if err == io.EOF {
			break
		}
		if err != nil {
			return "", false, err
		}
		if ascii > MAX_ASCII {
			return "", false, nil
		}
		if ascii == '\n' {
			break
		}
		if ascii != '\r' {
			lineBuilder.WriteByte(ascii)
		}
	}
	return lineBuilder.String(), true, nil
}

func extractEncodingFromLine(line string) string {
	m := ENCODING_PATTERN.FindStringSubmatch(line)
	if m == nil {
		return ""
	}
	return normalizeEncoding(m[1])
}

func normalizeEncoding(enc string) string {
	if enc == "" {
		return enc
	}
	normalized := strings.TrimSuffix(encodingSeparators.ReplaceAllString(strings.ToLower(enc), ""), "codec")
	if mapped, ok := ENCODING_MAP[normalized]; ok {
		return mapped
	}
	return enc
}

func resolveFinalEncoding(filePath string, hasUTF8BOM bool, commentEncoding string) (string, error) {
	hasConflict := commentEncoding != "" && hasUTF8BOM && !isUTF8(commentEncoding)
	if hasConflict {
		return "", fmt.Errorf("Encoding problem for '%s': %s BOM", filepath.Base(filePath), DEFAULT_ENCODING)
	}
	if commentEncoding == "" {
		return DEFAULT_ENCODING, nil
	}
	return commentEncoding, nil
}

func isUTF8(enc string) bool {
	return strings.EqualFold(strings.NewReplacer("-", "", "_", "").Replace(enc), "utf8")
}
