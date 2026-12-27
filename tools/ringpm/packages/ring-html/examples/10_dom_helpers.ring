# RingHTML Example 10: DOM Helper Methods
# This example demonstrates getElementById, getElementsByTagName/ClassName,
# matches, closest, cloneNode, replaceChild, childNodes, nodeType/nodeName,
# textContent, contains, createComment and createDocumentFragment.

load "html.ring"

see "=== RingHTML: DOM Helpers Example ===" + nl + nl

doc = new HTML('
<html>
<head><title>DOM Helpers</title></head>
<body>
<div id="main" class="container primary">
<p class="intro">Hello <b>World</b></p>
<p id="second">Second</p>
<!-- a comment -->
<ul id="list"><li>One</li><li>Two</li></ul>
</div>
<div id="other"><span>Elsewhere</span></div>
</body>
</html>
')

# --- getElementById / getElementsByTagName / getElementsByClassName ---
main = doc.getElementById("main")
cDesc = "NULL"
if not isNull(main)
	cDesc = main.tag() + " (class=" + main.attr("class") + ")"
ok
see "getElementById(main): " + cDesc + nl

cDesc = "found"
if isNull(doc.getElementById("missing"))
	cDesc = "NULL"
ok
see "getElementById(missing): " + cDesc + nl

paragraphs = doc.getElementsByTagName("p")
see "getElementsByTagName(p): " + len(paragraphs) + " nodes" + nl

intros = doc.getElementsByClassName("intro")
see "getElementsByClassName(intro): " + len(intros) + " node(s), text=" + intros[1].text() + nl

items = main.getElementsByTagName("li")
see "Scoped getElementsByTagName(li) in #main: " + len(items) + " nodes" + nl

# --- matches / closest / contains ---
bold = doc.find("b")[1]
see "b.matches(b): " + yn(bold.matches("b")) + nl
see "b.matches(p): " + yn(bold.matches("p")) + nl

see "b.closest(div) id: " + bold.closest("div").attr("id") + nl
cDesc = "found"
if isNull(bold.closest("span"))
	cDesc = "NULL"
ok
see "b.closest(span): " + cDesc + nl

see "main.contains(b): " + yn(main.contains(bold)) + nl
see "main.contains(main): " + yn(main.contains(main)) + nl
see "other.contains(b): " + yn(doc.getElementById("other").contains(bold)) + nl

# --- nodeType / nodeName / childNodes vs children ---
see "p.nodeType: " + paragraphs[1].nodeType() + ", nodeName: " + paragraphs[1].nodeName() + nl
see "main.children(): " + len(main.children()) + " elements, main.childNodes(): " + len(main.childNodes()) + " nodes" + nl
for child in main.childNodes()
	if child.nodeType() = 8
		see "Found comment node, text: " + child.textContent() + nl
	ok
next

# --- cloneNode / replaceChild ---
second = doc.getElementById("second")
clone = second.cloneNode(1)
clone.setAttribute("id", "cloned")
main.appendChild(clone)
see "After appendChild(clone): getElementById(cloned) text = " + doc.getElementById("cloned").text() + nl
see "Shallow clone text length: " + len(second.cloneNode(0).text()) + nl

list = doc.getElementById("list")
replacement = doc.createNode("li")
replacement.setInnerText("Uno")
list.replaceChild(replacement, list.children()[1])
see "After replaceChild, list text: " + list.text() + nl

# --- textContent setter ---
second.setTextContent("Replaced")
see "After setTextContent, second text: " + second.text() + nl

# --- createComment / createDocumentFragment ---
comment = doc.createComment(" injected comment ")
main.appendChild(comment)
see "Appended comment nodeType: " + comment.nodeType() + ", text: " + comment.textContent() + nl

fragment = doc.createDocumentFragment()
note = doc.createNode("p")
note.setAttribute("id", "fromfragment")
note.setInnerText("Fragment content")
fragment.appendChild(note)
main.appendChild(fragment)
cDesc = "NULL"
if not isNull(doc.getElementById("fromfragment"))
	cDesc = "found"
ok
see "After appendChild(fragment), getElementById(fromfragment): " + cDesc + nl

see nl + "Done!" + nl

func yn b
	if b
		return "Yes"
	ok
	return "No"
