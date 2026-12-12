## Dart port


### Prerequisites:

- [ANTLR4-tools](https://github.com/antlr/antlr4/blob/master/doc/getting-started.md#getting-started-the-easy-way-using-antlr4-tools)
- [Dart](https://dart.dev/get-dart) 


### Command line example (Linux / Windows):

Run the following commands from the bin directory of the Dart port.
First, download the required dependencies:

```bash
dart pub get
```

Make sure that the two grammar files and example.py are located two directory levels above the current directory.
Generate the lexer and parser, then run the program:


```bash
antlr4 -Dlanguage=Dart -Xexact-output-dir -o . ../../PythonLexer.g4
antlr4 -Dlanguage=Dart -Xexact-output-dir -o . ../../PythonParser.g4
dart run grun4py.dart ../../example.py
```

 
#### Related link:

[ANTLR4 Dart target](https://github.com/antlr/antlr4/blob/master/doc/dart-target.md)
