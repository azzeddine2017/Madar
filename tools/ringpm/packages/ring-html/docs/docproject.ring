# The documentation of RingHTML, made with ringdoc:
#
#     ringdoc build --refresh
#
# The site is built by GitHub Actions (.github/workflows/docs.yml) and
# published to GitHub Pages; docs/site is not committed.

aDocProject = [
	:name = "RingHTML",
	:tagline = "HTML5 parsing, CSS selectors and DOM for Ring",
	:logo = "RH",
	:description = "A high-performance HTML5 parser with CSS selectors and DOM manipulation for the Ring programming language, powered by Lexbor.",
	:footer = "RingHTML - documentation made with ringdoc.",
	:source = "src",
	:output = "site",
	:root = "..",
	:galleries = [
		[ :name = "examples", :folder = "examples", :prefix = "ringhtml-", :run = "ring examples/{file}" ]
	],
	:pages = [
		["index","Overview","Start"],
		["getting-started","Getting started","Start"],
		["guide","Guide","Guide"],
		["examples","Examples","Start"],
		["reference","Reference","Reference"],
		["development","Development","Reference"]
	]
]
