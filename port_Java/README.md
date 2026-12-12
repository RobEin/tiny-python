## Java 8 port


### Prerequisites:

- [ANTLR4-tools](https://github.com/antlr/antlr4/blob/master/doc/getting-started.md#getting-started-the-easy-way-using-antlr4-tools)
- Java Development Kit (JDK 8 or later)
- ANTLR4 JAR file and the current directory included in the CLASSPATH environment variable.


### Command line example (Linux / Windows):

Make sure that the two grammar files and example.py are in the parent directory.
Generate the lexer and parser, compile the Java source files, and run the program:

```bash
antlr4 -Xexact-output-dir -o . ../PythonLexer.g4
antlr4 -Xexact-output-dir -o . ../PythonParser.g4
javac *.java
java grun4py ../example.py
```

Optionally, display the parse tree in a graphical window:
```bash
grun Python file_input -gui ../example.py
```
 
#### Related link:

[ANTLR4 Java target](https://github.com/antlr/antlr4/blob/master/doc/java-target.md)
