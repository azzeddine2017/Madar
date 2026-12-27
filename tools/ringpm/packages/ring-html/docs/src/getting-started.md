---
title: Getting started
lead: Install RingHTML and parse your first document.
---

## Prerequisites

- **Ring 1.27 or higher** installed — see the [Ring download page](https://ring-lang.github.io/download.html).

## Install

```bash
ringpm install ring-html from ysdragon
```

## A first program

This program parses an HTML document, finds elements with CSS selectors and prints their text. It is `examples/01_basic_parsing.ring`:

{{file:examples/01_basic_parsing.ring}}

Its output:

```output
=== RingHTML: Basic HTML Parsing Example ===

✅ HTML document parsed successfully!

✅ Body element found: BODY
Body HTML content:
<body>
	<h1>Welcome to RingHTML</h1>
	<div class="content">
		<p>This is a paragraph with <strong>bold text</strong> and <a href="#">a link</a>.</p>
		<p>This is another paragraph.</p>
	</div>


</body>


Done!
```

> [!NOTE] Run any example yourself with `ring examples/<name>.ring` (after `ringpm install ring-html from ysdragon`). The outputs shown here are the ones the example programs print.

## Next steps

| Page | What it has |
|---|---|
| [Guide](guide.html) | parsing options, DOM helpers, styles, URLs and mutation observers, with real outputs |
| [Examples](examples.html) | every example program with its source |
| [Reference](reference.html) | all classes and methods |
