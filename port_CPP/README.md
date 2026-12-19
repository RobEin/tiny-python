## C++ port

### Prerequisites:

- [ANTLR4-tools](https://github.com/antlr/antlr4/blob/master/doc/getting-started.md#getting-started-the-easy-way-using-antlr4-tools) (ANTLR 4.13.2)
- A C++17 or later compatible compiler (GCC, Clang, or MSVC)
- [CMake](https://cmake.org/) 3.24 or later
- iconv on Linux (normally provided by glibc). Windows uses the native Win32 conversion API and does not require iconv or vcpkg.


### Command line example (Linux / Windows):

Make sure that the two grammar files and `example.py` are in the parent directory.

Generate the lexer and parser:

```bash
antlr4 -Dlanguage=Cpp -Xexact-output-dir -o . ../PythonLexer.g4
antlr4 -Dlanguage=Cpp -Xexact-output-dir -o . ../PythonParser.g4
```

The ANTL4 C++ runtime is automatically downloaded by CMake during the initial configuration.

Build and run the program on Linux:

```bash
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build
./build/grun4py ../example.py
```

Build and run the program on Windows (Visual Studio generator):

```cmd
cmake -S . -B build -A x64
cmake --build build --config Release
.\build\Release\grun4py.exe ..\example.py
```


#### Related link:

[ANTLR4 C++ target](https://github.com/antlr/antlr4/blob/master/doc/cpp-target.md)