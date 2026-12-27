---
title: Guide
lead: Parsing options, DOM helpers, CSS styles, URLs and mutation observers.
---

## Parsing documents

`new HTML(html)` parses a string. To control parsing, pass a hash-list of options instead:

| Option | Meaning |
|---|---|
| `:html = html` | the HTML string to parse |
| `:bytes = rawBytes` | parse raw bytes; the encoding is auto-detected (BOM, then a `<meta charset>` prescan) and decoded to UTF-8 |
| `:scripting = true` | browser-style `<noscript>` handling (default `false`) |
| `:styles = true` | enable the CSS style engine during parsing, so `<style>` rules cascade (see below) |
| `:mutations = observer` | attach a `MutationObserver` before parsing, so parse-time mutations also fire events |

The document reports what was used: `doc.encoding()`, `doc.scripting()`, `doc.stylesEnabled()` and `doc.observerEnabled()` (the flag methods return `1` or `0`).

For fragments there is `doc.parseFragment(html)` (a `div` context) and `doc.parseFragmentIn(html, contextTag)`. For documents that arrive in pieces, `new HTMLParser([...])` accepts `:scripting`, `:styles` and `:mutations` too: `feed(chunk)` any number of times, then `finish()` returns the `HTML` document. Serialization beyond `html()`/`innerHTML()` is `serializeExt(options)` and `prettyHTML()` on both documents and nodes.

`examples/11_parsing_power.ring` covers all of this — fragments, the streaming parser, extended serialization, `:bytes` encoding detection, and scripting mode:

{{source:examples/11_parsing_power.ring}}

## Finding and navigating nodes

Beyond `find(selector)` (descendants matching a CSS selector), documents and nodes provide:

- `getElementById(id)`, `getElementsByTagName(tag)`, `getElementsByClassName(cls)` — the classic DOM lookups;
- `matches(selector)`, `closest(selector)`, `contains(other)` — tests and Ancestor search (the flags return `1` or `0`);
- `childNodes()`, `nodeType()`, `nodeName()`, `textContent()` — all child nodes including text and comments, the numeric type (1 element, 3 text, 8 comment, 11 fragment), the node name and the combined text;
- `cloneNode(deep)`, `replaceChild(newNode, oldNode)`, `appendChild(node)`, `insertBefore(node)`, `remove()`, `setTextContent(text)`, `setInnerHTML(html)`, `setInnerText(text)` — manipulation;
- `createComment(text)` and `createDocumentFragment()` on the document.

`examples/10_dom_helpers.ring` uses every one of them:

{{source:examples/10_dom_helpers.ring}}

## CSS styles and URLs

With `:styles = true` at parse time, `<style>` rules cascade into each element. The accessors then work on any node:

- `style(name)` — the cascaded value of a property, or `NULL`;
- `setStyle(name, value)` — set a property (`""` removes it), `removeStyle(name)` — remove all its declarations;
- `styleText()` / `setStyleText(cssText)` — all declarations as text, and parsing a declaration block such as `"color: red; width: 10px;"`.

> [!NOTE] Stylesheet rules apply only when the engine was enabled at parse time via `:styles`, because the cascade needs the rules while parsing. `doc.enableStyles()` on an already-parsed document still powers the accessors/mutators and elements inserted afterwards.

The `URL` class parses and resolves URLs per the WHATWG standard (`new URL(string)`, `new URL([:url = ref, :base = base])`), exposing `href()`, `scheme()`, `hostname()`, `port()`, `pathname()`, `search()`, `hash()`, `origin()`, `resolve(reference)` and `searchParams()` — a `URLSearchParams` with `getParam`, `getAll`, `has`, `append`, `set`, `delete`, `sort`, `entries`, `keys`, `values` and `toString`.

`examples/12_styles_and_url.ring` shows both:

{{source:examples/12_styles_and_url.ring}}

## Mutation observers

A `MutationObserver` dispatches DOM mutations to named global Ring functions. Handlers receive the affected node as a node pointer — wrap it with `new HTMLNode(node)` to use the node API. Only element nodes are dispatched.

| Handler | Called with |
|---|---|
| `:inserted = f` / `inserted(f)` | `f(node)` — a node was inserted |
| `:removed = f` / `removed(f)` | `f(node)` — a node was removed |
| `:moved = f` / `moved(f)` | `f(node)` — a node was moved within the tree |
| `:attrChanged = f` / `attrChanged(f)` | `f(node, name, oldValue, newValue)` — an attribute changed |

```ring
obs = new MutationObserver([:inserted = "onInserted"])
doc = new HTML([:html = html, :mutations = obs])

func onInserted node
	? "inserted: " + new HTMLNode(node).tag()
```

> [!WARNING] In Ring, top-level code must come before the first `func` or `class` — otherwise it is swallowed into the definition. The snippet above is a sketch: in a real program the `obs`/`doc` lines come first and the handler is defined after them.

Attach at parse time with `:mutations` (events fire during parsing too), or afterwards with `doc.enableObserver(observer)`; `doc.disableObserver()` detaches it and `doc.observerEnabled()` (returns `1` or `0`) tells whether one is attached. One observer per document. In Ring subthread VMs (`ringthreads` workers) callbacks are suppressed — the mutations still apply.

`examples/13_mutation_observer.ring` is the complete program:

{{source:examples/13_mutation_observer.ring}}

## Sources

All example programs are on the [Examples](examples.html) page, and every method is listed in the [Reference](reference.html).
