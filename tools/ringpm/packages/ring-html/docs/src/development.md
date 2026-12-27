---
title: Development
lead: Build RingHTML from source, and rebuild this documentation.
---

## Prerequisites

- **CMake** 3.16 or higher.
- **A C compiler** for your platform (GCC, Clang or MSVC).
- **Ring**, with its source code available (the build links against it).

## Build steps

1. Clone the repository with its submodules (the Lexbor parser):

```bash
git clone https://github.com/ysdragon/ring-html.git --recursive
cd ring-html
```

2. Point the `RING` environment variable at the Ring source folder:

```bash
export RING=/path/to/ring
```

On Windows use `set RING=X:\path\to\ring` (Command Prompt) or `$env:RING = "X:\path\to\ring"` (PowerShell).

3. Configure and build:

```bash
mkdir build
cd build
cmake ..
cmake --build .
```

The compiled library is placed in `lib/<os>/<arch>` (for example `lib/linux/amd64/libring_html.so`).

## Platform support

| Platform | Architectures |
|---|---|
| Linux | amd64, arm64 |
| macOS | amd64, arm64 |
| FreeBSD | amd64, arm64 |
| Windows | x64, x86, ARM64 |

## Building this documentation

The site is made with [ringdoc](https://github.com/ringpackages/ringdoc). Install it and rebuild:

```bash
ringpm install ringdoc from ringpackages
cd docs
ringdoc build
```

The `{{reference:}}`, `{{index:}}` and `{{package:}}` blocks are generated from `src/` and `package.ring`, so the [Reference](reference.html) page needs no hand editing — write the doc comment above a class or method in the source and it appears here.

> [!NOTE] The built site (`docs/site`) is not committed. GitHub Actions builds it instead (`.github/workflows/docs.yml`, using `ringpackages/ring-action`) and publishes it to GitHub Pages on every push to `master` that touches the documentation, the examples or the source.

## Contributing

Contributions are welcome! If you have ideas for improvements or have found a bug, please open an issue or submit a pull request on [GitHub](https://github.com/ysdragon/ring-html).
