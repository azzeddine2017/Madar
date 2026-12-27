# RingHTML - HTML5 Parser with CSS Selectors
# A high-performance HTML5 parser built on the Lexbor C library

# The HTML document: parse HTML (string or hash-list of options) and query/manipulate it.
class HTML
	# Document pointer to the parsed HTML
	pDoc

	# Detected encoding name and scripting flag used for this document
	cEncoding = "utf-8"
	nScripting = 0
	nStyles = 0

	# Parse an HTML string and create a document object
	# Accepts either an HTML string, or a hash-list of options:
	#   new HTML(htmlString)
	#   new HTML([ :html = htmlString ])
	#   new HTML([ :bytes = rawBytes ])              (encoding auto-detected)
	#   new HTML([ :scripting = true ])              (with :html or :bytes)
	#   new HTML([ :styles = true ])                 (CSS style engine during parse)
	func init params
		nScripting = 0
		nStyles = 0
		cEncoding = "utf-8"
		if islist(params)
			if not isNull(params[:scripting])
				if params[:scripting]
					nScripting = 1
				ok
			ok
			if not isNull(params[:styles])
				if params[:styles]
					nStyles = 1
				ok
			ok
			aObserver = NULL
			if not isNull(params[:mutations])
				oMutations = params[:mutations]
				aObserver = [oMutations.cInserted, oMutations.cRemoved, oMutations.cMoved, oMutations.cAttrChanged]
			ok
			if not isNull(params[:bytes])
				cEncoding = html_detect_encoding(params[:bytes])
				pDoc = html_parse_bytes(params[:bytes], nScripting, nStyles, aObserver)
			ok
			if isNull(pDoc) and not isNull(params[:html])
				pDoc = html_parse(params[:html], nScripting, nStyles, aObserver)
			ok
		else
			pDoc = html_parse(params, nScripting, nStyles, NULL)
		ok
		if isNull(pDoc)
			raise("Failed to parse HTML document.")
		ok

	# The encoding detected for this document ("utf-8" for regular strings)
	func encoding
		return cEncoding

	# Whether the parser ran with scripting enabled (affects <noscript> handling)
	func scripting
		return nScripting

	# Enable the CSS style engine for this document. Note: stylesheet rules
	# from <style> elements are applied during parsing, so for full cascade
	# support pass :styles = true to the constructor; enabling styles on an
	# already-parsed document still powers the style accessors/mutators and
	# elements inserted afterwards.
	func enableStyles
		return html_doc_enable_styles(pDoc)

	# Whether the CSS style engine has been enabled for this document
	func stylesEnabled
		return html_doc_styles_enabled(pDoc)

	# Attach a MutationObserver to this document (events for mutations
	# from now on; use :mutations at construction to also catch parse-time events)
	func enableObserver observer
		return html_doc_observe(pDoc, observer.cInserted, observer.cRemoved, observer.cMoved, observer.cAttrChanged)

	# Detach the current MutationObserver from this document
	func disableObserver
		return html_doc_disable_observer(pDoc)

	# Whether a MutationObserver is attached to this document
	func observerEnabled
		return html_doc_observer_enabled(pDoc)

	# Find all elements matching a CSS selector
	# Returns: list of HTMLNode objects
	func find selector
		aNodes = html_find(pDoc, selector)
		aResult = []
		for pNode in aNodes
			aResult + new HTMLNode(pNode)
		next
		return aResult

	# Find all elements matching a CSS selector and return attribute values
	# Returns: list of attribute value strings
	func findAttr selector, attrName
		return html_find_attr(pDoc, selector, attrName)

	# Get the first element with the given id
	# Returns: HTMLNode or NULL
	func getElementById id
		pElement = html_by_id(pDoc, id)
		if not isNull(pElement)
			return new HTMLNode(pElement)
		ok
		return NULL

	# Get all elements with the given tag name
	# Returns: list of HTMLNode objects
	func getElementsByTagName tagName
		aNodes = html_elements_by_tag_name(pDoc, tagName)
		aResult = []
		for pNode in aNodes
			aResult + new HTMLNode(pNode)
		next
		return aResult

	# Get all elements with the given class name
	# Returns: list of HTMLNode objects
	func getElementsByClassName className
		aNodes = html_elements_by_class_name(pDoc, className)
		aResult = []
		for pNode in aNodes
			aResult + new HTMLNode(pNode)
		next
		return aResult

	# Get the <body> element
	# Returns: HTMLNode or NULL
	func body
		pBodyNode = html_get_body(pDoc)
		if not isNull(pBodyNode)
			return new HTMLNode(pBodyNode)
		ok
		return NULL

	# Create a new element with the given tag name
	# Returns: HTMLNode (not attached to DOM until inserted)
	func createNode tagName
		pNode = html_create_element(pDoc, tagName)
		if not isNull(pNode)
			return new HTMLNode(pNode)
		ok
		return NULL

	# Create a new text node with the given content
	# Returns: HTMLNode (not attached to DOM until inserted)
	func createTextNode text
		pNode = html_create_text_node(pDoc, text)
		if not isNull(pNode)
			return new HTMLNode(pNode)
		ok
		return NULL

	# Create a new comment node with the given text
	# Returns: HTMLNode (not attached to DOM until inserted)
	func createComment text
		pComment = html_create_comment(pDoc, text)
		if not isNull(pComment)
			return new HTMLNode(pComment)
		ok
		return NULL

	# Create a new empty document fragment
	# Returns: HTMLNode (not attached to DOM until inserted)
	func createDocumentFragment
		pFragment = html_create_document_fragment(pDoc)
		if not isNull(pFragment)
			return new HTMLNode(pFragment)
		ok
		return NULL

	# Parse an HTML fragment in a neutral (div) context
	# Returns: HTMLNode root whose children are the parsed fragment nodes
	func parseFragment htmlText
		return parseFragmentIn(htmlText, "div")

	# Parse an HTML fragment in the context of the given tag name
	# (e.g. "tr", "td", "li" or "title" for context-sensitive parsing)
	# Returns: HTMLNode root whose children are the parsed fragment nodes
	func parseFragmentIn htmlText, contextTag
		pRoot = html_parse_fragment(pDoc, htmlText, contextTag)
		if not isNull(pRoot)
			return new HTMLNode(pRoot)
		ok
		return NULL

	# Serialize the document with the extended serializer (see HTMLNode.serializeExt)
	func serializeExt options
		pRoot = root()
		if isNull(pRoot)
			return NULL
		ok
		return pRoot.serializeExt(options)

	# Serialize the document with pretty-printing (indentation and newlines)
	func prettyHTML
		return serializeExt([:pretty = true])

	# Get the root <html> element
	# Returns: HTMLNode or NULL
	func root
		pRootNode = html_get_root(pDoc)
		if not isNull(pRootNode)
			return new HTMLNode(pRootNode)
		ok
		return NULL

	# Alias for root()
	func html
		return root()

	# Get the <head> element
	# Returns: HTMLNode or NULL
	func head
		pHeadNode = html_get_head(pDoc)
		if not isNull(pHeadNode)
			return new HTMLNode(pHeadNode)
		ok
		return NULL

# A DOM node: navigation, content extraction, attributes, CSS styles and manipulation.
class HTMLNode
	# Pointer to the DOM node
	pNode

	# Initialize from a C pointer (internally used)
	func init node
		if islist(node) and len(node) > 0
			pNode = node[1]
		else
			pNode = node
		ok

	# Find descendant elements matching a CSS selector
	# Returns: list of HTMLNode objects
	func find selector
		if isNull(pNode)
			return []
		ok
		aNodes = html_find(pNode, selector)
		aResult = []
		for node in aNodes
			aResult + new HTMLNode(node)
		next
		return aResult

	# Find descendant elements matching a CSS selector and return attribute values
	# Returns: list of attribute value strings
	func findAttr selector, attrName
		if isNull(pNode)
			return []
		ok
		return html_find_attr(pNode, selector, attrName)

	# Get the first descendant element with the given id
	# Returns: HTMLNode or NULL
	func getElementById id
		if isNull(pNode)
			return NULL
		ok
		pElement = html_by_id(pNode, id)
		if not isNull(pElement)
			return new HTMLNode(pElement)
		ok
		return NULL

	# Get all descendant elements with the given tag name
	# Returns: list of HTMLNode objects
	func getElementsByTagName tagName
		if isNull(pNode)
			return []
		ok
		aNodes = html_elements_by_tag_name(pNode, tagName)
		aResult = []
		for pChildNode in aNodes
			aResult + new HTMLNode(pChildNode)
		next
		return aResult

	# Get all descendant elements with the given class name
	# Returns: list of HTMLNode objects
	func getElementsByClassName className
		if isNull(pNode)
			return []
		ok
		aNodes = html_elements_by_class_name(pNode, className)
		aResult = []
		for pChildNode in aNodes
			aResult + new HTMLNode(pChildNode)
		next
		return aResult

	# Check whether this node matches the given CSS selector
	# Returns: true or false
	func matches selector
		if isNull(pNode)
			return false
		ok
		return html_node_matches(pNode, selector)

	# Get the nearest ancestor (including self) matching the CSS selector
	# Returns: HTMLNode or NULL
	func closest selector
		pCurrent = new HTMLNode(pNode)
		while not isNull(pCurrent)
			if pCurrent.matches(selector)
				return pCurrent
			ok
			pCurrent = pCurrent.parent()
		end
		return NULL

	# The raw C pointer of this node (used for identity comparisons)
	func _ptr
		if islist(pNode)
			return pNode[1]
		ok
		return pNode

	# Check whether the given node is this node or one of its descendants
	# Returns: true or false
	func contains otherNode
		if isNull(pNode) or isNull(otherNode)
			return false
		ok
		pCurrent = otherNode
		while not isNull(pCurrent)
			if pCurrent._ptr() = _ptr()
				return true
			ok
			pCurrent = pCurrent.parent()
		end
		return false

	# Get the combined text content of this node and its descendants
	func text
		if isNull(pNode)
			return NULL
		ok
		return html_node_text(pNode)

	# Alias for text(): the combined text content (DOM `textContent`)
	func textContent
		return text()

	# Set the text content, replacing all children (DOM `textContent` setter)
	func setTextContent content
		setInnerText(content)

	# Get the outer HTML of this element (including the tag itself)
	func html
		if isNull(pNode)
			return NULL
		ok
		return html_node_html(pNode)

	# Get the tag name (e.g., "DIV", "P", "A")
	func tag
		if isNull(pNode)
			return NULL
		ok
		return html_node_tag(pNode)

	# Get the numeric node type (1=element, 3=text, 8=comment, 9=document, 11=fragment, ...)
	func nodeType
		if isNull(pNode)
			return NULL
		ok
		return html_node_type(pNode)

	# Get the node name (tag name for elements, "#text"/"#comment"/... otherwise)
	func nodeName
		if isNull(pNode)
			return NULL
		ok
		return html_node_name(pNode)

	# Get the value of an attribute
	func attr name
		if isNull(pNode)
			return NULL
		ok
		return html_node_attr(pNode, name)

	# Get the parent element
	# Returns: HTMLNode or NULL
	func parent
		if isNull(pNode)
			return NULL
		ok
		try
			pParent = html_node_parent(pNode)
		catch
			return NULL
		done
		if not isNull(pParent)
			parentNode = new HTMLNode
			parentNode.pNode = pParent
			return parentNode
		ok
		return NULL

	# Get the next sibling element
	# Returns: HTMLNode or NULL
	func next_sibling
		if isNull(pNode)
			return NULL
		ok
		try
			pSibling = html_node_next_sibling(pNode)
		catch
			return NULL
		done
		if not isNull(pSibling)
			siblingNode = new HTMLNode(pSibling)
			return siblingNode
		ok
		return NULL

	# Get the previous sibling element
	# Returns: HTMLNode or NULL
	func prev_sibling
		if isNull(pNode)
			return NULL
		ok
		try
			pSibling = html_node_prev_sibling(pNode)
		catch
			return NULL
		done
		if not isNull(pSibling)
			siblingNode = new HTMLNode(pSibling)
			return siblingNode
		ok
		return NULL

	# Get all child elements
	# Returns: list of HTMLNode objects
	func children
		if isNull(pNode)
			return []
		ok
		aNodes = html_node_children(pNode)
		aResult = []
		for node in aNodes
			aResult + new HTMLNode(node)
		next
		return aResult

	# Get all child nodes, including text and comment nodes
	# Returns: list of HTMLNode objects
	func childNodes
		if isNull(pNode)
			return []
		ok
		aNodes = html_node_child_nodes(pNode)
		aResult = []
		for node in aNodes
			aResult + new HTMLNode(node)
		next
		return aResult

	# Check if an attribute exists
	# Returns: true or false
	func has_attr name
		if isNull(pNode)
			return false
		ok
		return html_node_has_attr(pNode, name)

	# Append a child node to this element
	func appendChild childNode
		if isNull(pNode) or isNull(childNode)
			raise("Cannot append child: invalid node")
		ok
		childPointer = childNode.pNode
		html_node_append_child(pNode, childPointer)

	# Insert a node before this element (as a sibling)
	func insertBefore newNode
		if isNull(pNode) or isNull(newNode)
			raise("Cannot insert before: invalid node")
		ok
		newPointer = newNode.pNode
		html_node_insert_before(pNode, newPointer)

	# Insert a node after this element (as a sibling)
	func insertAfter newNode
		if isNull(pNode) or isNull(newNode)
			raise("Cannot insert after: invalid node")
		ok
		newPointer = newNode.pNode
		html_node_insert_after(pNode, newPointer)

	# Replace an existing child node with a new node
	func replaceChild newNode, oldNode
		if isNull(pNode) or isNull(newNode) or isNull(oldNode)
			raise("Cannot replace child: invalid node")
		ok
		html_node_replace_child(pNode, newNode.pNode, oldNode.pNode)

	# Create a copy of this node
	# If deep is true, the children are cloned as well
	# Returns: HTMLNode (not attached to DOM until inserted)
	func cloneNode deep
		if isNull(pNode)
			return NULL
		ok
		pClone = html_node_clone(pNode, deep)
		if not isNull(pClone)
			return new HTMLNode(pClone)
		ok
		return NULL

	# Remove this element from the DOM
	func remove
		if isNull(pNode)
			raise("Cannot remove: invalid node")
		ok
		html_node_remove(pNode)

	# Set or update an attribute value
	func setAttribute name, value
		if isNull(pNode)
			raise("Cannot set attribute: invalid node")
		ok
		html_node_set_attr(pNode, name, value)

	# Remove an attribute
	func removeAttribute name
		if isNull(pNode)
			raise("Cannot remove attribute: invalid node")
		ok
		html_node_remove_attr(pNode, name)

	# Get all attributes as a list of [name, value] pairs
	func attributes
		if isNull(pNode)
			return []
		ok
		return html_node_get_all_attrs(pNode)

	# Set the text content, replacing all children
	func setInnerText text
		if isNull(pNode)
			raise("Cannot set inner text: invalid node")
		ok
		html_node_set_inner_text(pNode, text)

	# Set the inner HTML, replacing all children
	func setInnerHTML html
		if isNull(pNode)
			raise("Cannot set inner HTML: invalid node")
		ok
		html_node_set_inner_html(pNode, html)

	# Get the first child element
	# Returns: HTMLNode or NULL
	func firstChild
		if isNull(pNode)
			return NULL
		ok
		pChild = html_node_first_child(pNode)
		if not isNull(pChild)
			return new HTMLNode(pChild)
		ok
		return NULL

	# Get the last child element
	# Returns: HTMLNode or NULL
	func lastChild
		if isNull(pNode)
			return NULL
		ok
		pChild = html_node_last_child(pNode)
		if not isNull(pChild)
			return new HTMLNode(pChild)
		ok
		return NULL

	# Get the inner HTML content (children only, without outer tag)
	func innerHTML
		if isNull(pNode)
			return NULL
		ok
		return html_node_inner_html(pNode)

	# Serialize this node (and its subtree) with the extended serializer
	# options is a hash-list; all keys are optional true/false flags unless noted:
	#   :pretty            indentation and newlines
	#   :indent            indent string for pretty-printing (default: two spaces)
	#   :skipWhitespace    skip whitespace-only text nodes
	#   :skipComments      omit comment nodes
	#   :replaceNewline    replace newlines in text with spaces
	#   :raw               do not escape entities in text
	#   :withoutClosing    omit closing tags
	#   :withNamespace     include namespace prefixes in tag names
	#   :fullDoctype       serialize DOCTYPE with PUBLIC/SYSTEM identifiers
	#   :childrenOnly      serialize only the children, not this node itself
	func serializeExt options
		if isNull(pNode)
			return NULL
		ok
		if isNull(options)
			options = []
		ok
		nOpt = 0
		if not isNull(options[:skipWhitespace]) and options[:skipWhitespace]
			nOpt += 1
		ok
		if not isNull(options[:skipComments]) and options[:skipComments]
			nOpt += 2
		ok
		if not isNull(options[:replaceNewline]) and options[:replaceNewline]
			nOpt += 4
		ok
		if not isNull(options[:raw]) and options[:raw]
			nOpt += 8
		ok
		if not isNull(options[:withoutClosing]) and options[:withoutClosing]
			nOpt += 16
		ok
		if not isNull(options[:withNamespace]) and options[:withNamespace]
			nOpt += 32
		ok
		if not isNull(options[:fullDoctype]) and options[:fullDoctype]
			nOpt += 64
		ok
		if not isNull(options[:pretty]) and options[:pretty]
			nOpt += 128
		ok
		cIndent = "  "
		if not isNull(options[:indent])
			cIndent = options[:indent]
		ok
		nWithCurrent = 1
		if not isNull(options[:childrenOnly]) and options[:childrenOnly]
			nWithCurrent = 0
		ok
		return html_node_serialize_ext(pNode, nOpt, cIndent, nWithCurrent)

	# Serialize this node with pretty-printing (indentation and newlines)
	func prettyHTML
		return serializeExt([:pretty = true])

	# Get the cascaded value of a CSS property for this element
	# (from <style> rules and the style attribute; styles are enabled automatically)
	# Returns: string value or NULL if the property is not set
	func style name
		if isNull(pNode)
			return NULL
		ok
		return html_node_style_by_name(pNode, name)

	# Set a CSS property on this element (setting "" removes it)
	func setStyle name, value
		if isNull(pNode)
			raise("Cannot set style: invalid node")
		ok
		html_node_style_set(pNode, name, value)

	# Remove a CSS property from this element
	func removeStyle name
		if isNull(pNode)
			raise("Cannot remove style: invalid node")
		ok
		html_node_style_remove(pNode, name)

	# Get all CSS declarations applying to this element as text
	# (e.g. "color: red; font-weight: bold;")
	func styleText
		if isNull(pNode)
			return NULL
		ok
		return html_node_style_serialize(pNode)

	# Parse and apply CSS declarations ("color: red; width: 10px;") to this element
	func setStyleText cssText
		if isNull(pNode)
			raise("Cannot set style text: invalid node")
		ok
		html_node_style_parse(pNode, cssText)

# Chunked (streaming) parser: feed HTML in pieces, then call finish().
class HTMLParser
	# Chunked (streaming) HTML parser: feed chunks as they arrive,
	# then call finish() to get the completed HTML document.
	#
	#   parser = new HTMLParser([ :scripting = false ])
	#   parser.feed(chunk1)
	#   parser.feed(chunk2)
	#   doc = parser.finish()
	pParser
	nScripting = 0
	nStyles = 0

	# Create a streaming parser: new HTMLParser([:scripting = true/false, :styles = true, :mutations = observer])
	func init params
		nScripting = 0
		nStyles = 0
		if isnumber(params)
			if params
				nScripting = 1
			ok
		ok
		if islist(params)
			if not isNull(params[:scripting])
				if params[:scripting]
					nScripting = 1
				ok
			ok
			if not isNull(params[:styles])
				if params[:styles]
					nStyles = 1
				ok
			ok
		ok
		aObserver = NULL
		if islist(params) and not isNull(params[:mutations])
			oMutations = params[:mutations]
			aObserver = [oMutations.cInserted, oMutations.cRemoved, oMutations.cMoved, oMutations.cAttrChanged]
		ok
		pParser = html_parser_create(nScripting, nStyles, aObserver)
		if isNull(pParser)
			raise("Failed to create HTML parser.")
		ok

	# Feed one chunk of HTML to the parser
	func feed chunk
		html_parser_feed(pParser, chunk)

	# Finish parsing and return the resulting HTML document
	func finish
		oDoc = new HTML("")
		oDoc.pDoc = html_parser_finish(pParser)
		oDoc.nScripting = nScripting
		return oDoc

# Observes DOM mutations and dispatches them to named global Ring functions.
class MutationObserver
	# Observes DOM mutations on a document and dispatches them to named
	# global Ring functions. Attach at parse time via
	#   new HTML([ :html = ..., :mutations = observer ])
	# or afterwards via doc.enableObserver(observer).
	#
	# Handler signatures (global functions):
	#   inserted(node)                          a node was inserted
	#   removed(node)                           a node was removed
	#   moved(node)                             a node was moved within the tree
	#   attrChanged(node, name, oldValue, newValue)
	#
	# Notes: one observer per document. Dispatch happens on the thread/VM
	# that performs the mutation; on Ring subthread VMs (ringthreads
	# workers) callbacks are suppressed but mutations still apply.
	cInserted = ""
	cRemoved = ""
	cMoved = ""
	cAttrChanged = ""

	# Create an observer from handler names: new MutationObserver([:inserted = f, :removed = f, :moved = f, :attrChanged = f])
	func init params
		if islist(params)
			if not isNull(params[:inserted])
				cInserted = params[:inserted]
			ok
			if not isNull(params[:removed])
				cRemoved = params[:removed]
			ok
			if not isNull(params[:moved])
				cMoved = params[:moved]
			ok
			if not isNull(params[:attrChanged])
				cAttrChanged = params[:attrChanged]
			ok
		ok

	# Set the global function called when a node is inserted
	func inserted funcName
		cInserted = funcName

	# Set the global function called when a node is removed
	func removed funcName
		cRemoved = funcName

	# Set the global function called when a node is moved
	func moved funcName
		cMoved = funcName

	# Set the global function called when an attribute changes
	func attrChanged funcName
		cAttrChanged = funcName