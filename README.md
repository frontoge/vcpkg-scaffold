# vcpkg-scaffold
Scripts that scaffold a vcpkg-managed C++23 CMake project in the current directory.

- `vcpkg-scaffold.sh` for Linux/macOS (bash)
- `vcpkg-scaffold.ps1` for Windows (Windows PowerShell 5.1 or PowerShell 7)

## Requirements
- git
- CMake 3.25 or newer
- A C++23 compiler (GCC 14+, Clang 18+, or MSVC 17.10+ / clang-cl)

## Usage

| bash                                | PowerShell              | Description |
|-------------------------------------|-------------------------|-------------|
| `-n`, `--name`, `--project-name <name>` | `-Name <name>`      | Project / executable name (default `HelloWorld`) |
| `-s`, `--submodule`                 | `-Submodule`            | Add vcpkg as a pinned git submodule (must be run inside a git repo) |
| `-f`, `--force`                     | `-Force`                | Overwrite an existing `CMakeLists.txt` / `CMakePresets.json` |
| `-h`, `--help`                      | `-Help`                 | Show usage |

```bash
# Linux
vcpkg-scaffold.sh --submodule --name HelloWorld
```

```powershell
# Windows
.\vcpkg-scaffold.ps1 -Submodule -Name HelloWorld
```

Without `--submodule`, vcpkg is cloned into `vcpkg/` and added to `.gitignore`.
With `--submodule`, vcpkg is added as a git submodule, so the vcpkg commit is pinned in your repository.

You can safely run the script again. Existing files are left alone unless you pass `--force`/`-Force`.

## Generated layout

```
CMakeLists.txt      # C++23 executable named after the project
CMakePresets.json   # vcpkg-base (hidden) + debug / release presets
vcpkg.json          # vcpkg manifest (add dependencies here)
include/
src/main.cpp        # only created if src/ has no .cpp files
vcpkg/              # vcpkg clone or submodule
```

Build:

```bash
cmake --preset debug
cmake --build --preset debug
```

Build output goes to `build/<preset>/`.

## Adding presets (cross-compiling, custom triplets)
Don't edit the generated presets. Add new ones that inherit from the hidden `vcpkg-base` preset, either in `CMakePresets.json` (shared with the team) or in `CMakeUserPresets.json` (personal, git-ignored):

```json
{
    "version": 6,
    "configurePresets": [
        {
            "name": "arm64-linux",
            "inherits": "vcpkg-base",
            "cacheVariables": {
                "CMAKE_BUILD_TYPE": "Release",
                "VCPKG_TARGET_TRIPLET": "arm64-linux",
                "VCPKG_CHAINLOAD_TOOLCHAIN_FILE": "${sourceDir}/cmake/toolchains/aarch64-linux-gnu.cmake"
            }
        }
    ]
}
```

`VCPKG_CHAINLOAD_TOOLCHAIN_FILE` is how you supply your own cross toolchain. vcpkg's toolchain file stays as `CMAKE_TOOLCHAIN_FILE` and loads yours.

## Using Clang
The presets don't name a compiler or generator, so CMake picks the platform default. To use Clang:

- **Linux:** `CXX=clang++ cmake --preset debug`, or add a preset that inherits `vcpkg-base` and sets `"CMAKE_CXX_COMPILER": "clang++"`.
- **Windows (Visual Studio generator):** add a preset with `"toolset": "ClangCL"`, or pass `cmake --preset debug -T ClangCL`.

Clear the build directory when you switch compilers.
