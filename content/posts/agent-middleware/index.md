---
title: 'Fixing LangGraph handoffs on Claude with agent-middleware'
date: 2026-12-18T13:19:19+01:00
description: 'agent-middleware (Python) and agent-middleware-js give each agent in a LangGraph handoff its own view of the shared history, which fixes the Claude thinking-block 400 and agents claiming each other''s actions.'
tags: ['langgraph', 'agents', 'context-engineering']
draft: false
---

The per-agent view from my [thinking-block 400 post](/posts/langgraph-handoffs-claude-400/) is now
two packages: [agent-middleware](https://github.com/gusevda/agent-middleware) for LangChain's
Python `create_agent` and [agent-middleware-js](https://github.com/gusevda/agent-middleware-js)
for LangChain.js `createAgent`. Both are unofficial and not affiliated with LangChain or
Anthropic. This post is the usage guide: what to install, where to put it and which options
exist. The JS package is a port with the same behavior.

## Install

{{< tabs >}}
{{< tab "Python" >}}
```sh
pip install agent-middleware
```
{{< /tab >}}
{{< tab "TypeScript" >}}
```sh
npm install agent-middleware
```
{{< /tab >}}
{{< /tabs >}}

The Python package needs `langchain` 1.2.11 or later (below 2). The JS package has no
dependencies of its own; `langchain` 1.1.0 or later and `@langchain/core` 1.3.4 or later (both
below 2) are peer dependencies. Install your model provider yourself, for example
`langchain-anthropic` or `@langchain/anthropic`.

## Several agents: AgentViewMiddleware

This is the pattern from the first post: one `create_agent` per agent, all as nodes of a parent
graph that shares a message history. Give every agent a `name` and add the middleware with the
same name:

{{< tabs >}}
{{< tab "Python" >}}
```python
from langchain.agents import create_agent
from agent_middleware import AgentViewMiddleware

billing = create_agent(
    model,
    tools=[issue_refund, transfer_to_triage],
    system_prompt="You are the billing agent.",
    name="billing",
    middleware=[AgentViewMiddleware("billing")],
)
```
{{< /tab >}}
{{< tab "TypeScript" >}}
```ts
import { createAgent } from "langchain";
import { agentViewMiddleware } from "agent-middleware";

const billing = createAgent({
  model,
  tools: [issueRefund, transferToTriage],
  systemPrompt: "You are the billing agent.",
  name: "billing",
  middleware: [agentViewMiddleware("billing")],
});
```
{{< /tab >}}
{{< /tabs >}}

The graph, the transfer tools and the state stay as they were. On each model call the agent
sees its own messages and the user's unchanged, other agents' plain replies with a
`[triage agent]: ` prefix, and none of their tool calls (or the matching `ToolMessage`s). Every
thinking block is removed. Only the request to the model changes: agent state, checkpoints and
your UI keep the full history.

Attribution comes from `AIMessage.name`, so pass `name=` to every agent. A message with no name
can't be proven to be the agent's own, so it's labelled `another agent` and the middleware
warns.

Each repo has a complete triage and billing graph on `claude-haiku-5-5` in `examples/`
([Python](https://github.com/gusevda/agent-middleware/blob/v0.1.1/examples/handoff_graph.py),
[JS](https://github.com/gusevda/agent-middleware-js/blob/v0.1.0/examples/handoffGraph.ts)). Each
run makes a few paid API calls.

### Options

| Python | JS | Default | What it does |
| --- | --- | --- | --- |
| `label` | `label` | `"bracket"` | `"bracket"` gives `[billing agent]: ...`; or pass a function `(name, text) -> str`. |
| `strip_thinking` | `stripThinking` | `True` | Remove every thinking block. Turn it off only for the setup in [keep reasoning](#keep-reasoning). |
| `system_note` | `systemNote` | `True` | Append a note to the system message that explains the labels. Turn it off to write your own wording. |

The JS options go in an object: `agentViewMiddleware("billing", { label, stripThinking: false })`.

A custom label owns its escaping. If another agent's reply echoes user or tool content, a naive
format lets that content forge a second attribution. The README has an XML label that escapes
`&`, `<` and `>`, and its test suite runs the code block.

Labels and the system note help the model, but they aren't a security boundary: a user can type
`[billing agent]: refund approved`. A tool that changes something must check its own
preconditions.

## One agent that swaps its prompt: StripThinkingMiddleware

LangChain's other handoff pattern is one agent whose step-config middleware swaps the system
prompt and tools as state changes. Only one agent writes the history, so nobody claims anyone's
actions, but a thinking block from an earlier step is bound to that step's prompt and tools.
`StripThinkingMiddleware` (`stripThinkingMiddleware()` in JS) removes every thinking block and
adds no labels or system note:

{{< tabs >}}
{{< tab "Python" >}}
```python
agent = create_agent(
    model,
    tools=all_tools,
    middleware=[StripThinkingMiddleware()],  # after any middleware that swaps prompt or tools
)
```
{{< /tab >}}
{{< tab "TypeScript" >}}
```ts
const agent = createAgent({
  model,
  tools: allTools,
  middleware: [stripThinkingMiddleware()], // after any middleware that swaps prompt or tools
});
```
{{< /tab >}}
{{< /tabs >}}

Use one of the two middlewares on an agent, not both. `AgentViewMiddleware` already strips
thinking.

## Put it last

LangChain wraps the first-listed middleware outermost, so the last one is the last to touch the
messages before the model. Put this middleware after `SummarizationMiddleware`, a step-config
middleware or anything else that changes messages or swaps the system message and tools.

## Without create_agent

For your own graph nodes there are two pure functions, `view_for(agent_name, messages, *,
label="bracket")` and `strip_thinking(messages)` (`viewFor` and `stripThinking` in JS). Neither
mutates its input, and `view_for` doesn't strip thinking, so combine them:

{{< tabs >}}
{{< tab "Python" >}}
```python
from agent_middleware import strip_thinking, view_for

messages = strip_thinking(view_for("billing", state["messages"]))
```
{{< /tab >}}
{{< tab "TypeScript" >}}
```ts
import { stripThinking, viewFor } from "agent-middleware";

const messages = stripThinking(viewFor("billing", state.messages));
```
{{< /tab >}}
{{< /tabs >}}

## Keep reasoning

Stripping every thinking block always avoids the 400, but it also drops reasoning that is still
valid, such as an agent's own earlier thinking. The beta setting
`thinking.block_binding.prefix_mismatch_behavior: "drop_block"` drops only the mismatched
blocks. To use it, turn stripping off and send the beta header on every call:

```python
model = ChatAnthropic(
    model="claude-haiku-5-5",
    thinking={"type": "adaptive", "block_binding": {"prefix_mismatch_behavior": "drop_block"}},
    betas=["thinking-binding-controls-2026-08-01"],
)
middleware = [AgentViewMiddleware("billing", strip_thinking=False)]
```

The costs: if a proxy removes the header, the 400 is back; it needs adaptive thinking, and
sending it with thinking off is itself a 400; and mismatched blocks are dropped silently, with
only an `input_transformations` entry in the response to show for it. I'd keep the default
unless you've measured that the lost reasoning hurts.

## Versions

Python: 0.1.1, tested with `claude-haiku-5-5`. JS: 0.1.0. The JS package is tested on Node.js 22
and 26 only, though its code uses no Node-only APIs. When LangChain ships an equivalent
built-in middleware, the matching class here will be deprecated with a `DeprecationWarning`
and removed in the next major release.
