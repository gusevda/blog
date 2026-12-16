#!/bin/sh
# Black-box tests for scripts/lint-post.sh: fixture posts in, rule names, line numbers and
# exit code out. Run from anywhere: scripts/tests/run.sh. Not run in CI.
#
# Fixtures live here, outside content/, so Hugo never builds them. Token-shaped secrets are
# generated at run time into a temp dir instead of being committed, so the public repo
# holds no strings that look like real credentials.

set -u

here=$(cd "$(dirname "$0")" && pwd)
lint="$here/../lint-post.sh"
fx="$here/fixtures"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/lint-post-tests.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

pass=0
fail=0

# check <name> <post> <expected exit> [<line>:<rule> ...]
check() {
	name=$1 post=$2 want_status=$3
	shift 3
	got=$("$lint" "$post" 2>&1)
	status=$?
	# "<file>:<line>: <rule>[: detail]" -> "<line>:<rule>"
	got_pairs=$(printf '%s\n' "$got" | sed -n 's/^.*:\([0-9][0-9]*\): \([a-z-]*\).*$/\1:\2/p' | sort)
	want_pairs=$(for p in "$@"; do printf '%s\n' "$p"; done | sed '/^$/d' | sort)
	if [ "$status" -eq "$want_status" ] && [ "$got_pairs" = "$want_pairs" ]; then
		pass=$((pass + 1))
		echo "ok    $name"
	else
		fail=$((fail + 1))
		echo "FAIL  $name"
		echo "  exit: want $want_status, got $status"
		echo "  want: $(printf '%s ' $want_pairs)"
		echo "  got:  $(printf '%s ' $got_pairs)"
		printf '%s\n' "$got" | sed 's/^/  | /'
	fi
}

check clean "$fx/clean.md" 0
check must-not-fire "$fx/must-not-fire.md" 0
check em-dash "$fx/em-dash.md" 1 9:em-dash 11:em-dash
check banned-word "$fx/banned-word.md" 1 \
	9:banned-word 10:banned-word 10:banned-word 11:banned-word 12:banned-word
check exclamation "$fx/exclamation.md" 1 9:exclamation 11:exclamation
check todo-author "$fx/todo-author.md" 1 4:todo-author 9:todo-author 12:todo-author
check fence-no-lang "$fx/fence-no-lang.md" 1 9:fence-no-lang 17:fence-no-lang
check secret-in-fence "$fx/secret-in-fence.md" 1 \
	12:secret 13:secret 17:secret 21:secret

# Token prefixes, assembled at run time, each inside a code fence (lines 4 to 8).
rep() { printf "%${2}s" '' | tr ' ' "$1"; }
{
	printf '%s\n' 'Tokens:' '' '```sh'
	printf 'export GH=%s\n' "ghp_$(rep a 36)"
	printf 'export AWS=%s\n' "AKIA$(rep Q 16)"
	printf 'export SLACK=%s\n' "xoxb-$(rep 1 12)-$(rep b 12)"
	printf 'export OPENAI=%s\n' "sk-proj-$(rep c 24)"
	printf 'export ANTHROPIC=%s\n' "sk-ant-api03-$(rep d 24)"
	printf '%s\n' '```'
} > "$tmp/tokens.md"
check token-prefixes-in-fence "$tmp/tokens.md" 1 \
	4:secret 5:secret 6:secret 7:secret 8:secret

# A bundle directory resolves to its index.md.
mkdir -p "$tmp/bundle"
cp "$fx/em-dash.md" "$tmp/bundle/index.md"
check bundle-dir "$tmp/bundle" 1 9:em-dash 11:em-dash

# Usage errors.
check no-such-file "$tmp/missing.md" 2

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
