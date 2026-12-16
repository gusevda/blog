# AGENTS.md

Hugo blog on the PaperMod theme. See README.md for the full guide.

How posts read (voice, banned patterns, shape, accuracy, confidentiality) lives in
[STYLE.md](STYLE.md). Drafting or editing a post with an agent goes through the `write-post`
skill ([.agents/skills/write-post/SKILL.md](.agents/skills/write-post/SKILL.md)).

## Posts

- One folder per post: `content/posts/<slug>/index.md`, images beside it. The folder name is
  the URL slug (`/posts/<slug>/`); don't rename a published post's folder.
- Create with `hugo new content posts/<slug>/index.md`.
- Required front matter on every post: `title`, `date`, `description` (one sentence),
  `tags`, `draft`.
- Tags are lowercase kebab-case (`frontend`, `backstage`, `agents`). Reuse existing tags
  (`ls public/tags/` after a build, or grep `content/`) before inventing new ones. No
  categories.
- New posts start as `draft: true`. Only the author sets `draft: false`.
- The repo is public: drafts are readable on GitHub. Strip EXIF metadata from photos.

## Rules

- Never edit anything under `themes/PaperMod/` (a pinned git submodule). Customize through
  `hugo.toml` and override files in `layouts/` or `assets/css/extended/`.
- The Hugo version is pinned once, as `HUGO_VERSION` in `.github/workflows/pages.yml`.

## Check your work

- `hugo server -D`: live preview with drafts at http://localhost:1313
- `hugo --panicOnWarning`: the CI check; it must pass with no warnings.
