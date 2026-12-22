---
title: 'LangGraph handoffs on Claude: fixing the thinking-block 400'
date: 2026-12-16T18:00:00+01:00
description: 'LangGraph handoff agents share one message history, which breaks Claude''s thinking-block signatures; a per-agent view in model-call middleware fixes it.'
tags: ['langgraph', 'agents', 'context-engineering', 'claude']
draft: false
---

My two-agent LangGraph handoff worked fine with fake models and failed on the third turn with
Claude Haiku 5.5:

```text
400 messages.3.content.0: Invalid signature in thinking block. The block is bound to a different
conversation ... The system prompt and the tools list both differ from when this block was created.
```

Handoff agents share one message history, but each has its own system prompt and tools, and a
Claude thinking block is only valid in the conversation that produced it. The fix is to give
each agent its own view of the history in a `wrap_model_call` middleware: thinking blocks
stripped, other agents' turns relabelled or dropped. Fixing the 400 also exposed a second bug
the shared history was causing.

Tested on langchain 1.5.3, langgraph 1.3.1 and langchain-anthropic 1.9.0, with
`claude-haiku-5-5`.

If you only want the fix, it's packaged as
[agent-middleware](https://github.com/gusevda/agent-middleware) (Python) and
[agent-middleware-js](https://github.com/gusevda/agent-middleware-js) (LangChain.js). The
[usage guide](/posts/agent-middleware/) covers install and options.

## The setup

This is the handoff pattern from the
[LangChain docs](https://docs.langchain.com/oss/python/langchain/multi-agent/handoffs): two
`create_agent` agents (triage and billing) as nodes in a parent `StateGraph`, an `active_agent`
key so the next user turn goes straight to whoever is active, and transfer tools that jump to
the other node in the parent graph:

```python
@tool
def transfer_to_billing(runtime: ToolRuntime) -> Command:
    """Transfer the conversation to the billing agent. ..."""
    last_ai = runtime.state["messages"][-1]
    tool_msg = ToolMessage("Transferred to billing", tool_call_id=runtime.tool_call_id)
    return Command(
        goto="billing",
        graph=Command.PARENT,
        update={"active_agent": "billing", "messages": [last_ai, tool_msg]},
    )
```

The test conversation was a refund for order A1, then "thanks", then a password question. Triage
hands the refund to billing, billing stays for the "thanks", and the password question sends it
back to triage. That last handoff is where it broke.

## Why it 400s, and only sometimes

On models with preserved thinking (Haiku 5.5 among them), a thinking block's signature records
the prefix that produced it: the top-level system prompt, the tool set and every earlier
message. When the block comes back in a later request, the API checks that the prefix is
unchanged. Inside one agent that holds. Across a handoff it can't: triage's request has a
different system prompt and different tools than billing's, so billing's thinking blocks fail
the check in triage's request. See Anthropic's
[preserved thinking docs](https://platform.claude.com/docs/en/build-with-claude/preserved-thinking)
for the details.

The failure is intermittent because Haiku 5.5 thinks adaptively. If billing didn't think on the
turns triage later reads, there's no block to reject, and the same script passes. It also
depends on your account: the check is enforced by default only for accounts created on or after
August 31, 2026, so on an older account you may never see the 400.

The fix is to strip every `thinking` and `redacted_thinking` block from the history before
each model call. Strip all of them, not only the other agents' ones: each block is chained to
the one before it, so removing a block from the middle invalidates every block after it.
Stripping all of them always passes.

The alternative is `thinking.block_binding.prefix_mismatch_behavior: "drop_block"` (beta
header `thinking-binding-controls-2026-08-01`), which makes the API drop the mismatched block
and every thinking block after it instead of failing. I'd treat it as a stopgap. The reasoning
disappears silently, and you only find out by reading `input_transformations` in the response.

## The bug hiding behind the 400

With thinking stripped, the 400 went away and the agents started apologizing for each other.
Billing, on the first turn:

> I also made an error earlier: I tried to transfer you to another team when your request was a
> refund

Triage, on the third turn:

> I don't have a triage transfer tool, so my last action wasn't a valid handoff

and

> Instead, I also issued the refund myself.

The Messages API only has user and assistant turns, so every `AIMessage` in the shared history
reaches the receiving agent as its own words. Billing saw triage's transfer call as something
it had done; triage saw billing's refund the same way.

`create_agent(name="billing")` sets `AIMessage.name`, but langchain-anthropic sends only `role`
and `content` to the API, so the name never reaches the model. A label has to go in the content.

## The fix: a per-agent view in middleware

Each agent gets a view of the history, rebuilt on every model call:

- its own messages and the user's messages, unchanged;
- other agents' plain replies, kept with a `[billing agent]: ` prefix;
- other agents' tool calls dropped, together with their `ToolMessage`s, so tool-call pairing
  stays valid;
- other agents' text that came with a tool call dropped too.

The last rule matters because if you keep the text of a message that carried a handoff call, the
view can end on an assistant message, which the API treats as a prefill, and Haiku
5.5 rejects prefills with a 400.

```python
def view_for(agent, messages):
    out, foreign_calls = [], set()
    for m in messages:
        if isinstance(m, AIMessage) and m.name != agent:  # another agent wrote this
            foreign_calls |= {tc["id"] for tc in m.tool_calls}
            if m.text and not m.tool_calls:  # keep only what it said, labelled
                out.append(AIMessage(f"[{m.name} agent]: {m.text}", name=m.name, id=m.id))
            continue
        if isinstance(m, ToolMessage) and m.tool_call_id in foreign_calls:
            continue  # its tool results go too
        out.append(m)
    return out


def strip_thinking(messages):
    out = []
    for m in messages:
        if isinstance(m, AIMessage) and isinstance(m.content, list):
            blocks = [
                b
                for b in m.content
                if not (isinstance(b, dict) and b.get("type") in ("thinking", "redacted_thinking"))
            ]
            m = m.model_copy(update={"content": blocks})
        out.append(m)
    return out


def agent_view(agent_name):
    @wrap_model_call
    def view(request, handler):
        messages = strip_thinking(view_for(agent_name, request.messages))
        return handler(request.override(messages=messages))

    return view


billing_agent = create_agent(
    MODEL,
    system_prompt=BILLING_PROMPT,
    tools=[refund, transfer_to_triage],
    middleware=[agent_view("billing")],
    name="billing",
)
```

Each system prompt also gets one line:

```text
Messages starting with [<name> agent]: were written by another support agent, not by you.
```

A wrapper node around each agent can build the same view, but the relabelled copies keep their
original ids, so when the agent returns its history, `add_messages` overwrites the originals in
the parent state with the copies. You have to slice off only the new messages to avoid that. With `request.override(messages=...)` only that one
model call sees the view. The agent's state and the parent graph keep the full original
history, and the agents go back to being plain nodes: `builder.add_node("billing", billing_agent)`.

## One I caused myself

After the view was in place, I came back with a double-charge question after the password
question, and triage refused to transfer: "I'm only able to make one billing handoff per
conversation." My docstring for the transfer tool said "Call it at most once". I meant once per
response; the model read it as once per conversation, and it could see its own earlier transfer
in the history. Scoping it fixed the refusal: "Never call it twice in the
same response... Transferring again in a later turn is fine." When an agent explains a refusal,
search your prompts and docstrings for its words.

## No built-in yet

I didn't find a helper that does this. The handoffs docs say to filter messages or use
middleware, without code.
`filter_messages` with `exclude_tool_calls` drops tool calls with their results, but it drops the whole
`AIMessage`, text included, and doesn't relabel anything. `langgraph-supervisor` had
`add_inline_agent_name` for the labelling, but that package is no longer maintained. Nothing in
LangChain handles thinking blocks.

One thing I haven't tested: since the view is deterministic, the prefix before an agent's own
earlier thinking block might stay stable across turns, so it could keep its own reasoning
instead of losing all of it. If that holds, `strip_thinking` could be narrower than "strip
everything". Until someone checks it with real calls, strip everything.
