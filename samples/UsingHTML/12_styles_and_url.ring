# RingHTML Example 12: CSS Styles and URL Utilities
# This example demonstrates the style engine (cascaded property access
# and mutation) and the URL / URLSearchParams classes.

load "html.ring"

see "=== RingHTML: Styles and URL Example ===" + nl + nl

# --- CSS style access ---
doc = new HTML([:html = '
<html>
<head>
<style>
p { color: red; margin-top: 4px; }
.note { color: blue; font-weight: bold; }
#target { color: green; }
</style>
</head>
<body>
<p id="plain">Plain</p>
<p id="cls" class="note">Classy</p>
<p id="target" class="note" style="color: purple; letter-spacing: 2px;">Target</p>
</body>
</html>
', :styles = true])

plain = doc.getElementById("plain")
cls = doc.getElementById("cls")
target = doc.getElementById("target")

see "Styles enabled (parsed with :styles = true): " + doc.stylesEnabled() + nl
see "plain color (element rule): " + plain.style("color") + nl
see "plain margin-top: " + plain.style("margin-top") + nl
see "cls color (class beats element): " + cls.style("color") + nl
see "cls font-weight: " + cls.style("font-weight") + nl
see "target color (inline beats id/class): " + target.style("color") + nl
see "target letter-spacing (inline): " + target.style("letter-spacing") + nl
see "target font-weight (from .note): " + target.style("font-weight") + nl
see "plain opacity (unset): " + isNull(plain.style("opacity")) + nl
see "target styleText(): " + target.styleText() + nl

plain.setStyle("color", "orange")
see "After setStyle(plain, color=orange): " + plain.style("color") + nl

plain.setStyleText("text-align: center; border: 1px solid black;")
see "After setStyleText, plain text-align: " + plain.style("text-align") + nl
see "plain styleText(): " + plain.styleText() + nl

target.removeStyle("color")
cDesc = "still set"
if isNull(target.style("color"))
	cDesc = "NULL (removed)"
ok
see "After removeStyle(target, color): " + cDesc + nl + nl

# --- URL parsing and resolution ---
u = new URL("https://user:pass@example.com:8080/docs/page.html?q=ring&lang=en#top")
see "href:     " + u.href() + nl
see "scheme:   " + u.scheme() + nl
see "protocol: " + u.protocol() + nl
see "username: " + u.username() + nl
see "password: " + u.password() + nl
see "hostname: " + u.hostname() + nl
see "host:     " + u.host() + nl
see "port:     " + u.port() + nl
see "pathname: " + u.pathname() + nl
see "search:   " + u.search() + nl
see "hash:     " + u.hash() + nl
see "origin:   " + u.origin() + nl
see "resolve ../index.html:  " + u.resolve("../index.html").href() + nl
see "resolve other.html:     " + u.resolve("other.html").href() + nl
see "resolve /root.html:     " + u.resolve("/root.html").href() + nl
see "resolve //cdn.example.com/x.js: " + u.resolve("//cdn.example.com/x.js").href() + nl
see "resolve ?page=2:        " + u.resolve("?page=2").href() + nl
see "resolve #sec2:          " + u.resolve("#sec2").href() + nl + nl

# --- URLSearchParams ---
sp = u.searchParams()
see "searchParams.getParam(q): " + sp.getParam("q") + nl
see "searchParams.has(lang): " + sp.has("lang") + nl
see "searchParams.getParam(missing) is NULL: " + isNull(sp.getParam("missing")) + nl

params = new URLSearchParams("?a=1&a=2&b=hello+world&c=%26")
see "getAll(a): "
for value in params.getAll("a")
	see value + " "
next
see nl
see "getParam(c) decoded: " + params.getParam("c") + nl
params.append("d", "4")
params.set("a", "9")
see "After append/set, getAll(a): "
for value in params.getAll("a")
	see value + " "
next
see nl
params.delete("b")
see "After delete(b), toString: " + params.toString() + nl
see "keys: "
for value in params.keys()
	see value + " "
next
see nl
see "values: "
for value in params.values()
	see value + " "
next
see nl
see "entries: "
for entry in params.entries()
	see entry[1] + "=" + entry[2] + " "
next
see nl

sorted = new URLSearchParams("z=1&m=2&a=3")
sorted.sort()
see "After sort: " + sorted.toString() + nl + nl

# --- Absolutizing links while scraping ---
page = new HTML('<html><body><a href="page2.html">next</a><a href="/about">about</a></body></html>')
base = new URL("https://example.com/blog/post.html")
for link in page.find("a")
	see "Link " + link.attr("href") + " -> " + base.resolve(link.attr("href")).href() + nl
next

see nl + "Done!" + nl
