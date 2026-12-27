<div align="center">

<img src="img/logo.png" alt="RingHTML Logo" width="200">

# RingHTML

**A high-performance HTML5 parser with CSS selectors and DOM manipulation for the Ring programming language.**

[language-ring]: https://img.shields.io/badge/language-Ring-2D54CB.svg?style=for-the-badge&labelColor=414868
[last-commit]: https://img.shields.io/github/last-commit/ysdragon/ring-html?style=for-the-badge&logo=github&logoColor=C0CAF5&labelColor=414868&color=8c73cc
[release-version]: https://img.shields.io/badge/dynamic/regex?url=https%3A%2F%2Fraw.githubusercontent.com%2Fysdragon%2Fring-html%2Fmaster%2Fpackage.ring&search=%3Aversion\s*%3D\s*%22([^%22]%2B)%22&replace=%241&style=for-the-badge&label=version&labelColor=414868&color=7664C6
[license]: https://img.shields.io/github/license/ysdragon/ring-html?style=for-the-badge&logo=opensourcehardware&label=License&logoColor=C0CAF5&labelColor=414868&color=8c73cc
[issues]: https://img.shields.io/github/issues/ysdragon/ring-html?style=for-the-badge&logo=github&logoColor=C0CAF5&labelColor=414868&color=8c73cc
[docs]: https://img.shields.io/badge/docs-online-2D54CB.svg?style=for-the-badge&labelColor=414868&color=8c73cc

[![][language-ring]](https://ring-lang.github.io/)
[![][last-commit]](https://github.com/ysdragon/ring-html/pulse)
[![][release-version]](https://github.com/ysdragon/ring-html/releases/latest)
[![][docs]](https://ysdragon.github.io/ring-html/)
[![][license]](https://github.com/ysdragon/ring-html/blob/main/LICENSE)
[![][issues]](https://github.com/ysdragon/ring-html/issues)

</div>

RingHTML is a powerful Ring library for parsing and manipulating HTML documents. It provides a simple and intuitive API for extracting data, navigating the DOM tree, and building HTML programmatically.

This project is made possible by the blazing-fast [Lexbor](https://github.com/lexbor/lexbor) HTML5 parser.

## ✨ Features

- **High-Performance:** Powered by Lexbor, one of the fastest HTML5 parsers available.
- **CSS Selectors:** Full support for CSS selectors (`#id`, `.class`, `tag`, `parent child`, etc.).
- **DOM Navigation:** Traverse parent, children, siblings, first/last child with ease.
- **DOM Manipulation:** Create, modify, insert, and remove nodes programmatically.
- **Content Extraction:** Extract text, HTML, innerHTML, and attributes from any element.
- **Unicode Support:** Full international character support for multilingual content.

## 🚀 Getting Started

Follow these instructions to get the RingHTML library up and running on your system.

### Prerequisites

- **[Ring](https://ring-lang.github.io/download.html):** Ensure you have Ring language version 1.27 or higher installed.

### Installation

#### Install using Ring Package Manager (**RingPM**)

```sh
ringpm install ring-html from ysdragon
```

## 💻 Usage

Parsing HTML and extracting data is straightforward. Here's a simple example:

```ring
# Load the RingHTML library
load "html.ring"

# Parse an HTML document
doc = new HTML('
<html>
<body>
    <h1 class="title">Welcome to RingHTML!</h1>
    <div class="content">
        <p>This is a <strong>powerful</strong> HTML parser.</p>
        <ul>
            <li><a href="/docs">Documentation</a></li>
            <li><a href="/examples">Examples</a></li>
        </ul>
    </div>
</body>
</html>
')

# Find elements using CSS selectors
title = doc.find("h1.title")[1]
see "Title: " + title.text() + nl

# Extract all links
links = doc.find("a")
for link in links
    see "Link: " + link.text() + " -> " + link.attr("href") + nl
next
```

For more advanced examples, see the [`examples/`](examples/) directory.

## 📖 Documentation

The full documentation is online at **[ysdragon.github.io/ring-html](https://ysdragon.github.io/ring-html/)**: a getting-started guide, a guide to parsing, DOM helpers, styles, URLs and mutation observers, the examples, and a complete API reference generated from the source. Its pages are Markdown files in [`docs/`](docs/), built with [ringdoc](https://github.com/ringpackages/ringdoc).

## 📚 API Reference

### HTML Class

The main document parser class.

| Method | Description |
|--------|-------------|
| `new HTML(html)` | Parse HTML string and create document |
| `new HTML([:html = html, :scripting = true/false])` | Parse with options; `:scripting` enables browser-style `<noscript>` handling (default `false`) |
| `new HTML([:styles = true])` | Parse with the CSS style engine enabled, so `<style>` rules cascade into `node.style()` (combine with `:html` or `:bytes`) |
| `new HTML([:mutations = observer])` | Attach a `MutationObserver` before parsing, so parse-time mutations also fire events |
| `enableObserver(observer)` | Attach a `MutationObserver` to an already-parsed document |
| `disableObserver()` | Detach the current observer |
| `observerEnabled()` | Whether an observer is attached → `1` (true) or `0` (false) |
| `enableStyles()` | Enable the CSS style engine on an already-parsed document (powers style accessors/mutators; stylesheet rules themselves apply when enabled at parse time via `:styles`) |
| `stylesEnabled()` | Whether the CSS style engine is enabled for this document → `1` (true) or `0` (false) |
| `new HTML([:bytes = rawBytes])` | Parse raw bytes, auto-detecting the encoding (BOM / `<meta charset>` prescan) and decoding to UTF-8 |
| `encoding()` | Get the detected encoding name (e.g. `"windows-1251"`, `"utf-8"`) |
| `scripting()` | Get whether scripting was enabled for this document → `1` (true) or `0` (false) |
| `find(selector)` | Find all elements matching CSS selector → `[HTMLNode, ...]` |
| `findAttr(selector, attrName)` | Find all elements matching CSS selector and return attribute values → `[string, ...]` |
| `getElementById(id)` | Get the first element with the given id → `HTMLNode` or `NULL` |
| `getElementsByTagName(tagName)` | Get all elements with the given tag name → `[HTMLNode, ...]` |
| `getElementsByClassName(className)` | Get all elements with the given class name → `[HTMLNode, ...]` |
| `body()` | Get the `<body>` element → `HTMLNode` |
| `head()` | Get the `<head>` element → `HTMLNode` |
| `root()` / `html()` | Get the `<html>` root element → `HTMLNode` |
| `createNode(tagName)` | Create a new element → `HTMLNode` |
| `createTextNode(text)` | Create a new text node → `HTMLNode` |
| `createComment(text)` | Create a new comment node → `HTMLNode` |
| `createDocumentFragment()` | Create a new document fragment → `HTMLNode` |
| `parseFragment(html)` | Parse an HTML fragment in a `div` context; returns a root `HTMLNode` whose children are the parsed nodes |
| `parseFragmentIn(html, contextTag)` | Parse an HTML fragment in the context of a tag (e.g. `"table"`, `"tr"`, `"title"`) |
| `serializeExt(options)` | Serialize the document with the extended serializer (see `HTMLNode.serializeExt`) |
| `prettyHTML()` | Serialize the document with pretty-printing |

### HTMLNode Class

Represents a DOM node with full navigation and manipulation capabilities.

#### Content Extraction

| Method | Description |
|--------|-------------|
| `text()` / `textContent()` | Get combined text content of node and children |
| `setTextContent(text)` | Set text content, replacing all children |
| `html()` | Get outer HTML (includes the tag itself) |
| `innerHTML()` | Get inner HTML (children only) |
| `tag()` | Get tag name (e.g., `"div"`, `"p"`) |
| `serializeExt(options)` | Extended serialization with options hash (`:pretty`, `:indent`, `:skipComments`, `:skipWhitespace`, `:replaceNewline`, `:raw`, `:withoutClosing`, `:withNamespace`, `:fullDoctype`, `:childrenOnly`) |
| `prettyHTML()` | Pretty-printed serialization of this node |

#### CSS Style

| Method | Description |
|--------|-------------|
| `style(name)` | Get the cascaded value of a CSS property (from `<style>` rules and the `style` attribute) → `string` or `NULL` |
| `setStyle(name, value)` | Set a CSS property (setting `""` removes it) |
| `removeStyle(name)` | Remove all declarations for a CSS property from this element |
| `styleText()` | Get all CSS declarations applying to this element as text |
| `setStyleText(cssText)` | Parse and apply CSS declarations (e.g. `"color: red; width: 10px;"`) |

Styles cascade from `<style>` elements only when the document was parsed with
`:styles = true` (see `HTML`); the style accessors enable the style engine
automatically otherwise.

#### Attributes

| Method | Description |
|--------|-------------|
| `attr(name)` | Get attribute value |
| `has_attr(name)` | Check if attribute exists → `1` (true) or `0` (false) |
| `attributes()` | Get all attributes → `[[name, value], ...]` |
| `setAttribute(name, value)` | Set or update attribute |
| `removeAttribute(name)` | Remove an attribute |

#### Navigation

| Method | Description |
|--------|-------------|
| `find(selector)` | Find descendants matching selector |
| `findAttr(selector, attrName)` | Find descendants matching selector and return attribute values → `[string, ...]` |
| `getElementById(id)` | Get the first descendant with the given id → `HTMLNode` or `NULL` |
| `getElementsByTagName(tagName)` | Get all descendants with the given tag name → `[HTMLNode, ...]` |
| `getElementsByClassName(className)` | Get all descendants with the given class name → `[HTMLNode, ...]` |
| `matches(selector)` | Check whether this node matches the CSS selector → `1` (true) or `0` (false) |
| `closest(selector)` | Get the nearest ancestor (including self) matching the selector → `HTMLNode` or `NULL` |
| `contains(other)` | Check whether `other` is this node or one of its descendants → `1` (true) or `0` (false) |
| `parent()` | Get parent node |
| `children()` | Get all child nodes → `[HTMLNode, ...]` |
| `childNodes()` | Get all child nodes, including text and comment nodes |
| `nodeType()` | Get the numeric node type (1=element, 3=text, 8=comment, 11=fragment, ...) |
| `nodeName()` | Get the node name (tag name for elements, `#text`/`#comment`/... otherwise) |
| `firstChild()` | Get first child element |
| `lastChild()` | Get last child element |
| `next_sibling()` | Get next sibling node |
| `prev_sibling()` | Get previous sibling node |

#### Manipulation

| Method | Description |
|--------|-------------|
| `appendChild(node)` | Append a child node |
| `replaceChild(newNode, oldNode)` | Replace an existing child node |
| `cloneNode(deep)` | Clone this node; pass `1` to also clone its children → `HTMLNode` |
| `insertBefore(node)` | Insert node before this one |
| `insertAfter(node)` | Insert node after this one |
| `remove()` | Remove this node from DOM |
| `setInnerText(text)` | Set text content, replacing all children |
| `setInnerHTML(html)` | Set inner HTML, replacing all children |

### MutationObserver Class

Observes DOM mutations and dispatches them to named global Ring functions.
Handlers receive the affected node as a node pointer — wrap it with
`new HTMLNode(node)` to use the node API. Only element nodes are dispatched.

| Method | Description |
|--------|-------------|
| `new MutationObserver([:inserted = f, :removed = f, :moved = f, :attrChanged = f])` | Create an observer from handler names |
| `inserted(funcName)` | Handler called when a node is inserted → `f(node)` |
| `removed(funcName)` | Handler called when a node is removed → `f(node)` |
| `moved(funcName)` | Handler called when a node is moved → `f(node)` |
| `attrChanged(funcName)` | Handler called on attribute changes → `f(node, name, oldValue, newValue)` |

```ring
obs = new MutationObserver([:inserted = "onInserted"])
doc = new HTML([:html = html, :mutations = obs])

func onInserted node
	? "inserted: " + new HTMLNode(node).tag()
```

Notes: one observer per document. Events fire during parsing (when attached
via `:mutations`) and for later mutations. In Ring subthread VMs
(`ringthreads` workers) callbacks are suppressed — mutations still apply.

### HTMLParser Class

Chunked (streaming) parser for feeding HTML incrementally:

| Method | Description |
|--------|-------------|
| `new HTMLParser([:scripting = true/false])` | Create a streaming parser |
| `feed(chunk)` | Feed one chunk of HTML |
| `finish()` | Finish parsing → `HTML` document |

```ring
parser = new HTMLParser([])
parser.feed("<html><body><h")
parser.feed("1>Split tag</h1></body></html>")
doc = parser.finish()
```

### URL Class

WHATWG-compliant URL parsing and resolution:

| Method | Description |
|--------|-------------|
| `new URL(string)` | Parse an absolute URL |
| `new URL([:url = ref, :base = base])` | Resolve `ref` against a base URL |
| `href()` / `toString()` | Full serialized URL |
| `scheme()` / `protocol()` | Scheme without / with trailing colon |
| `username()` / `password()` | Credentials |
| `hostname()` / `host()` / `port()` | Host name, `host[:port]`, port (`NULL` if none) |
| `pathname()` | The path |
| `search()` | Query including `?`, or `""` |
| `hash()` | Fragment including `#`, or `""` |
| `origin()` | `scheme://host[:port]`, or `"null"` |
| `searchParams()` | Query parameters as `URLSearchParams` |
| `resolve(reference)` | Resolve a relative reference against this URL → `URL` |

### URLSearchParams Class

| Method | Description |
|--------|-------------|
| `new URLSearchParams(query)` | Parse a query string (leading `?` optional) |
| `getParam(name)` | First value for `name`, or `NULL` (`get` is a Ring keyword) |
| `getAll(name)` | All values for `name` → `[string, ...]` |
| `has(name)` | Whether `name` exists → `1` (true) or `0` (false) |
| `append(name, value)` | Append a pair (duplicates kept) |
| `set(name, value)` | Set a pair, replacing existing entries |
| `delete(name)` | Delete all pairs with `name` |
| `sort()` | Sort pairs by name |
| `entries()` | All `[name, value]` pairs in order |
| `keys()` / `values()` | All names / values in order |
| `toString()` | Serialize to a query string |

## 🛠️ Development

If you want to contribute to the development of RingHTML or build it from source, follow these steps.

### Prerequisites

- **CMake:** Version 3.16 or higher.
- **C Compiler:** A C compiler compatible with your platform (e.g., GCC, Clang, MSVC).
- **[Ring](https://github.com/ring-lang/ring):** You need to have the Ring language source code available on your machine.

### Build Steps

1. **Clone the Repository:**
   ```sh
   git clone https://github.com/ysdragon/ring-html.git --recursive
   cd ring-html
   ```

2. **Set the `RING` Environment Variable:**
   Before running CMake, set the `RING` environment variable to point to the Ring language source code.
   - **Windows (Command Prompt):**
     ```cmd
     set RING=X:\path\to\ring
     ```
   - **Windows (PowerShell):**
     ```powershell
     $env:RING = "X:\path\to\ring"
     ```
   - **Unix/Linux/macOS:**
     ```bash
     export RING=/path/to/ring
     ```

3. **Configure with CMake:**
   ```sh
   mkdir build
   cd build
   cmake ..
   ```

4. **Build the Project:**
   ```sh
   cmake --build .
   ```

The compiled library will be placed in the `lib/<os>/<arch>` directory.

### Building the Documentation

The site is made with [ringdoc](https://github.com/ringpackages/ringdoc) from the Markdown pages in `docs/src`:

```sh
ringpm install ringdoc from ringpackages
cd docs
ringdoc build
```

The built site is written to `docs/site` (not committed); GitHub Actions builds it and publishes it to GitHub Pages on every push to `master`.

## Platform Support

| Platform | Architectures |
|----------|---------------|
| Linux | amd64, arm64 |
| macOS | amd64, arm64 |
| FreeBSD | amd64, arm64 |
| Windows | x64, x86, ARM64 |

## 🤝 Contributing

Contributions are welcome! If you have ideas for improvements or have found a bug, please open an issue or submit a pull request.

## 📄 License

This project is licensed under the MIT License. See the [`LICENSE`](LICENSE) file for details.