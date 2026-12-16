#!/bin/sh
# lint-post.sh: check a blog post against the mechanical rules of the style guide.
#
# Usage: scripts/lint-post.sh <post.md | post-bundle-dir> [...]
#
# Prints one finding per line as "<file>:<line>: <rule>[: <detail>]" and exits 1 if there
# is any finding, 0 if there is none, 2 on a usage error.
#
# Rules:
#   em-dash        an em dash (U+2014) in prose
#   banned-word    a banned word in prose (whole word, case-insensitive)
#   exclamation    an exclamation mark in prose
#   todo-author    a TODO(author) marker, anywhere (left for the author to fill)
#   fence-no-lang  a code fence opened without a language tag
#   secret         a token prefix, private key header or RFC 1918 IP, anywhere
#
# "Prose" skips front matter, fenced code blocks and inline code spans, plus the "!" of
# Markdown image syntax and of HTML comments.
#
# The banned-word list mirrors STYLE.md ("Banned patterns"), which is the source of truth:
# update both together. Not run in CI.
#
# Portable across macOS (BSD) and GNU userlands: POSIX sh, awk and grep -E only.

set -u

BANNED_WORDS='delve leverage robust seamless game-changer unlock elevate crucial landscape journey tapestry'

# Byte-wise matching everywhere; character classes below are ASCII.
LC_ALL=C
export LC_ALL

EM_DASH=$(printf '\342\200\224')

# Secret patterns: "<name> <extended regex>", one per line. Each needs a non-word
# character (or line start) before it so it doesn't match inside a longer token.
B='(^|[^A-Za-z0-9_])'
SECRET_PATTERNS="github-token ${B}(ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{36}
github-token ${B}github_pat_[A-Za-z0-9_]{22,}
aws-access-key ${B}(AKIA|ASIA)[0-9A-Z]{16}([^0-9A-Z]|\$)
slack-token ${B}xox[abposr]-[A-Za-z0-9-]{10,}
slack-token ${B}xapp-[0-9]-[A-Za-z0-9-]{10,}
openai-key ${B}sk-(proj|svcacct|admin)-[A-Za-z0-9_-]{20,}
openai-key ${B}sk-[A-Za-z0-9]{32,}
anthropic-key ${B}sk-ant-[A-Za-z0-9_-]{20,}
private-key -----BEGIN [A-Z0-9 ]*PRIVATE KEY-----
private-ip (^|[^0-9.])10\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}([^0-9]|\$)
private-ip (^|[^0-9.])172\.(1[6-9]|2[0-9]|3[01])\.[0-9]{1,3}\.[0-9]{1,3}([^0-9]|\$)
private-ip (^|[^0-9.])192\.168\.[0-9]{1,3}\.[0-9]{1,3}([^0-9]|\$)"

lint_text() {
	awk -v file="$1" -v words="$BANNED_WORDS" -v emdash="$EM_DASH" '
	function report(rule, detail) {
		if (detail != "") print file ":" NR ": " rule ": " detail
		else print file ":" NR ": " rule
	}
	function isword(c) { return c ~ /[a-z0-9_-]/ }
	BEGIN { nwords = split(words, banned, " "); fm = ""; infence = 0 }

	{ line = $0; sub(/\r$/, "", line) }

	index(line, "TODO(author)") { report("todo-author", "") }

	# Front matter: YAML (---) or TOML (+++) opening on line 1.
	NR == 1 && (line == "---" || line == "+++") { fm = line; next }
	fm != "" { if (line == fm) fm = ""; next }

	# Code fences: up to 3 spaces of indent, then 3+ backticks or tildes.
	{
		l = line; sub(/^ ? ? ?/, "", l)
		c = substr(l, 1, 3)
		if (c == "```" || c == "~~~") {
			ch = substr(l, 1, 1); n = 0
			while (substr(l, n + 1, 1) == ch) n++
			rest = substr(l, n + 1); gsub(/[ \t]/, "", rest)
			if (!infence) {
				infence = 1; fch = ch; flen = n
				if (rest == "") report("fence-no-lang", "")
				next
			}
			if (ch == fch && n >= flen && rest == "") { infence = 0; next }
		}
		if (infence) next
	}

	# Prose rules.
	{
		p = line
		gsub(/`[^`]*`/, "", p)     # inline code spans
		gsub(/!\[/, "[", p)        # image syntax ![alt](file)
		gsub(/<!--/, "", p)        # HTML comment opener

		if (index(p, emdash)) report("em-dash", "")
		if (index(p, "!")) report("exclamation", "")

		lower = tolower(p)
		for (i = 1; i <= nwords; i++) {
			w = banned[i]; start = 1
			while ((k = index(substr(lower, start), w)) > 0) {
				pos = start + k - 1
				before = pos > 1 ? substr(lower, pos - 1, 1) : ""
				after = substr(lower, pos + length(w), 1)
				if (!isword(before) && !isword(after)) { report("banned-word", w); break }
				start = pos + length(w)
			}
		}
	}
	' "$1"
}

lint_secrets() {
	printf '%s\n' "$SECRET_PATTERNS" | while read -r name re; do
		grep -nE -e "$re" "$1" | while IFS=: read -r n _; do
			printf '%s:%s: secret: %s\n' "$1" "$n" "$name"
		done
	done
}

if [ "$#" -eq 0 ]; then
	echo "usage: $0 <post.md | post-bundle-dir> [...]" >&2
	exit 2
fi

status=0
for arg in "$@"; do
	f=$arg
	[ -d "$f" ] && f="${f%/}/index.md"
	if [ ! -f "$f" ]; then
		echo "$0: no such post: $arg" >&2
		exit 2
	fi
	out=$({ lint_text "$f"; lint_secrets "$f"; } | sort -t: -k2,2n -k3 | uniq)
	if [ -n "$out" ]; then
		printf '%s\n' "$out"
		status=1
	fi
done
exit "$status"
