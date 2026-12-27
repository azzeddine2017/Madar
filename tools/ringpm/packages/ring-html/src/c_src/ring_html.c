#include "ring.h"

#include <lexbor/html/html.h>

#include <lexbor/css/css.h>
#include <lexbor/selectors/selectors.h>
#include <lexbor/encoding/encoding.h>
#include <lexbor/style/style.h>
#include <lexbor/url/url.h>

#define RING_HTML_DOC "HTML_DOC"
#define RING_HTML_NODE "HTML_NODE"
#define RING_HTML_PARSER "HTML_PARSER"
#define RING_URL "URL"
#define RING_URL_SEARCH_PARAMS "URL_SEARCH_PARAMS"

static void free_observer_of_document(lxb_html_document_t *document);
static void observer_reinstall_if_present(lxb_html_document_t *document);
static bool install_observer(lxb_html_document_t *document, void *pVM, const char *names[4]);
static bool read_observer_names(void *pPointer, int nPara, const char *names[4]);

void free_html_doc(void *pState, void *pDoc)
{
	if (pDoc != NULL)
	{
		free_observer_of_document((lxb_html_document_t *)pDoc);
		lxb_html_document_destroy((lxb_html_document_t *)pDoc);
	}
}

static lxb_html_document_t *parse_document(const lxb_char_t *data, size_t length, bool scripting, bool styles, void *pVM, const char * const *observer_names)
{
	lxb_html_parser_t *parser = lxb_html_parser_create();
	if (parser == NULL)
	{
		return NULL;
	}

	if (lxb_html_parser_init(parser) != LXB_STATUS_OK)
	{
		lxb_html_parser_destroy(parser);
		return NULL;
	}

	lxb_html_parser_scripting_set(parser, scripting);

	lxb_html_document_t *document;

	if (styles || observer_names != NULL)
	{
		document = lxb_html_parse_chunk_begin(parser);
		if (document == NULL)
		{
			lxb_html_parser_destroy(parser);
			return NULL;
		}

		if (styles && lxb_style_init(document) != LXB_STATUS_OK)
		{
			lxb_html_parse_chunk_end(parser);
			lxb_html_document_destroy(document);
			lxb_html_parser_destroy(parser);
			return NULL;
		}

		if (observer_names != NULL && !install_observer(document, pVM, (const char **)observer_names))
		{
			lxb_html_parse_chunk_end(parser);
			lxb_html_document_destroy(document);
			lxb_html_parser_destroy(parser);
			return NULL;
		}

		lxb_status_t status = lxb_html_parse_chunk_process(parser, data, length);
		if (status == LXB_STATUS_OK)
		{
			status = lxb_html_parse_chunk_end(parser);
		}

		if (status != LXB_STATUS_OK)
		{
			lxb_html_document_destroy(document);
			lxb_html_parser_destroy(parser);
			return NULL;
		}
	}
	else
	{
		document = lxb_html_parse(parser, data, length);
	}

	lxb_html_parser_destroy(parser);

	return document;
}

RING_FUNC(ring_html_parse)
{
	int paracount = RING_API_PARACOUNT;
	if ((paracount != 1 && paracount != 2 && paracount != 3 && paracount != 4) || !RING_API_ISSTRING(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}
	const lxb_char_t *html = (const lxb_char_t *)RING_API_GETSTRING(1);
	size_t html_len = (size_t)RING_API_GETSTRINGSIZE(1);
	bool scripting = false;
	bool styles = false;
	const char *observer_names[4] = {"", "", "", ""};
	const char **observer_arg = NULL;
	if (paracount >= 2)
	{
		if (!RING_API_ISNUMBER(2))
		{
			RING_API_ERROR(RING_API_BADPARATYPE);
			return;
		}
		scripting = (RING_API_GETNUMBER(2) != 0);
	}
	if (paracount >= 3)
	{
		if (!RING_API_ISNUMBER(3))
		{
			RING_API_ERROR(RING_API_BADPARATYPE);
			return;
		}
		styles = (RING_API_GETNUMBER(3) != 0);
	}
	if (paracount == 4 && read_observer_names(pPointer, 4, observer_names))
	{
		observer_arg = observer_names;
	}

	lxb_html_document_t *document = parse_document(html, html_len, scripting, styles, pPointer, observer_arg);
	if (document == NULL)
	{
		RING_API_ERROR("Failed to parse HTML.");
		return;
	}

	RING_API_RETMANAGEDCPOINTER(document, RING_HTML_DOC, free_html_doc);
}

static const lxb_encoding_data_t *detect_encoding_data(const lxb_char_t *data, size_t length)
{
	lxb_encoding_t encoding = lxb_encoding_bom_sniff(data, length);

	if (encoding == LXB_ENCODING_DEFAULT || encoding == LXB_ENCODING_UNDEFINED || encoding == LXB_ENCODING_AUTO)
	{
		lxb_html_encoding_t *em = lxb_html_encoding_create();
		if (em != NULL && lxb_html_encoding_init(em) == LXB_STATUS_OK)
		{
			size_t name_length = 0;
			const lxb_char_t *name = lxb_html_encoding_prescan(em, data, data + length, &name_length);
			if (name != NULL)
			{
				encoding = lxb_encoding_prescan_validate(name, name_length);
			}
		}
		if (em != NULL)
		{
			lxb_html_encoding_destroy(em, true);
		}
	}

	if (encoding == LXB_ENCODING_DEFAULT || encoding == LXB_ENCODING_UNDEFINED || encoding == LXB_ENCODING_AUTO ||
		encoding == LXB_ENCODING_REPLACEMENT)
	{
		encoding = LXB_ENCODING_UTF_8;
	}

	return lxb_encoding_data(encoding);
}

static size_t utf8_encode_codepoint(uint32_t cp, lxb_char_t *out)
{
	if (cp > 0x10FFFF || (cp >= 0xD800 && cp <= 0xDFFF))
	{
		cp = 0xFFFD;
	}

	if (cp < 0x80)
	{
		out[0] = (lxb_char_t)cp;
		return 1;
	}
	if (cp < 0x800)
	{
		out[0] = (lxb_char_t)(0xC0 | (cp >> 6));
		out[1] = (lxb_char_t)(0x80 | (cp & 0x3F));
		return 2;
	}
	if (cp < 0x10000)
	{
		out[0] = (lxb_char_t)(0xE0 | (cp >> 12));
		out[1] = (lxb_char_t)(0x80 | ((cp >> 6) & 0x3F));
		out[2] = (lxb_char_t)(0x80 | (cp & 0x3F));
		return 3;
	}

	out[0] = (lxb_char_t)(0xF0 | (cp >> 18));
	out[1] = (lxb_char_t)(0x80 | ((cp >> 12) & 0x3F));
	out[2] = (lxb_char_t)(0x80 | ((cp >> 6) & 0x3F));
	out[3] = (lxb_char_t)(0x80 | (cp & 0x3F));
	return 4;
}

static lxb_char_t *decode_to_utf8(const lxb_encoding_data_t *enc_data, const lxb_char_t *data, size_t length, size_t *out_length)
{
	lxb_encoding_decode_t decode;
	lxb_codepoint_t cpbuf[1024];
	static const lxb_codepoint_t replacement[] = {0xFFFD};
	lxb_char_t *out;
	size_t out_used = 0;
	const lxb_char_t *p = data;
	const lxb_char_t *end = data + length;
	lxb_status_t status;

	*out_length = 0;

	if (enc_data == NULL || enc_data->decode == NULL)
	{
		return NULL;
	}

	out = (lxb_char_t *)lexbor_malloc(length * 4 + 16);
	if (out == NULL)
	{
		return NULL;
	}

	status = lxb_encoding_decode_init(&decode, enc_data, cpbuf, sizeof(cpbuf) / sizeof(cpbuf[0]));
	if (status != LXB_STATUS_OK)
	{
		lexbor_free(out);
		return NULL;
	}

	lxb_encoding_decode_replace_set(&decode, replacement, 1);

	do
	{
		status = enc_data->decode(&decode, &p, end);

		for (size_t i = 0; i < lxb_encoding_decode_buf_used(&decode); i++)
		{
			out_used += utf8_encode_codepoint(cpbuf[i], out + out_used);
		}
		lxb_encoding_decode_buf_used_set(&decode, 0);
	}
	while (status == LXB_STATUS_SMALL_BUFFER);

	do
	{
		status = lxb_encoding_decode_finish(&decode);

		for (size_t i = 0; i < lxb_encoding_decode_buf_used(&decode); i++)
		{
			out_used += utf8_encode_codepoint(cpbuf[i], out + out_used);
		}
		lxb_encoding_decode_buf_used_set(&decode, 0);
	}
	while (status == LXB_STATUS_SMALL_BUFFER);

	*out_length = out_used;
	return out;
}

RING_FUNC(ring_html_detect_encoding)
{
	if (RING_API_PARACOUNT != 1 || !RING_API_ISSTRING(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}
	const lxb_char_t *data = (const lxb_char_t *)RING_API_GETSTRING(1);
	size_t data_len = (size_t)RING_API_GETSTRINGSIZE(1);

	const lxb_encoding_data_t *enc_data = detect_encoding_data(data, data_len);

	if (enc_data != NULL && enc_data->name != NULL)
	{
		RING_API_RETSTRING((const char *)enc_data->name);
	}
	else
	{
		RING_API_RETSTRING("utf-8");
	}
}

RING_FUNC(ring_html_parse_bytes)
{
	int paracount = RING_API_PARACOUNT;
	if ((paracount != 2 && paracount != 3 && paracount != 4) || !RING_API_ISSTRING(1) || !RING_API_ISNUMBER(2))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}
	const lxb_char_t *data = (const lxb_char_t *)RING_API_GETSTRING(1);
	size_t data_len = (size_t)RING_API_GETSTRINGSIZE(1);
	bool scripting = (RING_API_GETNUMBER(2) != 0);
	bool styles = false;
	const char *observer_names[4] = {"", "", "", ""};
	const char **observer_arg = NULL;
	if (paracount >= 3)
	{
		if (!RING_API_ISNUMBER(3))
		{
			RING_API_ERROR(RING_API_BADPARATYPE);
			return;
		}
		styles = (RING_API_GETNUMBER(3) != 0);
	}
	if (paracount == 4 && read_observer_names(pPointer, 4, observer_names))
	{
		observer_arg = observer_names;
	}

	const lxb_encoding_data_t *enc_data = detect_encoding_data(data, data_len);
	lxb_html_document_t *document = NULL;

	if (enc_data == NULL || enc_data->encoding == LXB_ENCODING_UTF_8)
	{
		lxb_encoding_utf_8_skip_bom(&data, &data_len);
		document = parse_document(data, data_len, scripting, styles, pPointer, observer_arg);
	}
	else
	{
		const lxb_char_t *p = data;
		size_t length = data_len;

		if (enc_data->encoding == LXB_ENCODING_UTF_16LE)
		{
			lxb_encoding_utf_16le_skip_bom(&p, &length);
		}
		else if (enc_data->encoding == LXB_ENCODING_UTF_16BE)
		{
			lxb_encoding_utf_16be_skip_bom(&p, &length);
		}

		size_t decoded_len = 0;
		lxb_char_t *decoded = decode_to_utf8(enc_data, p, length, &decoded_len);
		if (decoded == NULL)
		{
			RING_API_ERROR("Failed to decode HTML bytes.");
			return;
		}

		document = parse_document(decoded, decoded_len, scripting, styles, pPointer, observer_arg);
		lexbor_free(decoded);
	}

	if (document == NULL)
	{
		RING_API_ERROR("Failed to parse HTML.");
		return;
	}

	RING_API_RETMANAGEDCPOINTER(document, RING_HTML_DOC, free_html_doc);
}

RING_FUNC(ring_html_get_body)
{
	if (RING_API_PARACOUNT != 1 || !RING_API_ISCPOINTER(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}
	lxb_html_document_t *document = (lxb_html_document_t *)RING_API_GETCPOINTER(1, RING_HTML_DOC);
	if (document != NULL)
	{
		lxb_html_body_element_t *body = lxb_html_document_body_element(document);
		if (body != NULL)
		{

			RING_API_RETMANAGEDCPOINTER(body, RING_HTML_NODE, NULL);
		}
	}
}

static lxb_status_t find_callback(lxb_dom_node_t *node, lxb_css_selector_specificity_t spec, void *ctx)
{
	lxb_dom_collection_t *collection = (lxb_dom_collection_t *)ctx;
	return lxb_dom_collection_append(collection, node);
}

RING_FUNC(ring_html_find)
{
	if (RING_API_PARACOUNT != 2 || !RING_API_ISCPOINTER(1) || !RING_API_ISSTRING(2))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	lxb_dom_node_t *root_node = NULL;
	lxb_html_document_t *doc_ptr = NULL;

	List *pList = RING_API_GETLIST(1);
	if (ring_vm_api_iscpointerlist(RING_API_STATE, pList))
	{
		const char *cType = ring_list_getstring(pList, 2);
		if (strcmp(cType, RING_HTML_DOC) == 0)
		{
			doc_ptr = (lxb_html_document_t *)ring_list_getpointer(pList, 1);
			root_node = lxb_dom_interface_node(doc_ptr);
		}
		else if (strcmp(cType, RING_HTML_NODE) == 0)
		{
			root_node = (lxb_dom_node_t *)ring_list_getpointer(pList, 1);
			doc_ptr = (lxb_html_document_t *)root_node->owner_document;
		}
	}

	if (root_node == NULL || doc_ptr == NULL)
	{
		RING_API_ERROR("Invalid document or node pointer provided to find().");
		return;
	}

	const lxb_char_t *selector_str = (const lxb_char_t *)RING_API_GETSTRING(2);
	size_t selector_len = (size_t)RING_API_GETSTRINGSIZE(2);

	lxb_status_t status;
	lxb_css_parser_t *parser = lxb_css_parser_create();
	status = lxb_css_parser_init(parser, NULL);

	lxb_css_selector_list_t *list = lxb_css_selectors_parse(parser, selector_str, selector_len);
	if (list == NULL)
	{
		RING_API_ERROR("Failed to parse CSS selector.");
		lxb_css_parser_destroy(parser, true);
		return;
	}

	lxb_selectors_t *selectors = lxb_selectors_create();
	status = lxb_selectors_init(selectors);
	if (status != LXB_STATUS_OK)
	{
		RING_API_ERROR("Failed to init selectors object.");
		lxb_css_selector_list_destroy(list);
		lxb_css_parser_destroy(parser, true);
		lxb_selectors_destroy(selectors, true);
		return;
	}

	lxb_dom_collection_t *collection = lxb_dom_collection_make(&doc_ptr->dom_document, 16);

	status = lxb_selectors_find(selectors, root_node, list, find_callback, collection);

	List *pResultList = RING_API_NEWLIST;

	if (collection != NULL)
	{
		for (size_t i = 0; i < lxb_dom_collection_length(collection); i++)
		{
			lxb_dom_element_t *element = lxb_dom_collection_element(collection, i);
			List *pNodeList = ring_list_newlist_gc(RING_API_STATE, pResultList);

			ring_list_addcpointer_gc(RING_API_STATE, pNodeList, element, RING_HTML_NODE);
		}
	}

	lxb_dom_collection_destroy(collection, true);
	lxb_css_selector_list_destroy(list);
	lxb_selectors_destroy(selectors, true);
	lxb_css_parser_destroy(parser, true);

	RING_API_RETLIST(pResultList);
}

RING_FUNC(ring_html_find_attr)
{
	if (RING_API_PARACOUNT != 3 || !RING_API_ISCPOINTER(1) || !RING_API_ISSTRING(2) || !RING_API_ISSTRING(3))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	lxb_dom_node_t *root_node = NULL;
	lxb_html_document_t *doc_ptr = NULL;

	List *pList = RING_API_GETLIST(1);
	if (ring_vm_api_iscpointerlist(RING_API_STATE, pList))
	{
		const char *cType = ring_list_getstring(pList, 2);
		if (strcmp(cType, RING_HTML_DOC) == 0)
		{
			doc_ptr = (lxb_html_document_t *)ring_list_getpointer(pList, 1);
			root_node = lxb_dom_interface_node(doc_ptr);
		}
		else if (strcmp(cType, RING_HTML_NODE) == 0)
		{
			root_node = (lxb_dom_node_t *)ring_list_getpointer(pList, 1);
			doc_ptr = (lxb_html_document_t *)root_node->owner_document;
		}
	}

	if (root_node == NULL || doc_ptr == NULL)
	{
		RING_API_ERROR("Invalid document or node pointer provided to find_attr().");
		return;
	}

	const lxb_char_t *selector_str = (const lxb_char_t *)RING_API_GETSTRING(2);
	size_t selector_len = (size_t)RING_API_GETSTRINGSIZE(2);
	const lxb_char_t *attr_name = (const lxb_char_t *)RING_API_GETSTRING(3);
	size_t attr_name_len = (size_t)RING_API_GETSTRINGSIZE(3);

	lxb_status_t status;
	lxb_css_parser_t *parser = lxb_css_parser_create();
	status = lxb_css_parser_init(parser, NULL);

	lxb_css_selector_list_t *list = lxb_css_selectors_parse(parser, selector_str, selector_len);
	if (list == NULL)
	{
		RING_API_ERROR("Failed to parse CSS selector.");
		lxb_css_parser_destroy(parser, true);
		return;
	}

	lxb_selectors_t *selectors = lxb_selectors_create();
	status = lxb_selectors_init(selectors);
	if (status != LXB_STATUS_OK)
	{
		RING_API_ERROR("Failed to init selectors object.");
		lxb_css_selector_list_destroy(list);
		lxb_css_parser_destroy(parser, true);
		lxb_selectors_destroy(selectors, true);
		return;
	}

	lxb_dom_collection_t *collection = lxb_dom_collection_make(&doc_ptr->dom_document, 16);

	status = lxb_selectors_find(selectors, root_node, list, find_callback, collection);

	List *pResultList = RING_API_NEWLIST;

	if (collection != NULL)
	{
		for (size_t i = 0; i < lxb_dom_collection_length(collection); i++)
		{
			lxb_dom_element_t *element = lxb_dom_collection_element(collection, i);
			size_t value_len;
			const lxb_char_t *value = lxb_dom_element_get_attribute(element, attr_name, attr_name_len, &value_len);
			if (value != NULL)
			{
				ring_list_addstring2_gc(RING_API_STATE, pResultList, (const char *)value, (int)value_len);
			}
		}
	}

	lxb_dom_collection_destroy(collection, true);
	lxb_css_selector_list_destroy(list);
	lxb_selectors_destroy(selectors, true);
	lxb_css_parser_destroy(parser, true);

	RING_API_RETLIST(pResultList);
}

RING_FUNC(ring_html_node_text)
{
	if (RING_API_PARACOUNT != 1 || !RING_API_ISCPOINTER(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}
	lxb_dom_node_t *node = (lxb_dom_node_t *)RING_API_GETCPOINTER(1, RING_HTML_NODE);
	if (node != NULL)
	{
		size_t len;
		const lxb_char_t *text = lxb_dom_node_text_content(node, &len);
		if (text != NULL)
		{
			RING_API_RETSTRING2((const char *)text, (int)len);
		}
	}
}

RING_FUNC(ring_html_node_html)
{
	if (RING_API_PARACOUNT != 1 || !RING_API_ISCPOINTER(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}
	lxb_dom_node_t *node = (lxb_dom_node_t *)RING_API_GETCPOINTER(1, RING_HTML_NODE);
	if (node != NULL && node->type == LXB_DOM_NODE_TYPE_ELEMENT)
	{
		lexbor_str_t str = {0};
		lxb_status_t status = lxb_html_serialize_tree_str(node, &str);

		if (status == LXB_STATUS_OK)
		{
			RING_API_RETSTRING2((const char *)lexbor_str_data(&str), (int)lexbor_str_length(&str));
			lexbor_str_destroy(&str, node->owner_document->text, false);
		}
	}
}

RING_FUNC(ring_html_node_tag)
{
	if (RING_API_PARACOUNT != 1 || !RING_API_ISCPOINTER(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}
	lxb_dom_element_t *element = (lxb_dom_element_t *)RING_API_GETCPOINTER(1, RING_HTML_NODE);
	if (element != NULL)
	{
		size_t len;
		const lxb_char_t *tag = lxb_dom_element_tag_name(element, &len);
		if (tag != NULL)
		{
			RING_API_RETSTRING2((const char *)tag, (int)len);
		}
	}
}

RING_FUNC(ring_html_node_attr)
{
	if (RING_API_PARACOUNT != 2 || !RING_API_ISCPOINTER(1) || !RING_API_ISSTRING(2))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}
	lxb_dom_element_t *element = (lxb_dom_element_t *)RING_API_GETCPOINTER(1, RING_HTML_NODE);
	const lxb_char_t *attr_name = (const lxb_char_t *)RING_API_GETSTRING(2);
	size_t attr_name_len = (size_t)RING_API_GETSTRINGSIZE(2);

	if (element != NULL)
	{
		size_t value_len;
		const lxb_char_t *value = lxb_dom_element_get_attribute(element, attr_name, attr_name_len, &value_len);
		if (value != NULL)
		{
			RING_API_RETSTRING2((const char *)value, (int)value_len);
		}
	}
}

RING_FUNC(ring_html_node_parent)
{
	if (RING_API_PARACOUNT != 1 || !RING_API_ISCPOINTER(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}
	lxb_dom_node_t *node = (lxb_dom_node_t *)RING_API_GETCPOINTER(1, RING_HTML_NODE);
	if (node != NULL && node->parent != NULL)
	{

		if (node->parent->type == LXB_DOM_NODE_TYPE_ELEMENT)
		{

			RING_API_RETMANAGEDCPOINTER(node->parent, RING_HTML_NODE, NULL);
		}
	}
}

RING_FUNC(ring_html_node_next_sibling)
{
	if (RING_API_PARACOUNT != 1 || !RING_API_ISCPOINTER(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}
	lxb_dom_node_t *node = (lxb_dom_node_t *)RING_API_GETCPOINTER(1, RING_HTML_NODE);
	if (node != NULL)
	{
		lxb_dom_node_t *sibling = node->next;

		while (sibling != NULL && sibling->type != LXB_DOM_NODE_TYPE_ELEMENT)
		{
			sibling = sibling->next;
		}
		if (sibling != NULL)
		{

			RING_API_RETMANAGEDCPOINTER(sibling, RING_HTML_NODE, NULL);
		}
	}
}

RING_FUNC(ring_html_node_prev_sibling)
{
	if (RING_API_PARACOUNT != 1 || !RING_API_ISCPOINTER(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}
	lxb_dom_node_t *node = (lxb_dom_node_t *)RING_API_GETCPOINTER(1, RING_HTML_NODE);
	if (node != NULL)
	{
		lxb_dom_node_t *sibling = node->prev;

		while (sibling != NULL && sibling->type != LXB_DOM_NODE_TYPE_ELEMENT)
		{
			sibling = sibling->prev;
		}
		if (sibling != NULL)
		{

			RING_API_RETMANAGEDCPOINTER(sibling, RING_HTML_NODE, NULL);
		}
	}
}

RING_FUNC(ring_html_node_children)
{
	if (RING_API_PARACOUNT != 1 || !RING_API_ISCPOINTER(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}
	lxb_dom_node_t *node = (lxb_dom_node_t *)RING_API_GETCPOINTER(1, RING_HTML_NODE);
	List *pResultList = RING_API_NEWLIST;

	if (node != NULL)
	{
		lxb_dom_node_t *child = node->first_child;
		while (child != NULL)
		{

			if (child->type == LXB_DOM_NODE_TYPE_ELEMENT)
			{
				List *pNodeList = ring_list_newlist_gc(RING_API_STATE, pResultList);

				ring_list_addcpointer_gc(RING_API_STATE, pNodeList, child, RING_HTML_NODE);
			}
			child = child->next;
		}
	}
	RING_API_RETLIST(pResultList);
}

RING_FUNC(ring_html_node_has_attr)
{
	if (RING_API_PARACOUNT != 2 || !RING_API_ISCPOINTER(1) || !RING_API_ISSTRING(2))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}
	lxb_dom_element_t *element = (lxb_dom_element_t *)RING_API_GETCPOINTER(1, RING_HTML_NODE);
	const lxb_char_t *attr_name = (const lxb_char_t *)RING_API_GETSTRING(2);
	size_t attr_name_len = (size_t)RING_API_GETSTRINGSIZE(2);

	if (element != NULL)
	{
		bool result = lxb_dom_element_has_attribute(element, attr_name, attr_name_len);
		RING_API_RETNUMBER(result);
	}
	else
	{
		RING_API_RETNUMBER(0);
	}
}

RING_FUNC(ring_html_create_element)
{
	if (RING_API_PARACOUNT != 2 || !RING_API_ISCPOINTER(1) || !RING_API_ISSTRING(2))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}
	lxb_html_document_t *document = (lxb_html_document_t *)RING_API_GETCPOINTER(1, RING_HTML_DOC);
	const lxb_char_t *tag_name = (const lxb_char_t *)RING_API_GETSTRING(2);
	size_t tag_name_len = (size_t)RING_API_GETSTRINGSIZE(2);

	if (document == NULL)
	{
		RING_API_ERROR("Invalid document pointer.");
		return;
	}

	lxb_dom_element_t *element = lxb_dom_document_create_element(&document->dom_document, tag_name, tag_name_len, NULL);
	if (element == NULL)
	{
		RING_API_ERROR("Failed to create element.");
		return;
	}

	RING_API_RETMANAGEDCPOINTER(element, RING_HTML_NODE, NULL);
}

RING_FUNC(ring_html_create_text_node)
{
	if (RING_API_PARACOUNT != 2 || !RING_API_ISCPOINTER(1) || !RING_API_ISSTRING(2))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}
	lxb_html_document_t *document = (lxb_html_document_t *)RING_API_GETCPOINTER(1, RING_HTML_DOC);
	const lxb_char_t *text = (const lxb_char_t *)RING_API_GETSTRING(2);
	size_t text_len = (size_t)RING_API_GETSTRINGSIZE(2);

	if (document == NULL)
	{
		RING_API_ERROR("Invalid document pointer.");
		return;
	}

	lxb_dom_text_t *text_node = lxb_dom_document_create_text_node(&document->dom_document, text, text_len);
	if (text_node == NULL)
	{
		RING_API_ERROR("Failed to create text node.");
		return;
	}

	RING_API_RETMANAGEDCPOINTER(text_node, RING_HTML_NODE, NULL);
}

RING_FUNC(ring_html_node_append_child)
{
	if (RING_API_PARACOUNT != 2 || !RING_API_ISCPOINTER(1) || !RING_API_ISCPOINTER(2))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}
	lxb_dom_node_t *parent = (lxb_dom_node_t *)RING_API_GETCPOINTER(1, RING_HTML_NODE);
	lxb_dom_node_t *child = (lxb_dom_node_t *)RING_API_GETCPOINTER(2, RING_HTML_NODE);

	if (parent == NULL || child == NULL)
	{
		RING_API_ERROR("Invalid node pointer.");
		return;
	}

	lxb_dom_node_insert_child(parent, child);
	RING_API_RETNUMBER(1);
}

RING_FUNC(ring_html_node_insert_before)
{
	if (RING_API_PARACOUNT != 2 || !RING_API_ISCPOINTER(1) || !RING_API_ISCPOINTER(2))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}
	lxb_dom_node_t *target = (lxb_dom_node_t *)RING_API_GETCPOINTER(1, RING_HTML_NODE);
	lxb_dom_node_t *new_node = (lxb_dom_node_t *)RING_API_GETCPOINTER(2, RING_HTML_NODE);

	if (target == NULL || new_node == NULL)
	{
		RING_API_ERROR("Invalid node pointer.");
		return;
	}

	lxb_dom_node_insert_before(target, new_node);
	RING_API_RETNUMBER(1);
}

RING_FUNC(ring_html_node_insert_after)
{
	if (RING_API_PARACOUNT != 2 || !RING_API_ISCPOINTER(1) || !RING_API_ISCPOINTER(2))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}
	lxb_dom_node_t *target = (lxb_dom_node_t *)RING_API_GETCPOINTER(1, RING_HTML_NODE);
	lxb_dom_node_t *new_node = (lxb_dom_node_t *)RING_API_GETCPOINTER(2, RING_HTML_NODE);

	if (target == NULL || new_node == NULL)
	{
		RING_API_ERROR("Invalid node pointer.");
		return;
	}

	lxb_dom_node_insert_after(target, new_node);
	RING_API_RETNUMBER(1);
}

RING_FUNC(ring_html_node_remove)
{
	if (RING_API_PARACOUNT != 1 || !RING_API_ISCPOINTER(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}
	lxb_dom_node_t *node = (lxb_dom_node_t *)RING_API_GETCPOINTER(1, RING_HTML_NODE);

	if (node == NULL)
	{
		RING_API_ERROR("Invalid node pointer.");
		return;
	}

	lxb_dom_node_remove(node);
	RING_API_RETNUMBER(1);
}

RING_FUNC(ring_html_node_set_attr)
{
	if (RING_API_PARACOUNT != 3 || !RING_API_ISCPOINTER(1) || !RING_API_ISSTRING(2) || !RING_API_ISSTRING(3))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}
	lxb_dom_element_t *element = (lxb_dom_element_t *)RING_API_GETCPOINTER(1, RING_HTML_NODE);
	const lxb_char_t *attr_name = (const lxb_char_t *)RING_API_GETSTRING(2);
	size_t attr_name_len = (size_t)RING_API_GETSTRINGSIZE(2);
	const lxb_char_t *attr_value = (const lxb_char_t *)RING_API_GETSTRING(3);
	size_t attr_value_len = (size_t)RING_API_GETSTRINGSIZE(3);

	if (element == NULL)
	{
		RING_API_ERROR("Invalid element pointer.");
		return;
	}

	lxb_dom_attr_t *attr = lxb_dom_element_set_attribute(element, attr_name, attr_name_len, attr_value, attr_value_len);
	if (attr == NULL)
	{
		RING_API_ERROR("Failed to set attribute.");
		return;
	}

	RING_API_RETNUMBER(1);
}

RING_FUNC(ring_html_node_remove_attr)
{
	if (RING_API_PARACOUNT != 2 || !RING_API_ISCPOINTER(1) || !RING_API_ISSTRING(2))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}
	lxb_dom_element_t *element = (lxb_dom_element_t *)RING_API_GETCPOINTER(1, RING_HTML_NODE);
	const lxb_char_t *attr_name = (const lxb_char_t *)RING_API_GETSTRING(2);
	size_t attr_name_len = (size_t)RING_API_GETSTRINGSIZE(2);

	if (element == NULL)
	{
		RING_API_ERROR("Invalid element pointer.");
		return;
	}

	lxb_dom_element_remove_attribute(element, attr_name, attr_name_len);
	RING_API_RETNUMBER(1);
}

RING_FUNC(ring_html_node_get_all_attrs)
{
	if (RING_API_PARACOUNT != 1 || !RING_API_ISCPOINTER(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}
	lxb_dom_element_t *element = (lxb_dom_element_t *)RING_API_GETCPOINTER(1, RING_HTML_NODE);

	List *pResultList = RING_API_NEWLIST;

	if (element != NULL)
	{
		lxb_dom_attr_t *attr = lxb_dom_element_first_attribute(element);
		while (attr != NULL)
		{
			size_t name_len, value_len;
			const lxb_char_t *name = lxb_dom_attr_local_name(attr, &name_len);
			const lxb_char_t *value = lxb_dom_attr_value(attr, &value_len);

			List *pAttrPair = ring_list_newlist_gc(RING_API_STATE, pResultList);
			ring_list_addstring2_gc(RING_API_STATE, pAttrPair, (const char *)name, (int)name_len);
			if (value != NULL)
			{
				ring_list_addstring2_gc(RING_API_STATE, pAttrPair, (const char *)value, (int)value_len);
			}
			else
			{
				ring_list_addstring_gc(RING_API_STATE, pAttrPair, "");
			}

			attr = lxb_dom_element_next_attribute(attr);
		}
	}

	RING_API_RETLIST(pResultList);
}

RING_FUNC(ring_html_node_set_inner_text)
{
	if (RING_API_PARACOUNT != 2 || !RING_API_ISCPOINTER(1) || !RING_API_ISSTRING(2))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}
	lxb_dom_node_t *node = (lxb_dom_node_t *)RING_API_GETCPOINTER(1, RING_HTML_NODE);
	const lxb_char_t *text = (const lxb_char_t *)RING_API_GETSTRING(2);
	size_t text_len = (size_t)RING_API_GETSTRINGSIZE(2);

	if (node == NULL)
	{
		RING_API_ERROR("Invalid node pointer.");
		return;
	}

	lxb_status_t status = lxb_dom_node_text_content_set(node, text, text_len);
	if (status != LXB_STATUS_OK)
	{
		RING_API_ERROR("Failed to set inner text.");
		return;
	}

	RING_API_RETNUMBER(1);
}

RING_FUNC(ring_html_node_set_inner_html)
{
	if (RING_API_PARACOUNT != 2 || !RING_API_ISCPOINTER(1) || !RING_API_ISSTRING(2))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}
	lxb_dom_element_t *element = (lxb_dom_element_t *)RING_API_GETCPOINTER(1, RING_HTML_NODE);
	const lxb_char_t *html = (const lxb_char_t *)RING_API_GETSTRING(2);
	size_t html_len = (size_t)RING_API_GETSTRINGSIZE(2);

	if (element == NULL)
	{
		RING_API_ERROR("Invalid element pointer.");
		return;
	}

	lxb_html_element_t *result = lxb_html_element_inner_html_set((lxb_html_element_t *)element, html, html_len);
	if (result == NULL)
	{
		RING_API_ERROR("Failed to set inner HTML.");
		return;
	}

	RING_API_RETNUMBER(1);
}

RING_FUNC(ring_html_get_root)
{
	if (RING_API_PARACOUNT != 1 || !RING_API_ISCPOINTER(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}
	lxb_html_document_t *document = (lxb_html_document_t *)RING_API_GETCPOINTER(1, RING_HTML_DOC);
	if (document != NULL)
	{
		lxb_dom_element_t *root = lxb_dom_document_element(&document->dom_document);
		if (root != NULL)
		{
			RING_API_RETMANAGEDCPOINTER(root, RING_HTML_NODE, NULL);
		}
	}
}

RING_FUNC(ring_html_get_head)
{
	if (RING_API_PARACOUNT != 1 || !RING_API_ISCPOINTER(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}
	lxb_html_document_t *document = (lxb_html_document_t *)RING_API_GETCPOINTER(1, RING_HTML_DOC);
	if (document != NULL)
	{
		lxb_html_head_element_t *head = lxb_html_document_head_element(document);
		if (head != NULL)
		{
			RING_API_RETMANAGEDCPOINTER(head, RING_HTML_NODE, NULL);
		}
	}
}

RING_FUNC(ring_html_node_first_child)
{
	if (RING_API_PARACOUNT != 1 || !RING_API_ISCPOINTER(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}
	lxb_dom_node_t *node = (lxb_dom_node_t *)RING_API_GETCPOINTER(1, RING_HTML_NODE);
	if (node != NULL)
	{
		lxb_dom_node_t *child = node->first_child;

		while (child != NULL && child->type != LXB_DOM_NODE_TYPE_ELEMENT)
		{
			child = child->next;
		}
		if (child != NULL)
		{
			RING_API_RETMANAGEDCPOINTER(child, RING_HTML_NODE, NULL);
		}
	}
}

RING_FUNC(ring_html_node_last_child)
{
	if (RING_API_PARACOUNT != 1 || !RING_API_ISCPOINTER(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}
	lxb_dom_node_t *node = (lxb_dom_node_t *)RING_API_GETCPOINTER(1, RING_HTML_NODE);
	if (node != NULL)
	{
		lxb_dom_node_t *child = node->last_child;

		while (child != NULL && child->type != LXB_DOM_NODE_TYPE_ELEMENT)
		{
			child = child->prev;
		}
		if (child != NULL)
		{
			RING_API_RETMANAGEDCPOINTER(child, RING_HTML_NODE, NULL);
		}
	}
}

RING_FUNC(ring_html_node_inner_html)
{
	if (RING_API_PARACOUNT != 1 || !RING_API_ISCPOINTER(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}
	lxb_dom_node_t *node = (lxb_dom_node_t *)RING_API_GETCPOINTER(1, RING_HTML_NODE);
	if (node != NULL)
	{
		lexbor_str_t str = {0};
		lxb_status_t status;

		lxb_dom_node_t *child = node->first_child;
		while (child != NULL)
		{
			status = lxb_html_serialize_tree_str(child, &str);
			if (status != LXB_STATUS_OK)
			{
				lexbor_str_destroy(&str, node->owner_document->text, false);
				RING_API_ERROR("Failed to serialize inner HTML.");
				return;
			}
			child = child->next;
		}

		if (str.length > 0)
		{
			RING_API_RETSTRING2((const char *)lexbor_str_data(&str), (int)lexbor_str_length(&str));
			lexbor_str_destroy(&str, node->owner_document->text, false);
		}
		else
		{
			RING_API_RETSTRING("");
		}
	}
}

static bool resolve_root_node(void *pState, List *pList, lxb_dom_node_t **root_node, lxb_html_document_t **doc_ptr)
{
	*root_node = NULL;
	*doc_ptr = NULL;

	if (ring_vm_api_iscpointerlist(pState, pList))
	{
		const char *cType = ring_list_getstring(pList, 2);
		if (strcmp(cType, RING_HTML_DOC) == 0)
		{
			*doc_ptr = (lxb_html_document_t *)ring_list_getpointer(pList, 1);
			*root_node = lxb_dom_interface_node(*doc_ptr);
		}
		else if (strcmp(cType, RING_HTML_NODE) == 0)
		{
			*root_node = (lxb_dom_node_t *)ring_list_getpointer(pList, 1);
			*doc_ptr = (lxb_html_document_t *)((*root_node)->owner_document);
		}
	}

	return (*root_node != NULL && *doc_ptr != NULL);
}

static lxb_status_t collect_elements_by(lxb_dom_node_t *root_node, lxb_html_document_t *doc_ptr, bool by_class, const lxb_char_t *name, size_t name_len, lxb_dom_collection_t *collection)
{
	if (by_class)
	{
		return lxb_dom_node_by_class_name(root_node, collection, name, name_len);
	}
	return lxb_dom_node_by_tag_name(root_node, collection, name, name_len);
}

RING_FUNC(ring_html_by_id)
{
	if (RING_API_PARACOUNT != 2 || !RING_API_ISCPOINTER(1) || !RING_API_ISSTRING(2))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	lxb_dom_node_t *root_node = NULL;
	lxb_html_document_t *doc_ptr = NULL;
	if (!resolve_root_node(RING_API_STATE, RING_API_GETLIST(1), &root_node, &doc_ptr))
	{
		RING_API_ERROR("Invalid document or node pointer provided to getElementById().");
		return;
	}

	const lxb_char_t *name = (const lxb_char_t *)RING_API_GETSTRING(2);
	size_t name_len = (size_t)RING_API_GETSTRINGSIZE(2);

	lxb_dom_node_t *element = lxb_dom_node_by_id(root_node, name, name_len);
	if (element != NULL)
	{
		RING_API_RETMANAGEDCPOINTER(element, RING_HTML_NODE, NULL);
	}
}

RING_FUNC(ring_html_elements_by_tag_name)
{
	if (RING_API_PARACOUNT != 2 || !RING_API_ISCPOINTER(1) || !RING_API_ISSTRING(2))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	lxb_dom_node_t *root_node = NULL;
	lxb_html_document_t *doc_ptr = NULL;
	if (!resolve_root_node(RING_API_STATE, RING_API_GETLIST(1), &root_node, &doc_ptr))
	{
		RING_API_ERROR("Invalid document or node pointer provided to getElementsByTagName().");
		return;
	}

	const lxb_char_t *name = (const lxb_char_t *)RING_API_GETSTRING(2);
	size_t name_len = (size_t)RING_API_GETSTRINGSIZE(2);

	lxb_dom_collection_t *collection = lxb_dom_collection_make(&doc_ptr->dom_document, 16);
	collect_elements_by(root_node, doc_ptr, false, name, name_len, collection);

	List *pResultList = RING_API_NEWLIST;

	if (collection != NULL)
	{
		for (size_t i = 0; i < lxb_dom_collection_length(collection); i++)
		{
			lxb_dom_element_t *element = lxb_dom_collection_element(collection, i);
			List *pNodeList = ring_list_newlist_gc(RING_API_STATE, pResultList);

			ring_list_addcpointer_gc(RING_API_STATE, pNodeList, element, RING_HTML_NODE);
		}
	}

	lxb_dom_collection_destroy(collection, true);

	RING_API_RETLIST(pResultList);
}

RING_FUNC(ring_html_elements_by_class_name)
{
	if (RING_API_PARACOUNT != 2 || !RING_API_ISCPOINTER(1) || !RING_API_ISSTRING(2))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	lxb_dom_node_t *root_node = NULL;
	lxb_html_document_t *doc_ptr = NULL;
	if (!resolve_root_node(RING_API_STATE, RING_API_GETLIST(1), &root_node, &doc_ptr))
	{
		RING_API_ERROR("Invalid document or node pointer provided to getElementsByClassName().");
		return;
	}

	const lxb_char_t *name = (const lxb_char_t *)RING_API_GETSTRING(2);
	size_t name_len = (size_t)RING_API_GETSTRINGSIZE(2);

	lxb_dom_collection_t *collection = lxb_dom_collection_make(&doc_ptr->dom_document, 16);
	collect_elements_by(root_node, doc_ptr, true, name, name_len, collection);

	List *pResultList = RING_API_NEWLIST;

	if (collection != NULL)
	{
		for (size_t i = 0; i < lxb_dom_collection_length(collection); i++)
		{
			lxb_dom_element_t *element = lxb_dom_collection_element(collection, i);
			List *pNodeList = ring_list_newlist_gc(RING_API_STATE, pResultList);

			ring_list_addcpointer_gc(RING_API_STATE, pNodeList, element, RING_HTML_NODE);
		}
	}

	lxb_dom_collection_destroy(collection, true);

	RING_API_RETLIST(pResultList);
}

static lxb_status_t match_callback(lxb_dom_node_t *node, lxb_css_selector_specificity_t spec, void *ctx)
{
	(void)node;
	(void)spec;
	*(bool *)ctx = true;
	return LXB_STATUS_OK;
}

RING_FUNC(ring_html_node_matches)
{
	if (RING_API_PARACOUNT != 2 || !RING_API_ISCPOINTER(1) || !RING_API_ISSTRING(2))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	lxb_dom_node_t *node = (lxb_dom_node_t *)RING_API_GETCPOINTER(1, RING_HTML_NODE);
	if (node == NULL)
	{
		RING_API_ERROR("Invalid node pointer.");
		return;
	}

	const lxb_char_t *selector_str = (const lxb_char_t *)RING_API_GETSTRING(2);
	size_t selector_len = (size_t)RING_API_GETSTRINGSIZE(2);

	lxb_status_t status;
	lxb_css_parser_t *parser = lxb_css_parser_create();
	status = lxb_css_parser_init(parser, NULL);

	lxb_css_selector_list_t *list = lxb_css_selectors_parse(parser, selector_str, selector_len);
	if (list == NULL)
	{
		RING_API_ERROR("Failed to parse CSS selector.");
		lxb_css_parser_destroy(parser, true);
		return;
	}

	lxb_selectors_t *selectors = lxb_selectors_create();
	status = lxb_selectors_init(selectors);
	if (status != LXB_STATUS_OK)
	{
		RING_API_ERROR("Failed to init selectors object.");
		lxb_css_selector_list_destroy(list);
		lxb_css_parser_destroy(parser, true);
		lxb_selectors_destroy(selectors, true);
		return;
	}

	bool matched = false;
	status = lxb_selectors_match_node(selectors, node, list, match_callback, &matched);

	lxb_css_selector_list_destroy(list);
	lxb_selectors_destroy(selectors, true);
	lxb_css_parser_destroy(parser, true);

	if (status != LXB_STATUS_OK)
	{
		RING_API_ERROR("Failed to match CSS selector.");
		return;
	}

	RING_API_RETNUMBER(matched);
}

RING_FUNC(ring_html_node_clone)
{
	if (RING_API_PARACOUNT != 2 || !RING_API_ISCPOINTER(1) || !RING_API_ISNUMBER(2))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	lxb_dom_node_t *node = (lxb_dom_node_t *)RING_API_GETCPOINTER(1, RING_HTML_NODE);
	bool deep = (RING_API_GETNUMBER(2) != 0);

	if (node == NULL)
	{
		RING_API_ERROR("Invalid node pointer.");
		return;
	}

	lxb_dom_node_t *clone = lxb_dom_node_clone(node, deep);
	if (clone == NULL)
	{
		RING_API_ERROR("Failed to clone node.");
		return;
	}

	RING_API_RETMANAGEDCPOINTER(clone, RING_HTML_NODE, NULL);
}

RING_FUNC(ring_html_node_replace_child)
{
	if (RING_API_PARACOUNT != 3 || !RING_API_ISCPOINTER(1) || !RING_API_ISCPOINTER(2) || !RING_API_ISCPOINTER(3))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	lxb_dom_node_t *parent = (lxb_dom_node_t *)RING_API_GETCPOINTER(1, RING_HTML_NODE);
	lxb_dom_node_t *new_node = (lxb_dom_node_t *)RING_API_GETCPOINTER(2, RING_HTML_NODE);
	lxb_dom_node_t *old_child = (lxb_dom_node_t *)RING_API_GETCPOINTER(3, RING_HTML_NODE);

	if (parent == NULL || new_node == NULL || old_child == NULL)
	{
		RING_API_ERROR("Invalid node pointer.");
		return;
	}

	lxb_dom_exception_code_t code = lxb_dom_node_replace_child(parent, new_node, old_child);
	if (code != LXB_DOM_EXCEPTION_OK)
	{
		RING_API_ERROR("Failed to replace child node.");
		return;
	}

	RING_API_RETNUMBER(1);
}

RING_FUNC(ring_html_node_child_nodes)
{
	if (RING_API_PARACOUNT != 1 || !RING_API_ISCPOINTER(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}
	lxb_dom_node_t *node = (lxb_dom_node_t *)RING_API_GETCPOINTER(1, RING_HTML_NODE);
	List *pResultList = RING_API_NEWLIST;

	if (node != NULL)
	{
		lxb_dom_node_t *child = node->first_child;
		while (child != NULL)
		{
			List *pNodeList = ring_list_newlist_gc(RING_API_STATE, pResultList);

			ring_list_addcpointer_gc(RING_API_STATE, pNodeList, child, RING_HTML_NODE);
			child = child->next;
		}
	}
	RING_API_RETLIST(pResultList);
}

RING_FUNC(ring_html_node_type)
{
	if (RING_API_PARACOUNT != 1 || !RING_API_ISCPOINTER(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}
	lxb_dom_node_t *node = (lxb_dom_node_t *)RING_API_GETCPOINTER(1, RING_HTML_NODE);

	if (node != NULL)
	{
		RING_API_RETNUMBER(node->type);
	}
}

RING_FUNC(ring_html_node_name)
{
	if (RING_API_PARACOUNT != 1 || !RING_API_ISCPOINTER(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}
	lxb_dom_node_t *node = (lxb_dom_node_t *)RING_API_GETCPOINTER(1, RING_HTML_NODE);

	if (node != NULL)
	{
		size_t len;
		const lxb_char_t *name = lxb_dom_node_name(node, &len);
		if (name != NULL)
		{
			RING_API_RETSTRING2((const char *)name, (int)len);
		}
	}
}

RING_FUNC(ring_html_create_comment)
{
	if (RING_API_PARACOUNT != 2 || !RING_API_ISCPOINTER(1) || !RING_API_ISSTRING(2))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}
	lxb_html_document_t *document = (lxb_html_document_t *)RING_API_GETCPOINTER(1, RING_HTML_DOC);
	const lxb_char_t *data = (const lxb_char_t *)RING_API_GETSTRING(2);
	size_t data_len = (size_t)RING_API_GETSTRINGSIZE(2);

	if (document == NULL)
	{
		RING_API_ERROR("Invalid document pointer.");
		return;
	}

	lxb_dom_comment_t *comment = lxb_dom_document_create_comment(&document->dom_document, data, data_len);
	if (comment == NULL)
	{
		RING_API_ERROR("Failed to create comment node.");
		return;
	}

	RING_API_RETMANAGEDCPOINTER(comment, RING_HTML_NODE, NULL);
}

RING_FUNC(ring_html_create_document_fragment)
{
	if (RING_API_PARACOUNT != 1 || !RING_API_ISCPOINTER(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}
	lxb_html_document_t *document = (lxb_html_document_t *)RING_API_GETCPOINTER(1, RING_HTML_DOC);

	if (document == NULL)
	{
		RING_API_ERROR("Invalid document pointer.");
		return;
	}

	lxb_dom_document_fragment_t *fragment = lxb_dom_document_create_document_fragment(&document->dom_document);
	if (fragment == NULL)
	{
		RING_API_ERROR("Failed to create document fragment.");
		return;
	}

	RING_API_RETMANAGEDCPOINTER(fragment, RING_HTML_NODE, NULL);
}

RING_FUNC(ring_html_parse_fragment)
{
	if (RING_API_PARACOUNT != 3 || !RING_API_ISCPOINTER(1) || !RING_API_ISSTRING(2) || !RING_API_ISSTRING(3))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	lxb_html_document_t *document = (lxb_html_document_t *)RING_API_GETCPOINTER(1, RING_HTML_DOC);
	const lxb_char_t *html = (const lxb_char_t *)RING_API_GETSTRING(2);
	size_t html_len = (size_t)RING_API_GETSTRINGSIZE(2);
	const lxb_char_t *context = (const lxb_char_t *)RING_API_GETSTRING(3);
	size_t context_len = (size_t)RING_API_GETSTRINGSIZE(3);

	if (document == NULL)
	{
		RING_API_ERROR("Invalid document pointer.");
		return;
	}

	lxb_tag_id_t tag_id = lxb_tag_id_by_name(document->dom_document.tags, context, context_len);
	if (tag_id == LXB_TAG__UNDEF)
	{
		tag_id = LXB_TAG_DIV;
	}

	lxb_html_parser_t *parser = lxb_html_parser_create();
	if (parser == NULL || lxb_html_parser_init(parser) != LXB_STATUS_OK)
	{
		if (parser != NULL)
		{
			lxb_html_parser_destroy(parser);
		}
		RING_API_ERROR("Failed to create HTML parser.");
		return;
	}

	lxb_dom_node_t *root = lxb_html_parse_fragment_by_tag_id(parser, document, tag_id, LXB_NS_HTML, html, html_len);

	lxb_html_parser_destroy(parser);

	if (root == NULL)
	{
		RING_API_ERROR("Failed to parse HTML fragment.");
		return;
	}

	RING_API_RETMANAGEDCPOINTER(root, RING_HTML_NODE, NULL);
}

RING_FUNC(ring_html_node_serialize_ext)
{
	if (RING_API_PARACOUNT != 4 || !RING_API_ISCPOINTER(1) || !RING_API_ISNUMBER(2) || !RING_API_ISSTRING(3) || !RING_API_ISNUMBER(4))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	lxb_dom_node_t *node = (lxb_dom_node_t *)RING_API_GETCPOINTER(1, RING_HTML_NODE);
	lxb_html_serialize_ext_opt_t opt = (lxb_html_serialize_ext_opt_t)RING_API_GETNUMBER(2);
	const lxb_char_t *indent_data = (const lxb_char_t *)RING_API_GETSTRING(3);
	size_t indent_len = (size_t)RING_API_GETSTRINGSIZE(3);
	bool with_current = (RING_API_GETNUMBER(4) != 0);

	if (node == NULL)
	{
		RING_API_ERROR("Invalid node pointer.");
		return;
	}

	lexbor_str_t indent;
	indent.data = (lxb_char_t *)indent_data;
	indent.length = indent_len;

	lexbor_str_t str = {0};
	lxb_status_t status = lxb_html_serialize_ext_tree_str(node, &str, opt, &indent, with_current);
	if (status != LXB_STATUS_OK)
	{
		RING_API_ERROR("Failed to serialize node.");
		return;
	}

	RING_API_RETSTRING2((const char *)lexbor_str_data(&str), (int)lexbor_str_length(&str));
	lexbor_str_destroy(&str, node->owner_document->text, false);
}

typedef struct
{
	lxb_html_parser_t *parser;
	lxb_html_document_t *doc;
	bool finished;
}
ring_html_parser_t;

void free_html_parser(void *pState, void *pWrapped)
{
	(void)pState;
	ring_html_parser_t *wrapped = (ring_html_parser_t *)pWrapped;

	if (wrapped != NULL)
	{
		if (wrapped->parser != NULL)
		{
			lxb_html_parser_destroy(wrapped->parser);
		}
		lexbor_free(wrapped);
	}
}

RING_FUNC(ring_html_parser_create)
{
	int paracount = RING_API_PARACOUNT;
	if ((paracount != 1 && paracount != 2 && paracount != 3) || !RING_API_ISNUMBER(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}
	bool scripting = (RING_API_GETNUMBER(1) != 0);
	bool styles = false;
	const char *observer_names[4] = {"", "", "", ""};
	bool has_observer = false;
	if (paracount >= 2)
	{
		if (!RING_API_ISNUMBER(2))
		{
			RING_API_ERROR(RING_API_BADPARATYPE);
			return;
		}
		styles = (RING_API_GETNUMBER(2) != 0);
	}
	if (paracount == 3)
	{
		has_observer = read_observer_names(pPointer, 3, observer_names);
	}

	ring_html_parser_t *wrapped = (ring_html_parser_t *)lexbor_calloc(1, sizeof(ring_html_parser_t));
	if (wrapped == NULL)
	{
		RING_API_ERROR("Failed to create HTML parser.");
		return;
	}

	wrapped->parser = lxb_html_parser_create();
	if (wrapped->parser == NULL || lxb_html_parser_init(wrapped->parser) != LXB_STATUS_OK)
	{
		free_html_parser(RING_API_STATE, wrapped);
		RING_API_ERROR("Failed to create HTML parser.");
		return;
	}

	lxb_html_parser_scripting_set(wrapped->parser, scripting);

	wrapped->doc = lxb_html_parse_chunk_begin(wrapped->parser);
	if (wrapped->doc == NULL)
	{
		free_html_parser(RING_API_STATE, wrapped);
		RING_API_ERROR("Failed to begin HTML parsing.");
		return;
	}

	if (styles && lxb_style_init(wrapped->doc) != LXB_STATUS_OK)
	{
		free_html_parser(RING_API_STATE, wrapped);
		RING_API_ERROR("Failed to enable styles.");
		return;
	}

	if (has_observer && !install_observer(wrapped->doc, pPointer, observer_names))
	{
		free_html_parser(RING_API_STATE, wrapped);
		RING_API_ERROR("Failed to enable mutation observer.");
		return;
	}

	wrapped->finished = false;

	RING_API_RETMANAGEDCPOINTER(wrapped, RING_HTML_PARSER, free_html_parser);
}

RING_FUNC(ring_html_parser_feed)
{
	if (RING_API_PARACOUNT != 2 || !RING_API_ISCPOINTER(1) || !RING_API_ISSTRING(2))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	ring_html_parser_t *wrapped = (ring_html_parser_t *)RING_API_GETCPOINTER(1, RING_HTML_PARSER);
	const lxb_char_t *chunk = (const lxb_char_t *)RING_API_GETSTRING(2);
	size_t chunk_len = (size_t)RING_API_GETSTRINGSIZE(2);

	if (wrapped == NULL || wrapped->parser == NULL || wrapped->finished)
	{
		RING_API_ERROR("Invalid or finished HTML parser.");
		return;
	}

	lxb_status_t status = lxb_html_parse_chunk_process(wrapped->parser, chunk, chunk_len);
	if (status != LXB_STATUS_OK)
	{
		RING_API_ERROR("Failed to process HTML chunk.");
		return;
	}

	RING_API_RETNUMBER(1);
}

RING_FUNC(ring_html_parser_finish)
{
	if (RING_API_PARACOUNT != 1 || !RING_API_ISCPOINTER(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	ring_html_parser_t *wrapped = (ring_html_parser_t *)RING_API_GETCPOINTER(1, RING_HTML_PARSER);

	if (wrapped == NULL || wrapped->parser == NULL || wrapped->finished)
	{
		RING_API_ERROR("Invalid or finished HTML parser.");
		return;
	}

	lxb_status_t status = lxb_html_parse_chunk_end(wrapped->parser);
	if (status != LXB_STATUS_OK)
	{
		RING_API_ERROR("Failed to finish HTML parsing.");
		return;
	}

	wrapped->finished = true;

	lxb_html_document_t *document = wrapped->doc;
	wrapped->doc = NULL;

	RING_API_RETMANAGEDCPOINTER(document, RING_HTML_DOC, free_html_doc);
}

static bool ensure_styles(lxb_html_document_t *document)
{
	if (document == NULL)
	{
		return false;
	}

	if (document->dom_document.css == NULL)
	{
		if (lxb_style_init(document) != LXB_STATUS_OK)
		{
			return false;
		}

		observer_reinstall_if_present(document);
	}

	return true;
}

RING_FUNC(ring_html_doc_enable_styles)
{
	if (RING_API_PARACOUNT != 1 || !RING_API_ISCPOINTER(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	lxb_html_document_t *document = (lxb_html_document_t *)RING_API_GETCPOINTER(1, RING_HTML_DOC);

	if (!ensure_styles(document))
	{
		RING_API_ERROR("Failed to enable styles.");
		return;
	}

	RING_API_RETNUMBER(1);
}

RING_FUNC(ring_html_doc_styles_enabled)
{
	if (RING_API_PARACOUNT != 1 || !RING_API_ISCPOINTER(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	lxb_html_document_t *document = (lxb_html_document_t *)RING_API_GETCPOINTER(1, RING_HTML_DOC);

	RING_API_RETNUMBER(document != NULL && document->dom_document.css != NULL);
}

typedef struct
{
	lexbor_str_t *str;
	size_t capacity;
}
str_append_ctx_t;

static lxb_status_t str_append_callback(const lxb_char_t *data, size_t length, void *ctx)
{
	str_append_ctx_t *append_ctx = (str_append_ctx_t *)ctx;
	lexbor_str_t *str = append_ctx->str;
	size_t needed = str->length + length;

	if (needed > append_ctx->capacity)
	{
		size_t new_capacity = append_ctx->capacity != 0 ? append_ctx->capacity : 64;
		while (new_capacity < needed)
		{
			new_capacity *= 2;
		}
		lxb_char_t *new_data = (lxb_char_t *)lexbor_realloc(str->data, new_capacity);
		if (new_data == NULL)
		{
			return LXB_STATUS_ERROR_MEMORY_ALLOCATION;
		}
		str->data = new_data;
		append_ctx->capacity = new_capacity;
	}

	memcpy(str->data + str->length, data, length);
	str->length += length;

	return LXB_STATUS_OK;
}

RING_FUNC(ring_html_node_style_by_name)
{
	if (RING_API_PARACOUNT != 2 || !RING_API_ISCPOINTER(1) || !RING_API_ISSTRING(2))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	lxb_dom_node_t *node = (lxb_dom_node_t *)RING_API_GETCPOINTER(1, RING_HTML_NODE);
	const lxb_char_t *name = (const lxb_char_t *)RING_API_GETSTRING(2);
	size_t name_len = (size_t)RING_API_GETSTRINGSIZE(2);

	if (node == NULL || node->type != LXB_DOM_NODE_TYPE_ELEMENT)
	{
		RING_API_ERROR("Invalid element pointer.");
		return;
	}

	lxb_html_document_t *document = (lxb_html_document_t *)node->owner_document;
	if (!ensure_styles(document))
	{
		RING_API_ERROR("Failed to enable styles.");
		return;
	}

	lxb_dom_element_t *element = lxb_dom_interface_element(node);
	const lxb_css_rule_declaration_t *declr = lxb_dom_element_style_by_name(element, name, name_len);
	if (declr == NULL)
	{
		return;
	}

	lexbor_str_t str = {0};
	str_append_ctx_t append_ctx = {&str, 0};
	lxb_status_t status = lxb_css_rule_declaration_serialize(declr, str_append_callback, &append_ctx);
	if (status != LXB_STATUS_OK || str.data == NULL)
	{
		lexbor_free(str.data);
		RING_API_ERROR("Failed to serialize CSS declaration.");
		return;
	}

	/* Serialized form is "name: value". Return only the trimmed value. */
	const lxb_char_t *value = str.data;
	size_t value_len = str.length;
	const lxb_char_t *colon = (const lxb_char_t *)memchr(str.data, ':', str.length);
	if (colon != NULL)
	{
		value = colon + 1;
		value_len = str.length - (size_t)(value - str.data);
	}
	while (value_len > 0 && (*value == ' ' || *value == '\t'))
	{
		value++;
		value_len--;
	}
	while (value_len > 0 && (value[value_len - 1] == ' ' || value[value_len - 1] == '\t' || value[value_len - 1] == ';' || value[value_len - 1] == '\n' || value[value_len - 1] == '\r'))
	{
		value_len--;
	}

	RING_API_RETSTRING2((const char *)value, (int)value_len);
	lexbor_free(str.data);
}

RING_FUNC(ring_html_node_style_set)
{
	if (RING_API_PARACOUNT != 3 || !RING_API_ISCPOINTER(1) || !RING_API_ISSTRING(2) || !RING_API_ISSTRING(3))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	lxb_dom_node_t *node = (lxb_dom_node_t *)RING_API_GETCPOINTER(1, RING_HTML_NODE);
	const lxb_char_t *name = (const lxb_char_t *)RING_API_GETSTRING(2);
	size_t name_len = (size_t)RING_API_GETSTRINGSIZE(2);
	const lxb_char_t *value = (const lxb_char_t *)RING_API_GETSTRING(3);
	size_t value_len = (size_t)RING_API_GETSTRINGSIZE(3);

	if (node == NULL || node->type != LXB_DOM_NODE_TYPE_ELEMENT)
	{
		RING_API_ERROR("Invalid element pointer.");
		return;
	}

	lxb_html_document_t *document = (lxb_html_document_t *)node->owner_document;
	if (!ensure_styles(document))
	{
		RING_API_ERROR("Failed to enable styles.");
		return;
	}

	lxb_dom_element_t *element = lxb_dom_interface_element(node);

	if (value_len == 0)
	{
		lxb_dom_element_style_remove_by_name(element, name, name_len);
		RING_API_RETNUMBER(1);
		return;
	}

	size_t css_len = name_len + 2 + value_len;
	lxb_char_t *css = (lxb_char_t *)lexbor_malloc(css_len + 1);
	if (css == NULL)
	{
		RING_API_ERROR("Memory allocation error.");
		return;
	}
	memcpy(css, name, name_len);
	memcpy(css + name_len, ": ", 2);
	memcpy(css + name_len + 2, value, value_len);
	css[css_len] = '\0';

	lxb_status_t status = lxb_dom_element_style_parse(element, css, css_len);
	lexbor_free(css);

	if (status != LXB_STATUS_OK)
	{
		RING_API_ERROR("Failed to set CSS style.");
		return;
	}

	RING_API_RETNUMBER(1);
}

RING_FUNC(ring_html_node_style_parse)
{
	if (RING_API_PARACOUNT != 2 || !RING_API_ISCPOINTER(1) || !RING_API_ISSTRING(2))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	lxb_dom_node_t *node = (lxb_dom_node_t *)RING_API_GETCPOINTER(1, RING_HTML_NODE);
	const lxb_char_t *css = (const lxb_char_t *)RING_API_GETSTRING(2);
	size_t css_len = (size_t)RING_API_GETSTRINGSIZE(2);

	if (node == NULL || node->type != LXB_DOM_NODE_TYPE_ELEMENT)
	{
		RING_API_ERROR("Invalid element pointer.");
		return;
	}

	lxb_html_document_t *document = (lxb_html_document_t *)node->owner_document;
	if (!ensure_styles(document))
	{
		RING_API_ERROR("Failed to enable styles.");
		return;
	}

	lxb_dom_element_t *element = lxb_dom_interface_element(node);
	lxb_status_t status = lxb_dom_element_style_parse(element, css, css_len);
	if (status != LXB_STATUS_OK)
	{
		RING_API_ERROR("Failed to parse CSS style.");
		return;
	}

	RING_API_RETNUMBER(1);
}

RING_FUNC(ring_html_node_style_remove)
{
	if (RING_API_PARACOUNT != 2 || !RING_API_ISCPOINTER(1) || !RING_API_ISSTRING(2))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	lxb_dom_node_t *node = (lxb_dom_node_t *)RING_API_GETCPOINTER(1, RING_HTML_NODE);
	const lxb_char_t *name = (const lxb_char_t *)RING_API_GETSTRING(2);
	size_t name_len = (size_t)RING_API_GETSTRINGSIZE(2);

	if (node == NULL || node->type != LXB_DOM_NODE_TYPE_ELEMENT)
	{
		RING_API_ERROR("Invalid element pointer.");
		return;
	}

	lxb_html_document_t *document = (lxb_html_document_t *)node->owner_document;
	if (!ensure_styles(document))
	{
		RING_API_ERROR("Failed to enable styles.");
		return;
	}

	lxb_dom_element_t *element = lxb_dom_interface_element(node);
	lxb_dom_element_style_remove_by_name(element, name, name_len);

	RING_API_RETNUMBER(1);
}

RING_FUNC(ring_html_node_style_serialize)
{
	if (RING_API_PARACOUNT != 1 || !RING_API_ISCPOINTER(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	lxb_dom_node_t *node = (lxb_dom_node_t *)RING_API_GETCPOINTER(1, RING_HTML_NODE);

	if (node == NULL || node->type != LXB_DOM_NODE_TYPE_ELEMENT)
	{
		RING_API_ERROR("Invalid element pointer.");
		return;
	}

	lxb_html_document_t *document = (lxb_html_document_t *)node->owner_document;
	if (!ensure_styles(document))
	{
		RING_API_ERROR("Failed to enable styles.");
		return;
	}

	lxb_dom_element_t *element = lxb_dom_interface_element(node);

	lexbor_str_t str = {0};
	lxb_status_t status = lxb_dom_element_style_serialize_str(element, &str, LXB_DOM_ELEMENT_STYLE_OPT_UNDEF);
	if (status != LXB_STATUS_OK)
	{
		RING_API_ERROR("Failed to serialize CSS style.");
		return;
	}

	if (str.data != NULL && str.length > 0)
	{
		RING_API_RETSTRING2((const char *)lexbor_str_data(&str), (int)lexbor_str_length(&str));
	}
	else
	{
		RING_API_RETSTRING("");
	}
	lexbor_str_destroy(&str, node->owner_document->text, false);
}

typedef struct
{
	lxb_url_parser_t *parser;
	lxb_url_t *url;
}
ring_url_t;

void free_url(void *pState, void *pWrapped)
{
	(void)pState;
	ring_url_t *wrapped = (ring_url_t *)pWrapped;

	if (wrapped != NULL)
	{
		if (wrapped->parser != NULL)
		{
			lxb_url_parser_memory_destroy(wrapped->parser);
			lxb_url_parser_destroy(wrapped->parser, true);
		}
		lexbor_free(wrapped);
	}
}

RING_FUNC(ring_url_parse)
{
	if (RING_API_PARACOUNT != 2 || !RING_API_ISSTRING(1) || !RING_API_ISSTRING(2))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	const lxb_char_t *url_data = (const lxb_char_t *)RING_API_GETSTRING(1);
	size_t url_len = (size_t)RING_API_GETSTRINGSIZE(1);
	const lxb_char_t *base_data = (const lxb_char_t *)RING_API_GETSTRING(2);
	size_t base_len = (size_t)RING_API_GETSTRINGSIZE(2);

	ring_url_t *wrapped = (ring_url_t *)lexbor_calloc(1, sizeof(ring_url_t));
	if (wrapped == NULL)
	{
		RING_API_ERROR("Failed to create URL parser.");
		return;
	}

	wrapped->parser = lxb_url_parser_create();
	if (wrapped->parser == NULL || lxb_url_parser_init(wrapped->parser, NULL) != LXB_STATUS_OK)
	{
		free_url(RING_API_STATE, wrapped);
		RING_API_ERROR("Failed to create URL parser.");
		return;
	}

	lxb_url_t *base_url = NULL;
	if (base_len > 0)
	{
		base_url = lxb_url_parse(wrapped->parser, NULL, base_data, base_len);
		if (base_url == NULL)
		{
			free_url(RING_API_STATE, wrapped);
			RING_API_ERROR("Failed to parse base URL.");
			return;
		}
	}

	wrapped->url = lxb_url_parse(wrapped->parser, base_url, url_data, url_len);
	if (wrapped->url == NULL)
	{
		free_url(RING_API_STATE, wrapped);
		RING_API_ERROR("Failed to parse URL.");
		return;
	}

	RING_API_RETMANAGEDCPOINTER(wrapped, RING_URL, free_url);
}

static ring_url_t *get_url(void *wrapped_ptr)
{
	return (ring_url_t *)wrapped_ptr;
}

RING_FUNC(ring_url_href)
{
	if (RING_API_PARACOUNT != 1 || !RING_API_ISCPOINTER(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	ring_url_t *wrapped = get_url(RING_API_GETCPOINTER(1, RING_URL));
	if (wrapped == NULL || wrapped->url == NULL)
	{
		RING_API_ERROR("Invalid URL pointer.");
		return;
	}

	lexbor_str_t str = {0};
	str_append_ctx_t append_ctx = {&str, 0};
	lxb_status_t status = lxb_url_serialize(wrapped->url, str_append_callback, &append_ctx, false);
	if (status != LXB_STATUS_OK)
	{
		lexbor_free(str.data);
		RING_API_ERROR("Failed to serialize URL.");
		return;
	}

	if (str.data != NULL)
	{
		RING_API_RETSTRING2((const char *)lexbor_str_data(&str), (int)lexbor_str_length(&str));
		lexbor_free(str.data);
	}
	else
	{
		RING_API_RETSTRING("");
	}
}

RING_FUNC(ring_url_scheme)
{
	if (RING_API_PARACOUNT != 1 || !RING_API_ISCPOINTER(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	ring_url_t *wrapped = get_url(RING_API_GETCPOINTER(1, RING_URL));
	if (wrapped == NULL || wrapped->url == NULL)
	{
		RING_API_ERROR("Invalid URL pointer.");
		return;
	}

	const lexbor_str_t *scheme = lxb_url_scheme(wrapped->url);
	RING_API_RETSTRING2((const char *)lexbor_str_data((lexbor_str_t *)scheme), (int)lexbor_str_length((lexbor_str_t *)scheme));
}

RING_FUNC(ring_url_username)
{
	if (RING_API_PARACOUNT != 1 || !RING_API_ISCPOINTER(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	ring_url_t *wrapped = get_url(RING_API_GETCPOINTER(1, RING_URL));
	if (wrapped == NULL || wrapped->url == NULL)
	{
		RING_API_ERROR("Invalid URL pointer.");
		return;
	}

	const lexbor_str_t *username = lxb_url_username(wrapped->url);
	RING_API_RETSTRING2((const char *)lexbor_str_data((lexbor_str_t *)username), (int)lexbor_str_length((lexbor_str_t *)username));
}

RING_FUNC(ring_url_password)
{
	if (RING_API_PARACOUNT != 1 || !RING_API_ISCPOINTER(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	ring_url_t *wrapped = get_url(RING_API_GETCPOINTER(1, RING_URL));
	if (wrapped == NULL || wrapped->url == NULL)
	{
		RING_API_ERROR("Invalid URL pointer.");
		return;
	}

	const lexbor_str_t *password = lxb_url_password(wrapped->url);
	RING_API_RETSTRING2((const char *)lexbor_str_data((lexbor_str_t *)password), (int)lexbor_str_length((lexbor_str_t *)password));
}

RING_FUNC(ring_url_hostname)
{
	if (RING_API_PARACOUNT != 1 || !RING_API_ISCPOINTER(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	ring_url_t *wrapped = get_url(RING_API_GETCPOINTER(1, RING_URL));
	if (wrapped == NULL || wrapped->url == NULL)
	{
		RING_API_ERROR("Invalid URL pointer.");
		return;
	}

	lexbor_str_t str = {0};
	str_append_ctx_t append_ctx = {&str, 0};
	lxb_status_t status = lxb_url_serialize_host(lxb_url_host(wrapped->url), str_append_callback, &append_ctx);
	if (status != LXB_STATUS_OK)
	{
		lexbor_free(str.data);
		RING_API_ERROR("Failed to serialize URL host.");
		return;
	}

	if (str.data != NULL)
	{
		RING_API_RETSTRING2((const char *)lexbor_str_data(&str), (int)lexbor_str_length(&str));
		lexbor_free(str.data);
	}
	else
	{
		RING_API_RETSTRING("");
	}
}

RING_FUNC(ring_url_port)
{
	if (RING_API_PARACOUNT != 1 || !RING_API_ISCPOINTER(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	ring_url_t *wrapped = get_url(RING_API_GETCPOINTER(1, RING_URL));
	if (wrapped == NULL || wrapped->url == NULL)
	{
		RING_API_ERROR("Invalid URL pointer.");
		return;
	}

	if (!lxb_url_has_port(wrapped->url))
	{
		return;
	}

	RING_API_RETNUMBER(lxb_url_port(wrapped->url));
}

RING_FUNC(ring_url_path)
{
	if (RING_API_PARACOUNT != 1 || !RING_API_ISCPOINTER(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	ring_url_t *wrapped = get_url(RING_API_GETCPOINTER(1, RING_URL));
	if (wrapped == NULL || wrapped->url == NULL)
	{
		RING_API_ERROR("Invalid URL pointer.");
		return;
	}

	const lexbor_str_t *path = lxb_url_path_str(wrapped->url);
	RING_API_RETSTRING2((const char *)lexbor_str_data((lexbor_str_t *)path), (int)lexbor_str_length((lexbor_str_t *)path));
}

RING_FUNC(ring_url_query)
{
	if (RING_API_PARACOUNT != 1 || !RING_API_ISCPOINTER(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	ring_url_t *wrapped = get_url(RING_API_GETCPOINTER(1, RING_URL));
	if (wrapped == NULL || wrapped->url == NULL)
	{
		RING_API_ERROR("Invalid URL pointer.");
		return;
	}

	const lexbor_str_t *query = lxb_url_query(wrapped->url);
	RING_API_RETSTRING2((const char *)lexbor_str_data((lexbor_str_t *)query), (int)lexbor_str_length((lexbor_str_t *)query));
}

RING_FUNC(ring_url_fragment)
{
	if (RING_API_PARACOUNT != 1 || !RING_API_ISCPOINTER(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	ring_url_t *wrapped = get_url(RING_API_GETCPOINTER(1, RING_URL));
	if (wrapped == NULL || wrapped->url == NULL)
	{
		RING_API_ERROR("Invalid URL pointer.");
		return;
	}

	const lexbor_str_t *fragment = lxb_url_fragment(wrapped->url);
	RING_API_RETSTRING2((const char *)lexbor_str_data((lexbor_str_t *)fragment), (int)lexbor_str_length((lexbor_str_t *)fragment));
}

typedef struct
{
	lxb_url_search_params_t *params;
	lexbor_mraw_t *mraw;
}
ring_url_search_params_t;

void free_url_search_params(void *pState, void *pWrapped)
{
	(void)pState;
	ring_url_search_params_t *wrapped = (ring_url_search_params_t *)pWrapped;

	if (wrapped != NULL)
	{
		if (wrapped->params != NULL)
		{
			lxb_url_search_params_destroy(wrapped->params);
		}
		if (wrapped->mraw != NULL)
		{
			lexbor_mraw_destroy(wrapped->mraw, true);
		}
		lexbor_free(wrapped);
	}
}

RING_FUNC(ring_url_search_params_create)
{
	if (RING_API_PARACOUNT != 1 || !RING_API_ISSTRING(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	const lxb_char_t *query = (const lxb_char_t *)RING_API_GETSTRING(1);
	size_t query_len = (size_t)RING_API_GETSTRINGSIZE(1);

	ring_url_search_params_t *wrapped = (ring_url_search_params_t *)lexbor_calloc(1, sizeof(ring_url_search_params_t));
	if (wrapped == NULL)
	{
		RING_API_ERROR("Memory allocation error.");
		return;
	}

	wrapped->mraw = lexbor_mraw_create();
	if (wrapped->mraw == NULL || lexbor_mraw_init(wrapped->mraw, 4096) != LXB_STATUS_OK)
	{
		free_url_search_params(RING_API_STATE, wrapped);
		RING_API_ERROR("Failed to create search params memory.");
		return;
	}

	wrapped->params = lxb_url_search_params_init(wrapped->mraw, query, query_len);
	if (wrapped->params == NULL)
	{
		free_url_search_params(RING_API_STATE, wrapped);
		RING_API_ERROR("Failed to create search params.");
		return;
	}

	RING_API_RETMANAGEDCPOINTER(wrapped, RING_URL_SEARCH_PARAMS, free_url_search_params);
}

static ring_url_search_params_t *get_search_params(void *wrapped_ptr)
{
	return (ring_url_search_params_t *)wrapped_ptr;
}

RING_FUNC(ring_url_search_params_get)
{
	if (RING_API_PARACOUNT != 2 || !RING_API_ISCPOINTER(1) || !RING_API_ISSTRING(2))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	ring_url_search_params_t *wrapped = get_search_params(RING_API_GETCPOINTER(1, RING_URL_SEARCH_PARAMS));
	const lxb_char_t *name = (const lxb_char_t *)RING_API_GETSTRING(2);
	size_t name_len = (size_t)RING_API_GETSTRINGSIZE(2);

	if (wrapped == NULL || wrapped->params == NULL)
	{
		RING_API_ERROR("Invalid search params pointer.");
		return;
	}

	lexbor_str_t *value = lxb_url_search_params_get(wrapped->params, name, name_len);
	if (value != NULL)
	{
		RING_API_RETSTRING2((const char *)lexbor_str_data(value), (int)lexbor_str_length(value));
	}
}

RING_FUNC(ring_url_search_params_get_all)
{
	if (RING_API_PARACOUNT != 2 || !RING_API_ISCPOINTER(1) || !RING_API_ISSTRING(2))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	ring_url_search_params_t *wrapped = get_search_params(RING_API_GETCPOINTER(1, RING_URL_SEARCH_PARAMS));
	const lxb_char_t *name = (const lxb_char_t *)RING_API_GETSTRING(2);
	size_t name_len = (size_t)RING_API_GETSTRINGSIZE(2);

	if (wrapped == NULL || wrapped->params == NULL)
	{
		RING_API_ERROR("Invalid search params pointer.");
		return;
	}

	size_t count = lxb_url_search_params_get_count(wrapped->params, name, name_len);
	List *pResultList = RING_API_NEWLIST;

	if (count > 0)
	{
		lexbor_str_t **buffer = (lexbor_str_t **)lexbor_calloc(count, sizeof(lexbor_str_t *));
		if (buffer == NULL)
		{
			RING_API_ERROR("Memory allocation error.");
			return;
		}

		size_t found = lxb_url_search_params_get_all(wrapped->params, name, name_len, buffer, count);
		for (size_t i = 0; i < found; i++)
		{
			ring_list_addstring2_gc(RING_API_STATE, pResultList, (const char *)lexbor_str_data(buffer[i]), (int)lexbor_str_length(buffer[i]));
		}

		lexbor_free(buffer);
	}

	RING_API_RETLIST(pResultList);
}

RING_FUNC(ring_url_search_params_has)
{
	if (RING_API_PARACOUNT != 2 || !RING_API_ISCPOINTER(1) || !RING_API_ISSTRING(2))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	ring_url_search_params_t *wrapped = get_search_params(RING_API_GETCPOINTER(1, RING_URL_SEARCH_PARAMS));
	const lxb_char_t *name = (const lxb_char_t *)RING_API_GETSTRING(2);
	size_t name_len = (size_t)RING_API_GETSTRINGSIZE(2);

	if (wrapped == NULL || wrapped->params == NULL)
	{
		RING_API_ERROR("Invalid search params pointer.");
		return;
	}

	RING_API_RETNUMBER(lxb_url_search_params_has(wrapped->params, name, name_len, NULL, 0));
}

RING_FUNC(ring_url_search_params_append)
{
	if (RING_API_PARACOUNT != 3 || !RING_API_ISCPOINTER(1) || !RING_API_ISSTRING(2) || !RING_API_ISSTRING(3))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	ring_url_search_params_t *wrapped = get_search_params(RING_API_GETCPOINTER(1, RING_URL_SEARCH_PARAMS));
	const lxb_char_t *name = (const lxb_char_t *)RING_API_GETSTRING(2);
	size_t name_len = (size_t)RING_API_GETSTRINGSIZE(2);
	const lxb_char_t *value = (const lxb_char_t *)RING_API_GETSTRING(3);
	size_t value_len = (size_t)RING_API_GETSTRINGSIZE(3);

	if (wrapped == NULL || wrapped->params == NULL)
	{
		RING_API_ERROR("Invalid search params pointer.");
		return;
	}

	if (lxb_url_search_params_append(wrapped->params, name, name_len, value, value_len) == NULL)
	{
		RING_API_ERROR("Failed to append search param.");
		return;
	}

	RING_API_RETNUMBER(1);
}

RING_FUNC(ring_url_search_params_set)
{
	if (RING_API_PARACOUNT != 3 || !RING_API_ISCPOINTER(1) || !RING_API_ISSTRING(2) || !RING_API_ISSTRING(3))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	ring_url_search_params_t *wrapped = get_search_params(RING_API_GETCPOINTER(1, RING_URL_SEARCH_PARAMS));
	const lxb_char_t *name = (const lxb_char_t *)RING_API_GETSTRING(2);
	size_t name_len = (size_t)RING_API_GETSTRINGSIZE(2);
	const lxb_char_t *value = (const lxb_char_t *)RING_API_GETSTRING(3);
	size_t value_len = (size_t)RING_API_GETSTRINGSIZE(3);

	if (wrapped == NULL || wrapped->params == NULL)
	{
		RING_API_ERROR("Invalid search params pointer.");
		return;
	}

	if (lxb_url_search_params_set(wrapped->params, name, name_len, value, value_len) == NULL)
	{
		RING_API_ERROR("Failed to set search param.");
		return;
	}

	RING_API_RETNUMBER(1);
}

RING_FUNC(ring_url_search_params_delete)
{
	if (RING_API_PARACOUNT != 2 || !RING_API_ISCPOINTER(1) || !RING_API_ISSTRING(2))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	ring_url_search_params_t *wrapped = get_search_params(RING_API_GETCPOINTER(1, RING_URL_SEARCH_PARAMS));
	const lxb_char_t *name = (const lxb_char_t *)RING_API_GETSTRING(2);
	size_t name_len = (size_t)RING_API_GETSTRINGSIZE(2);

	if (wrapped == NULL || wrapped->params == NULL)
	{
		RING_API_ERROR("Invalid search params pointer.");
		return;
	}

	lxb_url_search_params_delete(wrapped->params, name, name_len, NULL, 0);

	RING_API_RETNUMBER(1);
}

RING_FUNC(ring_url_search_params_sort)
{
	if (RING_API_PARACOUNT != 1 || !RING_API_ISCPOINTER(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	ring_url_search_params_t *wrapped = get_search_params(RING_API_GETCPOINTER(1, RING_URL_SEARCH_PARAMS));

	if (wrapped == NULL || wrapped->params == NULL)
	{
		RING_API_ERROR("Invalid search params pointer.");
		return;
	}

	lxb_url_search_params_sort(wrapped->params);

	RING_API_RETNUMBER(1);
}

RING_FUNC(ring_url_search_params_entries)
{
	if (RING_API_PARACOUNT != 1 || !RING_API_ISCPOINTER(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	ring_url_search_params_t *wrapped = get_search_params(RING_API_GETCPOINTER(1, RING_URL_SEARCH_PARAMS));

	if (wrapped == NULL || wrapped->params == NULL)
	{
		RING_API_ERROR("Invalid search params pointer.");
		return;
	}

	List *pResultList = RING_API_NEWLIST;

	for (lxb_url_search_entry_t *entry = wrapped->params->first; entry != NULL; entry = entry->next)
	{
		List *pEntry = ring_list_newlist_gc(RING_API_STATE, pResultList);
		ring_list_addstring2_gc(RING_API_STATE, pEntry, (const char *)lexbor_str_data(&entry->name), (int)lexbor_str_length(&entry->name));
		ring_list_addstring2_gc(RING_API_STATE, pEntry, (const char *)lexbor_str_data(&entry->value), (int)lexbor_str_length(&entry->value));
	}

	RING_API_RETLIST(pResultList);
}

RING_FUNC(ring_url_search_params_serialize)
{
	if (RING_API_PARACOUNT != 1 || !RING_API_ISCPOINTER(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	ring_url_search_params_t *wrapped = get_search_params(RING_API_GETCPOINTER(1, RING_URL_SEARCH_PARAMS));

	if (wrapped == NULL || wrapped->params == NULL)
	{
		RING_API_ERROR("Invalid search params pointer.");
		return;
	}

	lexbor_str_t str = {0};
	str_append_ctx_t append_ctx = {&str, 0};
	lxb_status_t status = lxb_url_search_params_serialize(wrapped->params, str_append_callback, &append_ctx);
	if (status != LXB_STATUS_OK)
	{
		lexbor_free(str.data);
		RING_API_ERROR("Failed to serialize search params.");
		return;
	}

	if (str.data != NULL)
	{
		RING_API_RETSTRING2((const char *)lexbor_str_data(&str), (int)lexbor_str_length(&str));
		lexbor_free(str.data);
	}
	else
	{
		RING_API_RETSTRING("");
	}
}

/* Mutation observer support:
 * A per-document observer state is kept in doc->user. Our mutation tables
 * chain to the previously installed tables (HTML default or Style) first,
 * then dispatch to a named global Ring function via the fast-call pattern.
 * Dispatch is skipped on Ring subthread VMs (lRunFromSubThread), where
 * nested VM calls from within lexbor are unsafe (verified by probing);
 * the previous tables still run, so parsing/styles are unaffected. */

#define RING_OBSERVER_MAGIC 0x4F424552u /* 'OBER' */

typedef struct
{
	uint32_t magic;
	void *pVM;
	char *func_inserted;
	char *func_removed;
	char *func_moved;
	char *func_attr;
	const lxb_dom_document_mutation_cb_t *prev_mutation;
	const lxb_dom_document_attr_mutation_cb_t *prev_attr_mutation;
}
ring_observer_t;

static char *observer_strdup(const char *str)
{
	size_t length;
	char *copy;

	if (str == NULL)
	{
		str = "";
	}

	length = strlen(str) + 1;
	copy = (char *)lexbor_malloc(length);
	if (copy != NULL)
	{
		memcpy(copy, str, length);
	}

	return copy;
}

static void observer_free_names(ring_observer_t *obs)
{
	lexbor_free(obs->func_inserted);
	lexbor_free(obs->func_removed);
	lexbor_free(obs->func_moved);
	lexbor_free(obs->func_attr);
	obs->func_inserted = NULL;
	obs->func_removed = NULL;
	obs->func_moved = NULL;
	obs->func_attr = NULL;
}

static ring_observer_t *get_observer(lxb_dom_document_t *doc)
{
	ring_observer_t *obs;

	if (doc == NULL || doc->user == NULL)
	{
		return NULL;
	}

	obs = (ring_observer_t *)doc->user;
	if (obs->magic != RING_OBSERVER_MAGIC)
	{
		return NULL;
	}

	return obs;
}

static void free_observer_of_document(lxb_html_document_t *document)
{
	ring_observer_t *obs = get_observer(&document->dom_document);

	if (obs != NULL)
	{
		observer_free_names(obs);
		lexbor_free(obs);
		document->dom_document.user = NULL;
	}
}

/* Dispatch via the fast-call pattern (loadfunc + push + call2 + fetch):
 * save the stack state, load the handler, push its arguments, run the VM
 * until the call returns, then restore the stack.
 *
 * ring_vm_loadfunc2() only searches the current file's functions map (and
 * the current class methods), so handlers defined in the user's main
 * script are not found when dispatching from inside library methods
 * (e.g. HTML.init). To find them, the VM's functions map is temporarily
 * pointed at the global map. Its hashtable is rebuilt first: it can be
 * stale because it may have been generated before the main script was
 * fully parsed. Only exported Ring APIs are used here (the VM's internal
 * func-call helpers are not exported from the Windows DLL). */

static int observer_loadfunc_global(VM *pVM, const char *cStr)
{
	List *saved_map = pVM->pFunctionsMap;
	List *global_map = pVM->pRingState->pRingFunctionsMap;
	int loaded;

	ring_list_genhashtable2_gc(pVM->pRingState, global_map);
	pVM->pFunctionsMap = global_map;
	loaded = ring_vm_loadfunc2(pVM, cStr, RING_FALSE);
	pVM->pFunctionsMap = saved_map;

	return loaded;
}

static void observer_dispatch(ring_observer_t *obs, const char *func_name, lxb_dom_node_t *node,
							  const lxb_char_t *str1, size_t str1_len,
							  const lxb_char_t *str2, size_t str2_len,
							  const lxb_char_t *str3, size_t str3_len,
							  int str_count)
{
	VM *pVM;
	RingState *pRingState;
	List *managed;
	int nSP;
	int nFuncSP;
	int nCalls;

	if (obs == NULL || func_name == NULL || func_name[0] == '\0')
	{
		return;
	}

	/* v1: dispatch element nodes only (their tag/text accessors are safe);
	 * text/comment nodes are still fully processed by the previous table. */
	if (node == NULL || node->type != LXB_DOM_NODE_TYPE_ELEMENT)
	{
		return;
	}

	pVM = (VM *)obs->pVM;
	if (pVM == NULL)
	{
		return;
	}

	pRingState = pVM->pRingState;
	if (pRingState->lRunFromSubThread)
	{
		return;
	}

	nSP = pVM->nSP;
	nFuncSP = pVM->nFuncSP;
	nCalls = RING_VM_FUNCCALLSCOUNT;

	if (!observer_loadfunc_global(pVM, func_name))
	{
		pVM->nSP = nSP;
		pVM->nFuncSP = nFuncSP;
		return;
	}

	managed = ring_vm_api_newlist(pVM);
	ring_list_addpointer_gc(pRingState, managed, node);
	ring_list_addstring_gc(pRingState, managed, RING_HTML_NODE);
	ring_list_addint_gc(pRingState, managed, RING_CPOINTERSTATUS_NOTASSIGNED);
	ring_vm_api_retlist2(pVM, managed, RING_OUTPUT_RETLISTBYREF);

	if (str_count > 0)
	{
		RING_VM_STACK_PUSHCVALUE2((const char *)(str1 != NULL ? str1 : (const lxb_char_t *)""), str1_len);
	}
	if (str_count > 1)
	{
		RING_VM_STACK_PUSHCVALUE2((const char *)(str2 != NULL ? str2 : (const lxb_char_t *)""), str2_len);
	}
	if (str_count > 2)
	{
		RING_VM_STACK_PUSHCVALUE2((const char *)(str3 != NULL ? str3 : (const lxb_char_t *)""), str3_len);
	}

	ring_vm_call2(pVM);

	while (RING_VM_FUNCCALLSCOUNT > nCalls)
	{
		ring_vm_fetch(pVM);
	}

	pVM->nSP = nSP;
	pVM->nFuncSP = nFuncSP;
}
static ring_observer_t *observer_of(lxb_dom_node_t *node)
{
	if (node == NULL || node->owner_document == NULL)
	{
		return NULL;
	}

	return get_observer(node->owner_document);
}

static lxb_status_t observer_inserted(lxb_dom_node_t *node)
{
	ring_observer_t *obs = observer_of(node);
	lxb_status_t status = LXB_STATUS_OK;

	if (obs != NULL && obs->prev_mutation != NULL && obs->prev_mutation->inserted != NULL)
	{
		status = obs->prev_mutation->inserted(node);
	}

	if (obs != NULL && status == LXB_STATUS_OK)
	{
		observer_dispatch(obs, obs->func_inserted, node, NULL, 0, NULL, 0, NULL, 0, 0);
	}

	return status;
}

static lxb_status_t observer_removed(lxb_dom_node_t *node, lxb_dom_node_t *old_parent)
{
	ring_observer_t *obs = observer_of(node);
	lxb_status_t status = LXB_STATUS_OK;

	if (obs != NULL && obs->prev_mutation != NULL && obs->prev_mutation->removed != NULL)
	{
		status = obs->prev_mutation->removed(node, old_parent);
	}

	if (obs != NULL && status == LXB_STATUS_OK)
	{
		observer_dispatch(obs, obs->func_removed, node, NULL, 0, NULL, 0, NULL, 0, 0);
	}

	return status;
}

static lxb_status_t observer_moved(lxb_dom_node_t *node, lxb_dom_node_t *old_parent)
{
	ring_observer_t *obs = observer_of(node);
	lxb_status_t status = LXB_STATUS_OK;

	if (obs != NULL && obs->prev_mutation != NULL && obs->prev_mutation->moved != NULL)
	{
		status = obs->prev_mutation->moved(node, old_parent);
	}

	if (obs != NULL && status == LXB_STATUS_OK)
	{
		observer_dispatch(obs, obs->func_moved, node, NULL, 0, NULL, 0, NULL, 0, 0);
	}

	return status;
}

static lxb_status_t observer_destroy(lxb_dom_node_t *node)
{
	ring_observer_t *obs = observer_of(node);

	if (obs != NULL && obs->prev_mutation != NULL && obs->prev_mutation->destroy != NULL)
	{
		return obs->prev_mutation->destroy(node);
	}

	return LXB_STATUS_OK;
}

static lxb_status_t observer_children_changed(lxb_dom_node_t *parent)
{
	ring_observer_t *obs = observer_of(parent);

	if (obs != NULL && obs->prev_mutation != NULL && obs->prev_mutation->children_changed != NULL)
	{
		return obs->prev_mutation->children_changed(parent);
	}

	return LXB_STATUS_OK;
}

static lxb_status_t observer_connected(lxb_dom_node_t *node)
{
	ring_observer_t *obs = observer_of(node);

	if (obs != NULL && obs->prev_mutation != NULL && obs->prev_mutation->connected != NULL)
	{
		return obs->prev_mutation->connected(node);
	}

	return LXB_STATUS_OK;
}

static lxb_status_t observer_attr_dispatch(ring_observer_t *obs, lxb_dom_element_t *element,
										   uintptr_t local_name, const lxb_char_t *old_value, size_t old_len,
										   const lxb_char_t *value, size_t value_len)
{
	lxb_dom_attr_t *attr;
	const lxb_char_t *name = (const lxb_char_t *)"";
	size_t name_len = 0;

	if (element == NULL)
	{
		return LXB_STATUS_OK;
	}

	attr = lxb_dom_element_attr_by_id(element, (lxb_dom_attr_id_t)local_name);
	if (attr != NULL)
	{
		name = lxb_dom_attr_local_name(attr, &name_len);
		if (name == NULL)
		{
			name = (const lxb_char_t *)"";
			name_len = 0;
		}
	}

	observer_dispatch(obs, obs->func_attr, &element->node, name, name_len, old_value, old_len, value, value_len, 3);

	return LXB_STATUS_OK;
}

static lxb_status_t observer_attr_change(lxb_dom_element_t *element, uintptr_t local_name, const lxb_char_t *old_value, size_t old_len, const lxb_char_t *value, size_t value_len, lxb_ns_id_t ns)
{
	ring_observer_t *obs = observer_of(&element->node);
	lxb_status_t status = LXB_STATUS_OK;
	(void)ns;

	if (obs != NULL && obs->prev_attr_mutation != NULL && obs->prev_attr_mutation->change != NULL)
	{
		status = obs->prev_attr_mutation->change(element, local_name, old_value, old_len, value, value_len, ns);
	}

	if (obs != NULL && status == LXB_STATUS_OK)
	{
		status = observer_attr_dispatch(obs, element, local_name, old_value, old_len, value, value_len);
	}

	return status;
}

static lxb_status_t observer_attr_append(lxb_dom_element_t *element, uintptr_t local_name, const lxb_char_t *old_value, size_t old_len, const lxb_char_t *value, size_t value_len, lxb_ns_id_t ns)
{
	ring_observer_t *obs = observer_of(&element->node);
	lxb_status_t status = LXB_STATUS_OK;

	if (obs != NULL && obs->prev_attr_mutation != NULL && obs->prev_attr_mutation->append != NULL)
	{
		status = obs->prev_attr_mutation->append(element, local_name, old_value, old_len, value, value_len, ns);
	}

	if (obs != NULL && status == LXB_STATUS_OK)
	{
		status = observer_attr_dispatch(obs, element, local_name, old_value, old_len, value, value_len);
	}

	return status;
}

static lxb_status_t observer_attr_remove(lxb_dom_element_t *element, uintptr_t local_name, const lxb_char_t *old_value, size_t old_len, const lxb_char_t *value, size_t value_len, lxb_ns_id_t ns)
{
	ring_observer_t *obs = observer_of(&element->node);
	lxb_status_t status = LXB_STATUS_OK;

	if (obs != NULL && obs->prev_attr_mutation != NULL && obs->prev_attr_mutation->remove != NULL)
	{
		status = obs->prev_attr_mutation->remove(element, local_name, old_value, old_len, value, value_len, ns);
	}

	if (obs != NULL && status == LXB_STATUS_OK)
	{
		status = observer_attr_dispatch(obs, element, local_name, old_value, old_len, value, value_len);
	}

	return status;
}

static lxb_status_t observer_attr_replace(lxb_dom_element_t *element, uintptr_t local_name, const lxb_char_t *old_value, size_t old_len, const lxb_char_t *value, size_t value_len, lxb_ns_id_t ns)
{
	ring_observer_t *obs = observer_of(&element->node);
	lxb_status_t status = LXB_STATUS_OK;

	if (obs != NULL && obs->prev_attr_mutation != NULL && obs->prev_attr_mutation->replace != NULL)
	{
		status = obs->prev_attr_mutation->replace(element, local_name, old_value, old_len, value, value_len, ns);
	}

	if (obs != NULL && status == LXB_STATUS_OK)
	{
		status = observer_attr_dispatch(obs, element, local_name, old_value, old_len, value, value_len);
	}

	return status;
}

static const lxb_dom_document_mutation_cb_t ring_observer_mutation_table = {
	.inserted = observer_inserted,
	.removed = observer_removed,
	.moved = observer_moved,
	.destroy = observer_destroy,
	.children_changed = observer_children_changed,
	.connected = observer_connected
};

static const lxb_dom_document_attr_mutation_cb_t ring_observer_attr_mutation_table = {
	.change = observer_attr_change,
	.append = observer_attr_append,
	.remove = observer_attr_remove,
	.replace = observer_attr_replace
};

static bool install_observer(lxb_html_document_t *document, void *pVM, const char *names[4])
{
	ring_observer_t *obs = get_observer(&document->dom_document);

	if (obs == NULL)
	{
		obs = (ring_observer_t *)lexbor_calloc(1, sizeof(ring_observer_t));
		if (obs == NULL)
		{
			return false;
		}
		obs->magic = RING_OBSERVER_MAGIC;
		document->dom_document.user = obs;
	}

	obs->pVM = pVM;
	observer_free_names(obs);
	obs->func_inserted = observer_strdup(names[0]);
	obs->func_removed = observer_strdup(names[1]);
	obs->func_moved = observer_strdup(names[2]);
	obs->func_attr = observer_strdup(names[3]);

	if (document->dom_document.mutation != &ring_observer_mutation_table)
	{
		obs->prev_mutation = document->dom_document.mutation;
	}
	if (document->dom_document.attr_mutation != &ring_observer_attr_mutation_table)
	{
		obs->prev_attr_mutation = document->dom_document.attr_mutation;
	}

	document->dom_document.mutation = &ring_observer_mutation_table;
	document->dom_document.attr_mutation = &ring_observer_attr_mutation_table;

	return true;
}

static void observer_reinstall_if_present(lxb_html_document_t *document)
{
	ring_observer_t *obs = get_observer(&document->dom_document);

	if (obs == NULL)
	{
		return;
	}

	if (document->dom_document.mutation != &ring_observer_mutation_table)
	{
		obs->prev_mutation = document->dom_document.mutation;
	}
	if (document->dom_document.attr_mutation != &ring_observer_attr_mutation_table)
	{
		obs->prev_attr_mutation = document->dom_document.attr_mutation;
	}

	document->dom_document.mutation = &ring_observer_mutation_table;
	document->dom_document.attr_mutation = &ring_observer_attr_mutation_table;
}

static void remove_observer(lxb_html_document_t *document)
{
	ring_observer_t *obs = get_observer(&document->dom_document);

	if (obs == NULL)
	{
		return;
	}

	if (document->dom_document.mutation == &ring_observer_mutation_table)
	{
		document->dom_document.mutation = obs->prev_mutation;
	}
	if (document->dom_document.attr_mutation == &ring_observer_attr_mutation_table)
	{
		document->dom_document.attr_mutation = obs->prev_attr_mutation;
	}

	document->dom_document.user = NULL;
	observer_free_names(obs);
	lexbor_free(obs);
}

static bool read_observer_names(void *pPointer, int nPara, const char *names[4])
{
	List *pList;
	int i;

	names[0] = "";
	names[1] = "";
	names[2] = "";
	names[3] = "";

	if (!RING_API_ISLIST(nPara))
	{
		/* NULL (or absent) means: no observer */
		return false;
	}

	pList = RING_API_GETLIST(nPara);

	for (i = 0; i < 4; i++)
	{
		if (ring_list_getsize(pList) > i)
		{
			names[i] = (const char *)ring_list_getstring(pList, i + 1);
		}
	}

	return true;
}

RING_FUNC(ring_html_doc_observe)
{
	if (RING_API_PARACOUNT != 5 || !RING_API_ISCPOINTER(1) || !RING_API_ISSTRING(2) || !RING_API_ISSTRING(3) ||
		!RING_API_ISSTRING(4) || !RING_API_ISSTRING(5))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	lxb_html_document_t *document = (lxb_html_document_t *)RING_API_GETCPOINTER(1, RING_HTML_DOC);
	const char *names[4];

	names[0] = RING_API_GETSTRING(2);
	names[1] = RING_API_GETSTRING(3);
	names[2] = RING_API_GETSTRING(4);
	names[3] = RING_API_GETSTRING(5);

	if (document == NULL || !install_observer(document, (void *)pPointer, names))
	{
		RING_API_ERROR("Failed to enable mutation observer.");
		return;
	}

	RING_API_RETNUMBER(1);
}

RING_FUNC(ring_html_doc_disable_observer)
{
	if (RING_API_PARACOUNT != 1 || !RING_API_ISCPOINTER(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	lxb_html_document_t *document = (lxb_html_document_t *)RING_API_GETCPOINTER(1, RING_HTML_DOC);

	if (document == NULL)
	{
		RING_API_ERROR("Invalid document pointer.");
		return;
	}

	remove_observer(document);

	RING_API_RETNUMBER(1);
}

RING_FUNC(ring_html_doc_observer_enabled)
{
	if (RING_API_PARACOUNT != 1 || !RING_API_ISCPOINTER(1))
	{
		RING_API_ERROR(RING_API_BADPARATYPE);
		return;
	}

	lxb_html_document_t *document = (lxb_html_document_t *)RING_API_GETCPOINTER(1, RING_HTML_DOC);

	RING_API_RETNUMBER(document != NULL && get_observer(&document->dom_document) != NULL);
}

RING_LIBINIT
{
	RING_API_REGISTER("html_parse", ring_html_parse);
	RING_API_REGISTER("html_get_body", ring_html_get_body);
	RING_API_REGISTER("html_find", ring_html_find);
	RING_API_REGISTER("html_find_attr", ring_html_find_attr);
	RING_API_REGISTER("html_node_text", ring_html_node_text);
	RING_API_REGISTER("html_node_html", ring_html_node_html);
	RING_API_REGISTER("html_node_tag", ring_html_node_tag);
	RING_API_REGISTER("html_node_attr", ring_html_node_attr);

	RING_API_REGISTER("html_node_parent", ring_html_node_parent);
	RING_API_REGISTER("html_node_next_sibling", ring_html_node_next_sibling);
	RING_API_REGISTER("html_node_prev_sibling", ring_html_node_prev_sibling);
	RING_API_REGISTER("html_node_children", ring_html_node_children);
	RING_API_REGISTER("html_node_has_attr", ring_html_node_has_attr);

	RING_API_REGISTER("html_create_element", ring_html_create_element);
	RING_API_REGISTER("html_create_text_node", ring_html_create_text_node);
	RING_API_REGISTER("html_node_append_child", ring_html_node_append_child);
	RING_API_REGISTER("html_node_insert_before", ring_html_node_insert_before);
	RING_API_REGISTER("html_node_insert_after", ring_html_node_insert_after);
	RING_API_REGISTER("html_node_remove", ring_html_node_remove);

	RING_API_REGISTER("html_node_set_attr", ring_html_node_set_attr);
	RING_API_REGISTER("html_node_remove_attr", ring_html_node_remove_attr);
	RING_API_REGISTER("html_node_get_all_attrs", ring_html_node_get_all_attrs);

	RING_API_REGISTER("html_node_set_inner_text", ring_html_node_set_inner_text);
	RING_API_REGISTER("html_node_set_inner_html", ring_html_node_set_inner_html);

	RING_API_REGISTER("html_get_root", ring_html_get_root);
	RING_API_REGISTER("html_get_head", ring_html_get_head);

	RING_API_REGISTER("html_node_first_child", ring_html_node_first_child);
	RING_API_REGISTER("html_node_last_child", ring_html_node_last_child);

	RING_API_REGISTER("html_node_inner_html", ring_html_node_inner_html);

	RING_API_REGISTER("html_by_id", ring_html_by_id);
	RING_API_REGISTER("html_elements_by_tag_name", ring_html_elements_by_tag_name);
	RING_API_REGISTER("html_elements_by_class_name", ring_html_elements_by_class_name);
	RING_API_REGISTER("html_node_matches", ring_html_node_matches);
	RING_API_REGISTER("html_node_clone", ring_html_node_clone);
	RING_API_REGISTER("html_node_replace_child", ring_html_node_replace_child);
	RING_API_REGISTER("html_node_child_nodes", ring_html_node_child_nodes);
	RING_API_REGISTER("html_node_type", ring_html_node_type);
	RING_API_REGISTER("html_node_name", ring_html_node_name);
	RING_API_REGISTER("html_create_comment", ring_html_create_comment);
	RING_API_REGISTER("html_create_document_fragment", ring_html_create_document_fragment);

	RING_API_REGISTER("html_parse_bytes", ring_html_parse_bytes);
	RING_API_REGISTER("html_detect_encoding", ring_html_detect_encoding);
	RING_API_REGISTER("html_parse_fragment", ring_html_parse_fragment);
	RING_API_REGISTER("html_node_serialize_ext", ring_html_node_serialize_ext);
	RING_API_REGISTER("html_parser_create", ring_html_parser_create);
	RING_API_REGISTER("html_parser_feed", ring_html_parser_feed);
	RING_API_REGISTER("html_parser_finish", ring_html_parser_finish);

	RING_API_REGISTER("html_doc_enable_styles", ring_html_doc_enable_styles);
	RING_API_REGISTER("html_doc_styles_enabled", ring_html_doc_styles_enabled);
	RING_API_REGISTER("html_node_style_by_name", ring_html_node_style_by_name);
	RING_API_REGISTER("html_node_style_set", ring_html_node_style_set);
	RING_API_REGISTER("html_node_style_parse", ring_html_node_style_parse);
	RING_API_REGISTER("html_node_style_remove", ring_html_node_style_remove);
	RING_API_REGISTER("html_node_style_serialize", ring_html_node_style_serialize);

	RING_API_REGISTER("url_parse", ring_url_parse);
	RING_API_REGISTER("url_href", ring_url_href);
	RING_API_REGISTER("url_scheme", ring_url_scheme);
	RING_API_REGISTER("url_username", ring_url_username);
	RING_API_REGISTER("url_password", ring_url_password);
	RING_API_REGISTER("url_hostname", ring_url_hostname);
	RING_API_REGISTER("url_port", ring_url_port);
	RING_API_REGISTER("url_path", ring_url_path);
	RING_API_REGISTER("url_query", ring_url_query);
	RING_API_REGISTER("url_fragment", ring_url_fragment);

	RING_API_REGISTER("url_search_params_create", ring_url_search_params_create);
	RING_API_REGISTER("url_search_params_get", ring_url_search_params_get);
	RING_API_REGISTER("url_search_params_get_all", ring_url_search_params_get_all);
	RING_API_REGISTER("url_search_params_has", ring_url_search_params_has);
	RING_API_REGISTER("url_search_params_append", ring_url_search_params_append);
	RING_API_REGISTER("url_search_params_set", ring_url_search_params_set);
	RING_API_REGISTER("url_search_params_delete", ring_url_search_params_delete);
	RING_API_REGISTER("url_search_params_sort", ring_url_search_params_sort);
	RING_API_REGISTER("url_search_params_entries", ring_url_search_params_entries);
	RING_API_REGISTER("url_search_params_serialize", ring_url_search_params_serialize);

	RING_API_REGISTER("html_doc_observe", ring_html_doc_observe);
	RING_API_REGISTER("html_doc_disable_observer", ring_html_doc_disable_observer);
	RING_API_REGISTER("html_doc_observer_enabled", ring_html_doc_observer_enabled);
}