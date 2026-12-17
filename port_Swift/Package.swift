// swift-tools-version: 5.9
import PackageDescription

let antlr: Target.Dependency = .product(name: "Antlr4", package: "antlr4")
let src = [
    "PythonLexerBase.swift", "PythonLexer.swift", "PythonParser.swift", 
    "PythonParserListener.swift", "PythonParserBaseListener.swift"
]

let excl = [
    "README.md",
    "PythonLexer.interp", "PythonLexer.tokens",
    "PythonParser.interp", "PythonParser.tokens"
]

let package = Package(
    name: "grun4py",
    products: [
        .library(name: "PythonParser", targets: ["PythonParser"])
    ],
    dependencies: [
        .package(url: "https://github.com/antlr/antlr4", exact: "4.13.2")
    ],
    targets: [
        .target(
            name: "PythonParser",
            dependencies: [antlr],
            path: ".",
            exclude: ["grun4py.swift"] + excl,
            sources: src
        ),
        .executableTarget(
            name: "grun4py",
            dependencies: ["PythonParser", antlr],
            path: ".",
            exclude: excl + src,
            sources: ["grun4py.swift"]
        )
    ]
)
