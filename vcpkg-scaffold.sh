#!/usr/bin/env bash
# Scaffold a vcpkg-managed C++23 CMake project in the current directory.
set -euo pipefail

has_submodule=false
force=false
project_name="HelloWorld"

usage() {
    cat <<'EOF'
Usage: vcpkg-scaffold.sh [options]

Options:
  -n, --name, --project-name <name>  Project / executable name (default: HelloWorld)
  -s, --submodule                    Add vcpkg as a git submodule (pinned) instead of a local clone
  -f, --force                        Overwrite existing CMakeLists.txt / CMakePresets.json
  -h, --help                         Show this help
EOF
}

die() {
    echo "Error: $*" >&2
    exit 1
}

while [[ $# -gt 0 ]]; do
    case $1 in
        --submodule|-s)
            has_submodule=true
            shift
            ;;
        --name|--project-name|-n)
            [[ $# -ge 2 && -n "$2" && "$2" != -* ]] || die "$1 requires a value"
            project_name="$2"
            shift 2
            ;;
        --force|-f)
            force=true
            shift
            ;;
        --help|-h)
            usage
            exit 0
            ;;
        *)
            usage >&2
            die "Unknown option: $1"
            ;;
    esac
done

[[ "$project_name" =~ ^[A-Za-z_][A-Za-z0-9_-]*$ ]] \
    || die "Invalid project name '$project_name' (use letters, digits, '_' or '-', not starting with a digit)"

for tool in git cmake; do
    command -v "$tool" >/dev/null 2>&1 || die "'$tool' is required but was not found on PATH"
done

# Append a line to .gitignore if it isn't already present.
ignore() {
    touch .gitignore
    grep -qxF "$1" .gitignore || echo "$1" >> .gitignore
}

# Write a file unless it already exists (or --force was given). Content comes from stdin.
write_file() {
    local path="$1"
    if [[ -e "$path" && $force != true ]]; then
        echo "Skipping $path (already exists, use --force to overwrite)"
        cat > /dev/null
        return
    fi
    echo "Writing $path"
    cat > "$path"
}

echo "Creating project with name: $project_name"

if [[ $has_submodule == true ]]; then
    echo "Using vcpkg as a git submodule"
    git rev-parse --is-inside-work-tree >/dev/null 2>&1 \
        || die "--submodule requires running inside a git repository"

    if git config -f .gitmodules --get submodule.vcpkg.path >/dev/null 2>&1; then
        echo "vcpkg submodule already present"
    else
        git submodule add https://github.com/microsoft/vcpkg.git vcpkg
    fi
    git submodule update --init vcpkg
else
    if [[ -d vcpkg ]]; then
        echo "vcpkg directory already present, skipping clone"
    else
        echo "Cloning vcpkg locally"
        git clone https://github.com/microsoft/vcpkg.git vcpkg
    fi
    # A local (unpinned) clone shouldn't be committed.
    ignore "vcpkg/"
fi

ignore "build/"
ignore "vcpkg_installed/"
ignore "CMakeUserPresets.json"

echo "Creating directories"
mkdir -p include src

echo "Running vcpkg bootstrap"
./vcpkg/bootstrap-vcpkg.sh -disableMetrics

if [[ -e vcpkg.json ]]; then
    echo "vcpkg.json already present, skipping 'vcpkg new'"
else
    echo "Creating vcpkg manifest"
    ./vcpkg/vcpkg new --application
fi

if [[ -z "$(find src -type f -name '*.cpp' -print -quit)" ]]; then
    write_file src/main.cpp <<'EOF'
#if __has_include(<print>)
#include <print>
#else
#include <iostream>
#endif

int main() {
#if defined(__cpp_lib_print)
    std::println("Hello, world!");
#else
    std::cout << "Hello, world!\n";
#endif
    return 0;
}
EOF
fi

echo "Setting up CMake"

write_file CMakeLists.txt <<EOF
cmake_minimum_required(VERSION 3.25)

project(${project_name} LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 23)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

# Sources
file(GLOB_RECURSE SOURCES CONFIGURE_DEPENDS src/*.cpp)
add_executable(\${PROJECT_NAME} \${SOURCES})

# Include paths
target_include_directories(\${PROJECT_NAME} PRIVATE include)

# Link libraries (add vcpkg dependencies here)
# find_package(fmt CONFIG REQUIRED)
# target_link_libraries(\${PROJECT_NAME} PRIVATE fmt::fmt)
EOF

write_file CMakePresets.json <<'EOF'
{
    "version": 6,
    "cmakeMinimumRequired": {
        "major": 3,
        "minor": 25,
        "patch": 0
    },
    "configurePresets": [
        {
            "name": "vcpkg-base",
            "hidden": true,
            "description": "Base preset using the vcpkg toolchain. Inherit from this for extra presets (e.g. cross-compile triplets).",
            "binaryDir": "${sourceDir}/build/${presetName}",
            "toolchainFile": "${sourceDir}/vcpkg/scripts/buildsystems/vcpkg.cmake"
        },
        {
            "name": "debug",
            "displayName": "Debug",
            "inherits": "vcpkg-base",
            "cacheVariables": {
                "CMAKE_BUILD_TYPE": "Debug"
            }
        },
        {
            "name": "release",
            "displayName": "Release",
            "inherits": "vcpkg-base",
            "cacheVariables": {
                "CMAKE_BUILD_TYPE": "Release"
            }
        }
    ],
    "buildPresets": [
        {
            "name": "debug",
            "configurePreset": "debug",
            "configuration": "Debug"
        },
        {
            "name": "release",
            "configurePreset": "release",
            "configuration": "Release"
        }
    ]
}
EOF

echo "Done. Configure and build with:"
echo "  cmake --preset debug"
echo "  cmake --build --preset debug"
