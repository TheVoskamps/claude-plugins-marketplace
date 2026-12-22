# json-document.jq -- run with -n and --rawfile text <file>: print the text
# unchanged when it is exactly one JSON document as RFC 8259 defines it, and
# fail otherwise.
#
# jq's own parser is strict about structure -- brackets, commas, colons,
# string keys -- but lenient about tokens: it reads nan, NaN, Infinity, a
# number with a leading zero or plus sign, and a leading byte order mark.
# So the pattern settles the tokens, requiring the text to be
# whitespace and the tokens RFC 8259 allows and nothing else, and fromjson
# settles the structure and that there is exactly one document. A number,
# true, false or null must be followed by whitespace, a structural
# character, a quote or the end, so each one is the whole run of characters
# jq reads as a single literal. --rawfile replaces a byte sequence that is
# not UTF-8, which the caller detects by comparing this output with the
# file.

def string: "\"(?>[^\"\\\\\\x00-\\x1f]++|\\\\(?>[\"\\\\/bfnrt]|u[0-9A-Fa-f]{4}))*+\"";
def number: "-?(?>0|[1-9][0-9]*+)(?>\\.[0-9]++)?+(?>[eE][-+]?+[0-9]++)?+";
def literal: "(?>" + number + "|true|false|null)(?=[\\t\\n\\r \\[\\]{}:,\"]|\\z)";
def tokens: "\\A(?>[\\t\\n\\r ]++|" + string + "|" + literal + "|[\\[\\]{}:,])*+\\z";

if ($text | test(tokens)) and ($text | try (fromjson | true) catch false) then $text
else error("not one JSON document") end
