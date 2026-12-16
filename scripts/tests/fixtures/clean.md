---
title: 'Caching Backstage catalog reads'
date: 2026-12-16
description: 'A 30-second cache in front of the catalog API cut page loads in half.'
tags: [backstage]
draft: true
---

I put a 30-second cache in front of the catalog API and page loads halved.

![Request timeline before and after the cache](timeline.png)

```ts
const cache = new Map<string, Entity>();
// ...
```

The trade-off is staleness, which nobody noticed. See the [catalog docs](https://backstage.io/docs/features/software-catalog/).
