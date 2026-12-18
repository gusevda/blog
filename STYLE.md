# Style guide

How posts on this blog read. It's for anyone writing one: me by hand, or an agent working
through the [`write-post` skill](.agents/skills/write-post/SKILL.md). Every rule about how a
post reads lives here and only here. The mechanics (page bundles, front matter fields, tags,
drafts) live in [AGENTS.md](AGENTS.md) and [README.md](README.md).

When a draft doesn't sound right, the fix is a new or sharper rule in this file, so the next
draft doesn't repeat the miss.

The mechanical rules (em dashes, banned words, exclamation marks, leftover author TODOs,
untagged code fences, secret patterns) are also checked by the post linter:

```sh
scripts/lint-post.sh content/posts/<slug>/index.md
```

It runs locally only, never in CI.

## Reader

Mid and senior engineers. Assume competence: skip the basics, don't explain what the reader
uses every day, and link out for background instead of retelling it.

## Voice

- **First person singular.** Write "I". Use "we" only for a real team that did the work.
- **Direct and opinionated.** Say what you'd do and why. Name the trade-off. Never write "it
  depends" without saying on what.
- **Plain and concrete.** Real names, numbers and error messages, as long as they're public
  and not confidential (see [Confidentiality](#confidentiality)). A specific example beats a
  general statement.
- **Dry, sparing humor.** Nothing forced, no memes.
- **Plain about uncertainty and mistakes.** "I got this wrong" and "I haven't tried this on
  Windows" are fine sentences.

## Banned patterns

- **Em dashes, banned outright.** Use a comma, a colon, parentheses or a new sentence.
- **Throat-clearing openers**: "In today's fast-paced world", "Have you ever wondered",
  "Let's dive in", and anything else that delays the point.
- **Hype and filler words**: delve, leverage, robust, seamless, game-changer, unlock,
  elevate, crucial, landscape, journey, tapestry. The post linter mirrors this list in
  `scripts/lint-post.sh`; change both together.
- **"It's not X, it's Y" constructions.** State what it is.
- **Triplet rhetoric**: three parallel phrases for rhythm when there aren't three real
  things to say.
- **Recap conclusions**: "In conclusion", "In summary", or a closing paragraph that restates
  the post.
- **Emoji.**
- **Exclamation marks in prose.** Code is exempt.
- **Rhetorical questions as transitions**, such as "So what does this mean?"
- **Bullet lists standing in for argument.** Lists suit steps, options and inventories.
  Reasoning goes in paragraphs.

## Post shape

- **Open with the point.** The problem or the result goes in the first 2 or 3 sentences.
- **Length follows content.** Anything over about 2,500 words is a candidate for splitting
  into two posts.
- **Headings** are sentence case, `##` and `###` only, and only when the post is long enough
  to need them.
- **Code**: every code fence has a language tag (`text` for plain output). Snippets are
  minimal and come from real code, trimmed with an ellipsis comment such as `// ...`.
- **Snippets use no unexplained names.** Don't leave an identifier the reader can't resolve,
  such as a made-up helper that only shows where something goes. Drop it and say the
  placement in a comment or the prose, or define it.
- **The same snippet in several languages goes in tabs**, with the `tabs` and `tab`
  shortcodes (`layouts/_shortcodes/`): `{{< tabs >}}`, then `{{< tab "Python" >}}` with a
  fenced block and `{{< /tab >}}` for each language, then `{{< /tabs >}}`. First tab is
  selected, up to 6 tabs.
- **Links to code in someone's repo point at a tag or commit**, not a branch, so they don't
  drift. A link to a repo's root or its docs can stay unpinned. External links open in a new
  tab automatically (`layouts/_markup/render-link.html`); write them as plain Markdown links.
- **End when the point is made.** An optional "what I'd do differently" or further-reading
  note is fine. A recap is not.

## English

- US spelling.
- Oxford comma.
- Sentence case for titles and headings.
- Contractions are fine.
- Numerals for technical quantities: 3 replicas, 2 GB, 500 ms.

## Titles and descriptions

- **Titles are concrete** and say what the reader gets. No clickbait, no question titles,
  no "X: a deep dive".
- **The description is one plain sentence** stating the takeaway. It shows up in listings,
  the meta description and link previews. Never start it with "In this post I".

## Accuracy

- Never invent anecdotes, numbers, benchmarks, quotes, company names or experiences.
- Mark every gap with a visible `TODO(author): ...` saying what's missing, for example
  `TODO(author): p95 latency before and after the change`.
- Technical claims (APIs, flags, versions, behavior) are checked against docs or source
  before they're stated. Versions never come from memory.
- Code snippets come from real code or are checked to work.
- Where a diagram or screenshot would help, leave `TODO(author): diagram of ...`. Images get
  real alt text that describes them.
- A post containing any `TODO(author)` is not ready for `draft: false`.

## Confidentiality

The repo is public, and drafts are readable on GitHub as soon as they're pushed. Never carry
any of these from source material into a post:

- secrets, credentials, tokens or keys;
- internal hostnames, URLs or IP addresses;
- private repo names;
- customer names;
- employer-confidential details.

Replace each with a neutral placeholder (`example.internal`, `the billing service`, `a large
customer`) followed by `TODO(author): confirm OK to publish ...` naming what was removed, so
the author decides. "Real names and error messages" in [Voice](#voice) means public,
non-confidential ones.

## Voice samples

Approved passages from published posts, kept as examples of how this blog sounds. As they
accumulate, they should carry more weight than the adjectives above.

This section is filled by hand by the author. Only real, published text qualifies, quoted
with a link to its post. Agents never edit it; they may suggest candidates from a published
post when asked.

_None yet._
