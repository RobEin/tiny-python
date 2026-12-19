cmake_minimum_required(VERSION 3.24)
project(grun4py_cpp LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

# Match the version of the ANTLR tool used to generate the parser.
include(FetchContent)
set(ANTLR_BUILD_CPP_TESTS OFF CACHE BOOL "" FORCE)
set(ANTLR_BUILD_SHARED OFF CACHE BOOL "" FORCE)
set(ANTLR_BUILD_STATIC ON CACHE BOOL "" FORCE)
set(WITH_DEMO OFF CACHE BOOL "" FORCE)
set(WITH_STATIC_CRT OFF CACHE BOOL "" FORCE)

FetchContent_Declare(antlr4
    URL https://www.antlr.org/download/antlr4-cpp-runtime-4.13.2-source.zip
    URL_HASH SHA256=0ed13668906e86dbc0dcddf30fdee68c10203dea4e83852b4edb810821bee3c4
    DOWNLOAD_EXTRACT_TIMESTAMP TRUE
)
FetchContent_MakeAvailable(antlr4)

# Workaround for the missing <chrono> include in ANTLR4 4.13.2.
if(MSVC)
    target_compile_options(antlr4_static PRIVATE /FIchrono)
endif()

# Windows uses the native Win32 character conversion API.
# Other platforms use iconv (already provided by glibc on Linux).
if(NOT WIN32)
    find_package(Iconv REQUIRED)
endif()

set(GENERATED_SOURCES
    PythonLexer.cpp
    PythonParser.cpp
    PythonParserListener.cpp
    PythonParserBaseListener.cpp
)

foreach(source IN LISTS GENERATED_SOURCES)
    if(NOT EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/${source}")
        message(FATAL_ERROR "Missing ${source}. Generate the C++ lexer/parser first (see README.md).")
    endif()
endforeach()

add_library(python_grammar STATIC
    ${GENERATED_SOURCES}
    PythonLexerBase.cpp
)

target_link_libraries(python_grammar PUBLIC antlr4_static)
target_include_directories(python_grammar PUBLIC "${CMAKE_CURRENT_SOURCE_DIR}")

# Force-include the user-defined lexer superclass header.
if(MSVC)
    set_source_files_properties(PythonLexer.cpp PROPERTIES
        COMPILE_OPTIONS "/FI${CMAKE_CURRENT_SOURCE_DIR}/PythonLexerBase.h")
    target_compile_options(python_grammar PRIVATE /utf-8 /bigobj)
else()
    set_source_files_properties(PythonLexer.cpp PROPERTIES
        COMPILE_OPTIONS "-include;${CMAKE_CURRENT_SOURCE_DIR}/PythonLexerBase.h")
endif()

add_executable(grun4py grun4py.cpp)
target_link_libraries(grun4py PRIVATE python_grammar)

add_executable(comp3_tknz_g4 comp3_tknz_g4.cpp)
target_link_libraries(comp3_tknz_g4 PRIVATE python_grammar)

if(WIN32)
    target_link_libraries(grun4py PRIVATE kernel32)
    target_link_libraries(comp3_tknz_g4 PRIVATE kernel32)
else()
    target_link_libraries(grun4py PRIVATE Iconv::Iconv)
    target_link_libraries(comp3_tknz_g4 PRIVATE Iconv::Iconv)
endif()

if(MSVC)
    target_compile_options(grun4py PRIVATE /utf-8)
    target_compile_options(comp3_tknz_g4 PRIVATE /utf-8)
endif()