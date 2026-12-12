## JavaScript port


### Prerequisites:

- [ANTLR4-tools](https://github.com/antlr/antlr4/blob/master/doc/getting-started.md#getting-started-the-easy-way-using-antlr4-tools)
- [Node.js](https://nodejs.org/en/download/package-manager)
 

### Command-line example (Linux / Windows):

First, install the required dependencies and configure the project to use ES modules:
```bash
npm install antlr4
npm install iconv-lite
npm pkg set type=module
```

Make sure that the two grammar files and example.py are in the parent directory.
Generate the lexer and parser, then run the program:


```bash
antlr4 -Dlanguage=JavaScript -Xexact-output-dir -o . ../PythonLexer.g4
antlr4 -Dlanguage=JavaScript -Xexact-output-dir -o . ../PythonParser.g4
node grun4py.js ../example.py
```


#### Related link:

[ANTLR4 JavaScript target](https://github.com/antlr/antlr4/blob/dev/doc/javascript-target.md)
