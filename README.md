# blog.gusevda.com

Source of [blog.gusevda.com](https://blog.gusevda.com), Dmitry Gusev's engineering blog:
frontend, Backstage, agent development and whatever comes next.

Built with [Hugo](https://gohugo.io) on the [PaperMod](https://github.com/adityatelange/hugo-PaperMod)
theme and deployed to GitHub Pages by GitHub Actions.

## Local setup

```sh
brew install hugo          # the standard edition; there is no "extended" edition any more
git clone --recurse-submodules git@github.com:gusevda/blog.git
cd blog
```

Already cloned without submodules? Run `git submodule update --init`.

**Hugo version:** CI builds with **Hugo v0.172.3**, pinned as `HUGO_VERSION` in
[`.github/workflows/pages.yml`](.github/workflows/pages.yml). That pin is the single source of
truth. If a local build behaves differently, check `hugo version` against it. PaperMod refuses
to build on Hugo older than v0.158.0.

## Preview

```sh
hugo server -D             # live reload at http://localhost:1313, drafts included
hugo --panicOnWarning      # the same check CI runs (drafts excluded, warnings fail)
```

## Writing a post

Each post is a folder (a Hugo leaf bundle) under `content/posts/`. The folder name is the URL
slug, so `content/posts/my-post/` is served at `/posts/my-post/`. Images sit next to the post.
How posts read is in [STYLE.md](STYLE.md); to draft or edit one with an agent, use the
`write-post` skill, and check any post with `scripts/lint-post.sh <post>`.

```sh
hugo new content posts/my-post/index.md
```

```text
content/posts/my-post/
├── index.md
└── diagram.png            # referenced as ![Diagram](diagram.png)
```

Required front matter:

```yaml
---
title: My post
date: 2026-12-16
description: One sentence, used in listings, the meta description and link previews.
tags: [backstage, agents]  # lowercase kebab-case; tags never appear in the URL
draft: true                # set to false to publish
---
```

Publish by pushing to `main`. Opening a pull request instead runs the same build without
deploying.

### Drafts are public

`draft: true` keeps a post off the site, **not** off GitHub: this repository is public.
Anything not fit to be read stays on an unpushed local branch.

Strip EXIF metadata (GPS in particular) from photos before committing them, for example
`exiftool -all= -overwrite_original photo.jpg`.

## Theme and customization

PaperMod is a git submodule at `themes/PaperMod`, pinned to a commit. Never edit it. Change
the site through `hugo.toml` and override files in this repo (`layouts/`,
`assets/css/extended/`), so a theme update is only a submodule-pointer bump.

Dependabot opens weekly PRs for the theme and the CI actions; the PR build proves each one.
Nothing auto-merges. Skim theme diffs before merging, and re-check PaperMod's minimum Hugo
version (`themes/PaperMod/layouts/baseof.html`). Bump Hugo by editing `HUGO_VERSION` in a PR
and updating the version above.

## License

- Post content (`content/`): [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/), see
  [LICENSE-CONTENT](LICENSE-CONTENT).
- Site code and configuration, and code samples in posts: [MIT](LICENSE).
- The PaperMod theme keeps its own MIT license.
