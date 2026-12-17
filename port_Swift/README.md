## Swift port


### Prerequisites:

- [ANTLR4-tools](https://github.com/antlr/antlr4/blob/master/doc/getting-started.md#getting-started-the-easy-way-using-antlr4-tools)
- [Swift](https://www.swift.org/install/)


### Command line example (Linux / Windows):

First, download the required dependencies:
```bash
swift package resolve
```

Make sure that the two grammar files and example.py are in the parent directory.
Generate the lexer and parser, build the Swift project in release mode, and run the program:

```bash
antlr4 -Dlanguage=Swift -Xexact-output-dir -o . ../PythonLexer.g4
antlr4 -Dlanguage=Swift -Xexact-output-dir -o . ../PythonParser.g4
swift build -c release
swift run -c release --skip-build grun4py ../example.py
```

 
#### Related link:

[ANTLR4 Swift target](https://github.com/antlr/antlr4/blob/dev/doc/swift-target.md)
