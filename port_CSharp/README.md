## C# port

### Prerequisites:

- [ANTLR4-tools](https://github.com/antlr/antlr4/blob/master/doc/getting-started.md#getting-started-the-easy-way-using-antlr4-tools)
- [.NET 11 SDK](https://dotnet.microsoft.com/en-us/download/dotnet/11.0)

### Command line example (Linux / Windows):

First, create a C# console project called `grun4py` in the current directory and add the ANTLR4 C# runtime ([version 4.13.1](https://www.nuget.org/packages/Antlr4.Runtime.Standard/4.13.1)):

```bash
dotnet new console -o . -n grun4py -f net11.0 --force
dotnet add package Antlr4.Runtime.Standard --version 4.13.1
```

Delete the generated `Program.cs` file to avoid conflicting entry points.

Linux:
```bash
rm Program.cs
```

Windows (CMD):
```cmd
del Program.cs
```

Make sure that the two grammar files and `example.py` are in the parent directory, then run the following commands:

```bash
antlr4 -Dlanguage=CSharp -Xexact-output-dir -o . ../PythonLexer.g4 ../PythonParser.g4
dotnet build
dotnet run --no-build -- ../example.py
```

#### Related link:

[ANTLR4 C# target](https://github.com/antlr/antlr4/blob/dev/doc/csharp-target.md)