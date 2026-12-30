<#
.SYNOPSIS
    Scaffold a vcpkg-managed C++23 CMake project in the current directory (Windows).

.PARAMETER Name
    Project / executable name (default: HelloWorld).

.PARAMETER Submodule
    Add vcpkg as a git submodule (pinned) instead of a local clone.

.PARAMETER Force
    Overwrite existing CMakeLists.txt / CMakePresets.json.

.PARAMETER Help
    Show usage.

.EXAMPLE
    .\vcpkg-scaffold.ps1 -Name HelloWorld -Submodule
#>
[CmdletBinding()]
param(
    [Alias('n', 'ProjectName')]
    [string]$Name = 'HelloWorld',

    [Alias('s')]
    [switch]$Submodule,

    [Alias('f')]
    [switch]$Force,

    [Alias('h')]
    [switch]$Help
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

if ($Help) {
    Get-Help $PSCommandPath -Detailed
    exit 0
}

function Fail([string]$Message) {
    Write-Error "Error: $Message" -ErrorAction Continue
    exit 1
}

function Invoke-Native {
    param([string]$Command, [string[]]$Arguments = @())
    & $Command @Arguments
    if ($LASTEXITCODE -ne 0) {
        Fail "'$Command $($Arguments -join ' ')' failed with exit code $LASTEXITCODE"
    }
}

# Append a line to .gitignore if it isn't already present.
function Add-GitIgnore([string]$Line) {
    if (-not (Test-Path .gitignore)) {
        New-Item -ItemType File .gitignore | Out-Null
    }
    $existing = @(Get-Content .gitignore)
    if ($existing -notcontains $Line) {
        Add-Content -Path .gitignore -Value $Line
    }
}

# Write a file as UTF-8 (no BOM) with LF line endings, unless it exists and -Force wasn't given.
function Write-ScaffoldFile([string]$Path, [string]$Content) {
    if ((Test-Path $Path) -and -not $Force) {
        Write-Host "Skipping $Path (already exists, use -Force to overwrite)"
        return
    }
    Write-Host "Writing $Path"
    $full = Join-Path (Get-Location).Path $Path
    $normalized = ($Content -replace "`r`n", "`n").TrimStart("`n")
    if (-not $normalized.EndsWith("`n")) { $normalized += "`n" }
    [System.IO.File]::WriteAllText($full, $normalized, (New-Object System.Text.UTF8Encoding $false))
}

if ($Name -notmatch '^[A-Za-z_][A-Za-z0-9_-]*$') {
    Fail "Invalid project name '$Name' (use letters, digits, '_' or '-', not starting with a digit)"
}

foreach ($tool in 'git', 'cmake') {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
        Fail "'$tool' is required but was not found on PATH"
    }
}

Write-Host "Creating project with name: $Name"

if ($Submodule) {
    Write-Host 'Using vcpkg as a git submodule'
    # Windows PowerShell 5.1 turns redirected native stderr into errors; don't let that stop the script.
    $prevPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    git rev-parse --is-inside-work-tree 2>&1 | Out-Null
    $insideRepo = ($LASTEXITCODE -eq 0)
    $ErrorActionPreference = $prevPreference
    if (-not $insideRepo) {
        Fail '-Submodule requires running inside a git repository'
    }

    $existingPath = $null
    if (Test-Path .gitmodules) {
        $existingPath = git config -f .gitmodules --get submodule.vcpkg.path
    }
    if ($existingPath) {
        Write-Host 'vcpkg submodule already present'
    }
    else {
        Invoke-Native git @('submodule', 'add', 'https://github.com/microsoft/vcpkg.git', 'vcpkg')
    }
    Invoke-Native git @('submodule', 'update', '--init', 'vcpkg')
}
else {
    if (Test-Path vcpkg) {
        Write-Host 'vcpkg directory already present, skipping clone'
    }
    else {
        Write-Host 'Cloning vcpkg locally'
        Invoke-Native git @('clone', 'https://github.com/microsoft/vcpkg.git', 'vcpkg')
    }
    # A local (unpinned) clone shouldn't be committed.
    Add-GitIgnore 'vcpkg/'
}

Add-GitIgnore 'build/'
Add-GitIgnore 'vcpkg_installed/'
Add-GitIgnore 'CMakeUserPresets.json'

Write-Host 'Creating directories'
New-Item -ItemType Directory -Force include, src | Out-Null

Write-Host 'Running vcpkg bootstrap'
Invoke-Native '.\vcpkg\bootstrap-vcpkg.bat' @('-disableMetrics')

if (Test-Path vcpkg.json) {
    Write-Host "vcpkg.json already present, skipping 'vcpkg new'"
}
else {
    Write-Host 'Creating vcpkg manifest'
    Invoke-Native '.\vcpkg\vcpkg.exe' @('new', '--application')
}

if (-not (Get-ChildItem -Path src -Filter *.cpp -Recurse -File)) {
    Write-ScaffoldFile 'src/main.cpp' @'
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
'@
}

Write-Host 'Setting up CMake'

$cmakeLists = @'
cmake_minimum_required(VERSION 3.25)

project(__PROJECT_NAME__ LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 23)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

# Sources
file(GLOB_RECURSE SOURCES CONFIGURE_DEPENDS src/*.cpp)
add_executable(${PROJECT_NAME} ${SOURCES})

# Include paths
target_include_directories(${PROJECT_NAME} PRIVATE include)

# Link libraries (add vcpkg dependencies here)
# find_package(fmt CONFIG REQUIRED)
# target_link_libraries(${PROJECT_NAME} PRIVATE fmt::fmt)
'@
Write-ScaffoldFile 'CMakeLists.txt' $cmakeLists.Replace('__PROJECT_NAME__', $Name)

Write-ScaffoldFile 'CMakePresets.json' @'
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
'@

Write-Host 'Done. Configure and build with:'
Write-Host '  cmake --preset debug'
Write-Host '  cmake --build --preset debug'
