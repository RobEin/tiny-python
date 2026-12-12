## TypeScript port



### Prerequisites:

- [ANTLR4-tools](https://github.com/antlr/antlr4/blob/master/doc/getting-started.md#getting-started-the-easy-way-using-antlr4-tools)
- [Node.js](https://nodejs.org/en/download/package-manager)
 


### Command line example (Linux / Windows):

First, install the required dependencies and create the tsconfig.json file:
```bash
npm install antlr4 iconv-lite typescript-collections
npm install --save-dev typescript @types/node
npm pkg set type=commonjs
npx tsc --init --module commonjs --types node --exactOptionalPropertyTypes false --verbatimModuleSyntax false --esModuleInterop true
```

Make sure that the two grammar files and example.py are in the parent directory.
Generate the lexer and parser, compile the TypeScript source files, and run the program:


```bash
antlr4 -Dlanguage=TypeScript -Xexact-output-dir -o . ../PythonLexer.g4
antlr4 -Dlanguage=TypeScript -Xexact-output-dir -o . ../PythonParser.g4
npx tsc
node grun4py.js ../example.py
```


#### Related link:

[ANTLR4 TypeScript target](https://github.com/antlr/antlr4/blob/dev/doc/typescript-target.md)
