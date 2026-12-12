## Python 3 port

 

### Prerequisites:

- [ANTLR4-tools](https://github.com/antlr/antlr4/blob/master/doc/getting-started.md#getting-started-the-easy-way-using-antlr4-tools)
- [Python 3](https://www.python.org/downloads/)


### Command line example (Linux / Windows):

First, install the ANTLR4 Python 3 runtime ([version 4.13.2](https://pypi.org/project/antlr4-python3-runtime/)):
```bash
python -m pip install antlr4-python3-runtime==4.13.2
```

Make sure that the two grammar files and example.py are in the parent directory.
Generate the lexer and parser, then run the program:

```bash
antlr4 -Dlanguage=Python3 -Xexact-output-dir -o . ../PythonLexer.g4
antlr4 -Dlanguage=Python3 -Xexact-output-dir -o . ../PythonParser.g4
python grun4py.py ../example.py
```

- Optionally, display the parse tree in text format:

```bash
pygrun --tree Python file_input ../example.py
``` 


#### Related link:

[ANTLR4 Python 3 target](https://github.com/antlr/antlr4/blob/master/doc/python-target.md)
