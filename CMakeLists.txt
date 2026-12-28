# sluaint: a linter for Second Life SLua scripts, built on Linden Lab's SLua sources.
#
#   cmake -B build -DCMAKE_BUILD_TYPE=Release
#   cmake --build build --config Release --target sluaint
#
# The SLua sources (secondlife/slua, the Luau fork the simulator runs) are
# downloaded at the commit pinned in engine/VERSION.txt and checked against its
# SHA-256. -DSLUA_SOURCE_DIR=<checkout> builds from a local copy instead.
cmake_minimum_required(VERSION 3.20)

# macOS: the binaries run on Big Sur and later, whatever the machine that builds them
set(CMAKE_OSX_DEPLOYMENT_TARGET "11.0" CACHE STRING "Oldest macOS the binary runs on")

project(sluaint LANGUAGES CXX C)

if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
    set(CMAKE_BUILD_TYPE Release CACHE STRING "Build type" FORCE)
endif()

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

# --- versions ---------------------------------------------------------------

file(STRINGS "${CMAKE_CURRENT_SOURCE_DIR}/sluaint/_version.py" version_line REGEX "^__version__ = \"[^\"]+\"$")
string(REGEX REPLACE "^__version__ = \"([^\"]+)\"$" "\\1" file_version "${version_line}")
if(NOT file_version)
    message(FATAL_ERROR "no version in sluaint/_version.py")
endif()
# The cache only holds a version that was asked for: the one of the file is read at each
# configuration, and a change of the file configures again, so that a build directory follows it.
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/sluaint/_version.py")
set(SLUAINT_VERSION "" CACHE STRING "Version the binary reports (empty: the one of sluaint/_version.py)")
if(SLUAINT_VERSION)
    set(reported_version "${SLUAINT_VERSION}")
else()
    set(reported_version "${file_version}")
endif()

function(read_pin file key out)
    file(STRINGS "${file}" line REGEX "^${key}: ")
    string(REGEX REPLACE "^${key}: *" "" value "${line}")
    string(STRIP "${value}" value)
    if(NOT value)
        message(FATAL_ERROR "no '${key}:' line in ${file}")
    endif()
    set(${out} "${value}" PARENT_SCOPE)
endfunction()

read_pin("${CMAKE_CURRENT_SOURCE_DIR}/engine/VERSION.txt" "Commit" SLUA_COMMIT)
read_pin("${CMAKE_CURRENT_SOURCE_DIR}/engine/VERSION.txt" "SHA256" SLUA_SHA256)
read_pin("${CMAKE_CURRENT_SOURCE_DIR}/engine/VERSION.txt" "Luau" SLUA_LUAU_VERSION)
read_pin("${CMAKE_CURRENT_SOURCE_DIR}/definitions/VERSION.txt" "Commit" DEFINITIONS_COMMIT)
if(NOT SLUA_COMMIT MATCHES "^[0-9a-f]+$" OR NOT DEFINITIONS_COMMIT MATCHES "^[0-9a-f]+$")
    message(FATAL_ERROR "the pinned commits must be hexadecimal")
endif()

# --- the SLua sources -------------------------------------------------------

set(SLUA_SOURCE_DIR "" CACHE PATH "A local checkout of secondlife/slua (default: download the pinned commit)")
set(LUAU_BUILD_CLI OFF CACHE BOOL "" FORCE)
set(LUAU_BUILD_TESTS OFF CACHE BOOL "" FORCE)
set(LUAU_STATIC_CRT ON CACHE BOOL "" FORCE)          # Windows: no Visual C++ runtime to install
if(POLICY CMP0091)
    cmake_policy(SET CMP0091 NEW)
endif()
set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")

if(SLUA_SOURCE_DIR)
    message(STATUS "SLua sources: ${SLUA_SOURCE_DIR} (local, not checked against the pin)")
    add_subdirectory("${SLUA_SOURCE_DIR}" slua EXCLUDE_FROM_ALL)
else()
    include(FetchContent)
    FetchContent_Declare(slua
        URL "https://github.com/secondlife/slua/archive/${SLUA_COMMIT}.tar.gz"
        URL_HASH "SHA256=${SLUA_SHA256}"
        DOWNLOAD_EXTRACT_TIMESTAMP FALSE
        SOURCE_SUBDIR this-directory-does-not-exist      # populate only: added below with EXCLUDE_FROM_ALL
    )
    FetchContent_MakeAvailable(slua)
    message(STATUS "SLua sources: secondlife/slua ${SLUA_COMMIT}")
    add_subdirectory("${slua_SOURCE_DIR}" slua EXCLUDE_FROM_ALL)
endif()

# --- the definitions, embedded ----------------------------------------------

set(generated "${CMAKE_CURRENT_BINARY_DIR}/generated")
file(MAKE_DIRECTORY "${generated}")

function(embed symbol file)
    add_custom_command(
        OUTPUT "${generated}/${symbol}.cpp"
        COMMAND "${CMAKE_COMMAND}" "-DINPUT=${CMAKE_CURRENT_SOURCE_DIR}/${file}" "-DOUTPUT=${generated}/${symbol}.cpp"
                "-DSYMBOL=${symbol}" -P "${CMAKE_CURRENT_SOURCE_DIR}/cmake/embed.cmake"
        DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/${file}" "${CMAKE_CURRENT_SOURCE_DIR}/cmake/embed.cmake"
        COMMENT "Embedding ${file}"
        VERBATIM
    )
endfunction()

embed(sluaint_definitions definitions/secondlife.d.luau)
embed(sluaint_definitions_newsolver definitions/secondlife_newsolver.d.luau)
embed(sluaint_reference definitions/slua_doc.json)
embed(sluaint_examples examples/slua_examples.json)
embed(sluaint_notes examples/slua_notes.json)
embed(sluaint_test_computed runner/computed.luau)
embed(sluaint_test_world runner/world.luau)
embed(sluaint_test_prims runner/prims.luau)
embed(sluaint_test_library runner/sluatest.luau)

# --- sluaint ----------------------------------------------------------------

add_executable(sluaint
    src/main.cpp
    src/bytecode.cpp
    src/definitions.cpp
    src/diagnostics.cpp
    src/doc.cpp
    src/engine.cpp
    src/examples.cpp
    src/json.cpp
    src/reference.cpp
    src/report.cpp
    src/rulelists.cpp
    src/rules.cpp
    src/modules.cpp
    src/bridge.cpp
    src/hashes.cpp
    src/harness/Harness.cpp
    src/runner.cpp
    src/util.cpp
    "${generated}/sluaint_definitions.cpp"
    "${generated}/sluaint_definitions_newsolver.cpp"
    "${generated}/sluaint_reference.cpp"
    "${generated}/sluaint_examples.cpp"
    "${generated}/sluaint_notes.cpp"
    "${generated}/sluaint_test_computed.cpp"
    "${generated}/sluaint_test_world.cpp"
    "${generated}/sluaint_test_prims.cpp"
    "${generated}/sluaint_test_library.cpp"
)
target_include_directories(sluaint PRIVATE src)
target_compile_definitions(sluaint PRIVATE
    "SLUAINT_VERSION=\"${reported_version}\""
    "SLUAINT_ENGINE_COMMIT=\"${SLUA_COMMIT}\""
    "SLUAINT_LUAU_VERSION=\"${SLUA_LUAU_VERSION}\""
    "SLUAINT_DEFINITIONS_COMMIT=\"${DEFINITIONS_COMMIT}\""
)
# Luau.VM.Internals: the function prototypes of a loaded script, for the line table check
target_link_libraries(sluaint PRIVATE Luau.Analysis Luau.Compiler Luau.Ast Luau.Config Luau.Executor Luau.VM Luau.VM.Internals)
if(MSVC)
    target_compile_options(sluaint PRIVATE /W4 /wd4100 /wd4244 /wd4267 /wd4324 /wd4458 /wd4702 /utf-8 /D_CRT_SECURE_NO_WARNINGS)
    set_target_properties(sluaint PROPERTIES LINK_FLAGS /STACK:8388608)      # the type checker recurses deeply
else()
    target_compile_options(sluaint PRIVATE -Wall -Wextra -Wno-unused-parameter)
endif()
if(CMAKE_SYSTEM_NAME STREQUAL "Linux")
    find_package(Threads REQUIRED)
    target_link_libraries(sluaint PRIVATE Threads::Threads)
    # One self-contained file that runs on any distribution, whatever its C library.
    option(SLUAINT_STATIC "Link sluaint statically (Linux)" ON)
    if(SLUAINT_STATIC)
        target_link_options(sluaint PRIVATE -static)
    endif()
    target_link_options(sluaint PRIVATE $<$<CONFIG:Release>:-s>)
elseif(APPLE)
    target_link_options(sluaint PRIVATE -Wl,-dead_strip)
endif()
