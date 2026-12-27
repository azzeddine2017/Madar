# RingHTML URL utilities, powered by the Lexbor URL parser
# (WHATWG URL compliant parsing, resolution and URLSearchParams)

# A WHATWG URL: parsing, resolution against a base URL, and its parts.
class URL
	pURL

	# Parse a URL string, optionally resolved against a base URL:
	#   new URL("https://example.com/path?q=1#frag")
	#   new URL([ :url = "page.html", :base = "https://example.com/docs/" ])
	func init params
		cValue = ""
		cBase = ""
		if islist(params)
			if not isNull(params[:url])
				cValue = params[:url]
			ok
			if not isNull(params[:base])
				cBase = params[:base]
			ok
		else
			cValue = params
		ok
		pURL = url_parse(cValue, cBase)
		if isNull(pURL)
			raise("Failed to parse URL: " + cValue)
		ok

	# The full serialized URL
	func href
		return url_href(pURL)

	# The full serialized URL (same as href())
	func toString
		return href()

	# The scheme, without the trailing colon (e.g. "https")
	func scheme
		return url_scheme(pURL)

	# The protocol, including the trailing colon (e.g. "https:")
	func protocol
		cScheme = scheme()
		if len(cScheme) = 0
			return ""
		ok
		return cScheme + ":"

	# The username, or "" if there is none
	func username
		return url_username(pURL)

	# The password, or "" if there is none
	func password
		return url_password(pURL)

	# The host name (without port)
	func hostname
		return url_hostname(pURL)

	# The port number, or NULL if the URL has no explicit port
	func port
		return url_port(pURL)

	# The host (hostname, plus ":port" when the URL has an explicit port)
	func host
		cHost = hostname()
		nPort = port()
		if not isNull(nPort)
			cHost += ":" + nPort
		ok
		return cHost

	# The path (e.g. "/docs/page.html")
	func pathname
		return url_path(pURL)

	# The query string including the leading "?", or "" if there is none
	func search
		cQuery = url_query(pURL)
		if len(cQuery) = 0
			return ""
		ok
		return "?" + cQuery

	# The fragment including the leading "#", or "" if there is none
	func hash
		cFragment = url_fragment(pURL)
		if len(cFragment) = 0
			return ""
		ok
		return "#" + cFragment

	# The origin ("scheme://host[:port]"), or "null" if it has no host
	func origin
		if len(hostname()) = 0
			return "null"
		ok
		return scheme() + "://" + host()

	# The query parameters as a URLSearchParams object
	func searchParams
		return new URLSearchParams(url_query(pURL))

	# Resolve a relative reference against this URL
	# Returns: new URL
	func resolve reference
		return new URL([:url = reference, :base = href()])

# The query parameters of a URL (application/x-www-form-urlencoded).
class URLSearchParams
	pParams

	# Parse a query string (with or without the leading "?")
	func init query
		if isNull(query)
			query = ""
		ok
		if len(query) > 0 and left(query, 1) = "?"
			query = substr(query, 2)
		ok
		pParams = url_search_params_create(query)
		if isNull(pParams)
			raise("Failed to create URLSearchParams.")
		ok

	# The first value associated with name, or NULL
	# (named getParam because `get` is a Ring keyword)
	func getParam name
		return url_search_params_get(pParams, name)

	# All values associated with name
	func getAll name
		return url_search_params_get_all(pParams, name)

	# Whether a parameter with the given name exists
	func has name
		return url_search_params_has(pParams, name)

	# Append a new name/value pair (duplicates are kept)
	func append name, value
		url_search_params_append(pParams, name, value)

	# Set the value for name, replacing any existing entries
	func set name, value
		url_search_params_set(pParams, name, value)

	# Delete all parameters with the given name
	func delete name
		url_search_params_delete(pParams, name)

	# Sort the parameters by name
	func sort
		url_search_params_sort(pParams)

	# All entries as a list of [name, value] pairs, in order
	func entries
		return url_search_params_entries(pParams)

	# All parameter names, in order (duplicates included)
	func keys
		aResult = []
		for entry in entries()
			aResult + entry[1]
		next
		return aResult

	# All parameter values, in order
	func values
		aResult = []
		for entry in entries()
			aResult + entry[2]
		next
		return aResult

	# Serialize back to a query string (application/x-www-form-urlencoded)
	func toString
		return url_search_params_serialize(pParams)
