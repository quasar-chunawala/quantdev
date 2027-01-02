---
title: "Setting up a modern C++ dev environment"
author: "`dev::author`"
date: "2026-05-09"
categories: [C++]
subcategory: "Build & Tooling"
image: "cpp.jpg"
toc: true
toc-depth: 3
---

# Introduction

This blog post is a guide on setting up a modern C++ development environment. This can be especially helpful, if you are getting started with C++. 

![VS Code](image_01.png)

Here is a very brief primer on building C++ code.

## C++ Compiler

A compiler translates C++ source code into low-level machine code (targeted to a specific architecture, for example x86_64, ARM etc). More specifically, each source file is translated into an object file, that contains machine code. Object files are little pieces of machine code, that can be linked together. 

`gcc/g++`, `clang/clang++`, `msvc` are examples of major compilers.

## Build system

While a hobby project starts out simple enough that you can build it just using a compiler, as your system grows more complex, it can quickly become unwieldy. Sure enough, you can write a script, but you begin spending almost as much time working on build scripts as on real code. To make sure you aren't accidentally relying on stale libraries, you have your build script build every dependency in order every time you run it. Very quickly, you run into a classic problem of scale. 

Here is crash-course on build systems. A **build system** automates the compilation and linking of the source code in a code base into a library or executable. At a high-level build systems are tools or libraries that provide a way to **define** and **execute** a series of transformations from input data to output data that are memoized by caching them in an object store. 

Transformations are called **steps** or **rules** and define how to execute a task that generates zero or more outputs from one or more inputs. A rule is usually a **unit** of caching; i.e. **cache points** are the outputs of a rule, and **cache invalidations** must happen on the inputs of a rule. Rules are the like the edges of a graph, they can have dependencies on previous outputs, forming a **dependency graph**. The dependency graph must be a DAG.

Each invocation of the build tool is called a **build**. A **full build** or a **clean build** occurs when the cache is empty and all transformations are executed as a batch job. An **incremental build** occurs when the cache is partially full but some outputs are outdated and need to be rebuild. Deleting the cache is called **cleaning**. 

A build is **correct** or **sound** if all possible incremental builds have the same result as a full build. 

A build system without caching is called a **task runner** or **batch compiler**. Some examples of build systems are: `ninja`, GNU `make`, `docker build`, `rustc`. Some examples of task runners are: `just`, shell scripts.

In the context of builds, **build files** contain rule definitions, input and output declarations. 


## Toolchain

All of the above programming tools combined together form  a toolchain (a suite of tools used in a serial manner). Examples would be the GNU toolchain, the LLVM project.

## Meta-build system

Usually, a meta-build system runs a **configuration step** and requires another tool such as `ninja` for the actual **build step**. The meta-build system discovers the rules that need to be executed (often through a programmatic way to describe dependencies or through file globbing), and then **serializes** (persists) these rules into an action graph, which can be stored either in memory or on disk. On-disk serialized action graphs are themselves build files, in the sense, you can write them by hand but you wouldn't want to. 

If you've ever used CMake, you know that there are two steps involved : a **configure** step (`cmake -b build-dir`) and a build step `cmake --build -S source-dir`, An action graph is a serialization of all the build steps, with the ability to regenerate the graph by rerunning the configure step.

Some examples of meta-build systems are CMake, meson and autotools.

Not all meta-build systems serialize their action graph. `bazel` and `buck2` run persistent servers that store it in memory and allow querying it, but never serialize it to the disk. For large graphs, this requires a lot of memory.

## Language Servers

Most modern IDEs provide programnmers with sophisticated features like code completion, hover tooltips, finding symbols, jump-to-definitions, syntax highlighting etc. Language services used to be tightly embedded within the editor or IDE. Assume that there are $m$ code editors and $n$ language servers, we would need to write $m \times n$ ($m$-times-$n$) plugins to provide Visual Studio like sophisticated features for all programming languages on all code-editors.

The Language Server Protocol(LSP) reduces an $m \times n$ problem to an $m + n$ problem. LSP allows language communities to concentrate their efforts on building a single, high performing language server that can provide code completion, hover tooltips, jump-to-definition, find-references, while editor and client communities can concentrate on a building a single, intuitive, high-performing extension that can communicate with any language server. 

The LSP is a protocol for sending messages in a JSON-RPC format that allows the development tool to communicate with any language server. And a single language server can be reused in multiple development tools. 

## Debugger

Debuggers are the most valuable tool in any developer's kit. Debuggers allow you to step through the source code, inspect the values of variables, set breakpoints and much more.

## Debug Adapter Protocol(DAP)

The Debug Adapter Protocol(DAP) is an abstract protcol that allows any development tool to communicate with any debug-adapter. 

# Setup

This is my development environment setup on Arch.

- Compiler: clang++
- Debugger: lldb
- Language Server: [`clangd`](https://clangd.llvm.org/)
- Meta-build system: CMake
- Build system: `ninja`
- Integrated Development Environment: Visual Studio Code
- C++ code linter: clang-tidy
- Source code formatter: clang-format
- Source code documentation generator: doxygen
- Software package distribution management: CPack
- VCS(Version Control System): Git

## Packages

Debian/Ubuntu
```bash
LLVM_VER="19"
GCC_VER="16" 

PACKAGES=(
    ninja-build valgrind htop gcc-$GCC_VER g++-$GCC_VER
    clang-$LLVM_VER clangd-$LLVM_VER llvm-$LLVM_VER-dev
    clang-format-$LLVM_VER clang-tidy-$LLVM_VER
    libc++-$LLVM_VER-dev libc++abi-$LLVM_VER
    libpolly-$LLVM_VER-dev lld-$LLVM_VER lldb-$LLVM_VER
    cmake curl jq htop build-essential ripgrep snapd
    texlive-latex-base latexmk
)

sudo apt install "${PACMAN_PACKAGES[@]}"
```

Arch
```bash
#!/usr/bin/env bash
set -euo pipefail

# --- Official repo packages (pacman) ---
PACMAN_PACKAGES=(
  # LLVM / Clang toolchain (versioned slot from official repos)
  llvm
  clang          # clang++, clangd, clang-format, clang-tidy all bundled here
  libc++

  # GCC toolchain
  gcc            # includes g++

  # Build tools
  cmake ninja
  make           # equivalent of build-essential's make
  binutils       # equivalent of build-essential's binutils
  autoconf
  automake

  # Debugger / profiler
  lld lldb valgrind

  # Utilities
  curl jq htop ripgrep git

  # LaTeX
  texlive-basic       # equivalent of texlive-latex-base
  texlive-binextra    # includes latexmk
)

sudo pacman -Syu --needed --noconfirm "${PACMAN_PACKAGES[@]}"
```

## Visual Studio Extensions

I recommend the below VS Code extensions. You could create and optionally customize the below `.vscode/extensions.json`.

```json
{
    "recommendations": [
        "llvm-vs-code-extensions.vscode-clangd",
        "ms-vscode.cpptools-extension-pack",
        "ms-vscode-remote.vscode-remote-extensionpack",
        "cs128.cs128-clang-tidy",
        "donjayamanne.githistory",
        "josetr.cmake-language-support-vscode",
        "mhutchie.git-graph",
        "ms-vscode.cmake-tools",
        "vadimcn.vscode-lldb",
        "waderyan.gitblame",
        "xaver.clang-format",
        "github.vscode-pull-request-github",
        "ms-vsliveshare.vsliveshare"
    ]
}
```

