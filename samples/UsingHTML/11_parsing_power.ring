# RingHTML Example 11: Parsing Power
# This example demonstrates fragment parsing, extended serialization
# (pretty-printing and options), the scripting flag, encoding-aware
# byte parsing, and chunked (streaming) parsing.

load "html.ring"

see "=== RingHTML: Parsing Power Example ===" + nl + nl

# --- Fragment parsing ---
doc = new HTML('
<!DOCTYPE html>
<html>
<body>
<table id="t"><tr><td>old</td></tr></table>
<div id="host"></div>
</body>
</html>
')

frag = doc.parseFragment("<li>One</li><li>Two</li>")
see "parseFragment(li): " + len(frag.children()) + " top-level nodes, first text: " + frag.children()[1].text() + nl

rowFrag = doc.parseFragmentIn("<tr><td>New</td></tr>", "table")
table = doc.getElementById("t")
for child in rowFrag.children()
	table.appendChild(child)
next
see "After grafting table fragment, td texts: "
for cell in doc.find("td")
	see cell.text() + " "
next
see nl

host = doc.getElementById("host")
box = doc.parseFragment('<p class="x">Injected</p><!-- note -->')
for child in box.childNodes()
	host.appendChild(child)
next
see "Host innerHTML after grafting fragment: " + host.innerHTML() + nl + nl

# --- Extended serialization ---
see "--- prettyHTML() of #host ---" + nl
see host.prettyHTML() + nl
see "--- serializeExt (skip comments) ---" + nl
see host.serializeExt([:skipComments = true]) 

# --- Scripting flag (<noscript> handling) ---
cFixture = '<html><head><noscript><link rel="stylesheet" href="x.css"></noscript></head><body><noscript><p>no js</p></noscript></body></html>'

plain = new HTML([:html = cFixture])
cDesc = "parsed as elements"
if len(plain.head().find("link")) = 0
	cDesc = "treated as text"
ok
see nl + "Scripting off (default), head <link>: " + cDesc + " (scripting=" + plain.scripting() + ")" + nl

scripted = new HTML([:html = cFixture, :scripting = true])
cDesc = "parsed as elements"
if len(scripted.head().find("link")) = 0
	cDesc = "treated as text"
ok
see "Scripting on, head <link>: " + cDesc + " (scripting=" + scripted.scripting() + ")" + nl

# --- Encoding-aware byte parsing ---
# "Привет" (Privet) encoded in windows-1251, as it would arrive over the wire
cBytes = ""
for code in [207, 240, 232, 226, 229, 242]
	cBytes += char(code)
next
cRaw = '<html><head><meta charset="windows-1251"></head><body><h1>' + cBytes + '</h1></body></html>'
byteDoc = new HTML([:bytes = cRaw])
see "Detected encoding: " + byteDoc.encoding() + nl
see "Decoded h1 text: " + byteDoc.find("h1")[1].text() + nl

# UTF-8 with BOM
cRawUtf8 = char(239) + char(187) + char(191) + '<html><body><p>bom ok</p></body></html>'
bomDoc = new HTML([:bytes = cRawUtf8])
see "BOM document encoding: " + bomDoc.encoding() + ", text: " + bomDoc.find("p")[1].text() + nl + nl

# --- Chunked (streaming) parsing ---
parser = new HTMLParser([])
parser.feed("<html><body><h")
parser.feed("1>Split tag</h1><p>Chunked paragraph</p></body></html>")
streamDoc = parser.finish()
see "Chunked parse h1: " + streamDoc.find("h1")[1].text() + nl
see "Chunked parse p: " + streamDoc.find("p")[1].text() + nl

see nl + "Done!" + nl
