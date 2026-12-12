## Go port


### Prerequisites:

- [ANTLR4-tools](https://github.com/antlr/antlr4/blob/master/doc/getting-started.md#getting-started-the-easy-way-using-antlr4-tools)
- [Go](https://go.dev/dl/)


### Command line example (Linux / Windows):

First, initialize a Go module called grun4py in the current directory and add the required dependencies:
```bash
go mod init grun4py
go get github.com/antlr4-go/antlr/v4@latest
go get golang.org/x/text
go mod tidy
```

Make sure that the two grammar files and example.py are in the parent directory.
Generate the lexer and parser, synchronize the module dependencies, and run the program:

```bash
antlr4 -Dlanguage=Go -package parser -Xexact-output-dir -o parser ../PythonLexer.g4
antlr4 -Dlanguage=Go -package parser -Xexact-output-dir -o parser ../PythonParser.g4
go mod tidy
go run grun4py.go ../example.py
```

 
#### Related link:

[ANTLR4 Go target](https://github.com/antlr/antlr4/blob/dev/doc/go-target.md)
