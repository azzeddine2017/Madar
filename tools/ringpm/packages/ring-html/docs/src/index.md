---
title: Overview
lead: RingHTML is a high-performance HTML5 parser with CSS selectors and DOM manipulation for Ring, built on the Lexbor parser.
---

## What RingHTML does

RingHTML parses HTML documents (and XML/SVG fragments) into a DOM you can query with CSS selectors, navigate, read and modify — the same jobs a browser's `document` does, from a Ring program. URL parsing and resolution (WHATWG) and `URLSearchParams` are included.

## Features

- **High performance:** powered by [Lexbor](https://github.com/lexbor/lexbor), one of the fastest HTML5 parsers available.
- **CSS selectors:** `#id`, `.class`, `tag`, `parent child`, attribute selectors, groups, and more.
- **DOM navigation:** parent, children, siblings, first/last child.
- **DOM manipulation:** create, modify, insert, clone and remove nodes programmatically.
- **Content extraction:** text, HTML, innerHTML, attributes and CSS styles from any element.
- **Advanced parsing:** fragments, chunked streaming parsing, encoding detection from raw bytes, and extended/pretty serialization.
- **CSS style engine:** `<style>` rules cascade into `node.style()` when styles are enabled at parse time.
- **Mutation observers:** named global handlers for insertions, removals, moves and attribute changes.
- **Unicode support:** full international character support for multilingual content.

## Install

```bash
ringpm install ring-html from ysdragon
```

Then `load "html.ring"` in your program. See [Getting started](getting-started.html) for prerequisites and a first program.

## Contents

| Page | What it has |
|---|---|
| [Getting started](getting-started.html) | prerequisites, installation and a first program with its output |
| [Guide](guide.html) | parsing options, DOM helpers, CSS styles, URLs and mutation observers |
| [Examples](examples.html) | a card for each example program, with its source |
| [Reference](reference.html) | the package facts and every class and method, generated from the source comments |
| [Development](development.html) | building the library from source and rebuilding this documentation |
