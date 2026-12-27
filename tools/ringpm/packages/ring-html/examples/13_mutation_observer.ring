# RingHTML Example 13: Mutation Observer
# This example demonstrates observing DOM mutations (insert, remove,
# attribute changes) with named global handler functions, both during
# parsing and for mutations made afterwards.
#
# Handlers receive the affected node as a node pointer; wrap it with
# new HTMLNode(node) to use the familiar node API.

load "html.ring"

nInserted = 0
nRemoved = 0
nAttr = 0

see "=== RingHTML: Mutation Observer Example ===" + nl + nl

obs = new MutationObserver(NULL)
obs.inserted(:onInserted)
obs.removed(:onRemoved)
obs.attrChanged(:onAttrChanged)

see "Parsing with observer attached (events fire during parse):" + nl
doc = new HTML([:html = '<html><body><p id="x">hi</p></body></html>', :mutations = obs])
see "Parse done. observerEnabled=" + doc.observerEnabled() + ", inserted count=" + nInserted + nl + nl

see "Appending a node..." + nl
b = doc.createNode("b")
b.setInnerText("bold")
doc.body().appendChild(b)
see "Inserted count now: " + nInserted + nl + nl

see "Changing an attribute..." + nl
p = doc.getElementById("x")
p.setAttribute("class", "note")
see "Attr-change count now: " + nAttr + nl + nl

see "Removing the node..." + nl
b.remove()
see "Removed count now: " + nRemoved + nl + nl

see "Disabling the observer, then appending (no event expected)..." + nl
doc.disableObserver()
c = doc.createNode("i")
doc.body().appendChild(c)
see "observerEnabled=" + doc.observerEnabled() + ", inserted count still: " + nInserted + nl + nl

see "Re-attaching after parse and appending (event expected)..." + nl
doc.enableObserver(obs)
d = doc.createNode("u")
doc.body().appendChild(d)
see "Inserted count now: " + nInserted + nl

see nl + "Done!" + nl

func onInserted node
	nInserted += 1
	oNode = new HTMLNode(node)
	see "  [inserted] <" + oNode.tag() + "> text=[" + oNode.text() + "]" + nl

func onRemoved node
	nRemoved += 1
	oNode = new HTMLNode(node)
	see "  [removed] <" + oNode.tag() + ">" + nl

func onAttrChanged node, name, oldValue, newValue
	nAttr += 1
	oNode = new HTMLNode(node)
	see "  [attr] <" + oNode.tag() + "> " + name + ": [" + oldValue + "] -> [" + newValue + "]" + nl
