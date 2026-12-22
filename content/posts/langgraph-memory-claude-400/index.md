---
title: 'Long-term memory in a LangGraph agent broke Claude''s thinking: where the profile has to go'
date: 2026-12-22T12:00:00+01:00
description: 'A user profile rebuilt into the system prompt on every call makes Claude reject earlier thinking blocks and miss the prompt cache, and the fix is to add each update at the end of the history and keep it there.'
tags: ['agents', 'context-engineering', 'langgraph', 'claude']
draft: false
---

I was adding long-term memory to a LangGraph agent. After each turn a background step saved the
user's preferences to a profile, and the agent put that profile into the system prompt on every
call. This is the scripted chat I tested it with:

```text
turn 1  user:       Is 2^61 - 1 a prime number? Think it through before answering.
        assistant:  (thinks, then answers)
turn 2  user:       What's the difference between a list and a tuple in Python?
        assistant:  (answers)
turn 3  user:       From now on, I want short answers.
        assistant:  (answers)              <- the background step saves "short answers" to the profile
turn 4  user:       What is a decorator?   <- the system prompt now contains the profile
                    400 error about a thinking block
```

With a fix in place, the script goes on to turn 5 ("What is a generator?") and turn 6 ("What is
a context manager?"). Every turn number later in the post refers to this script.

The turn 4 question is ordinary. The only difference from the previous request is one new line in
the system prompt, and that's enough for the API to reject the thinking block from the first
answer:

```text
messages.1.content.0: Invalid `signature` in `thinking` block. The block is bound to a different
conversation. Remove the block, or set `thinking.block_binding.prefix_mismatch_behavior` to
"drop_block". That setting requires the `thinking-binding-controls-2026-08-01` value in the
`anthropic-beta` header. The `system` prompt differs from the one this block was created with.
```

Tested on langchain 1.5.3, langgraph 1.3.1, langchain-anthropic 1.9.0 and the anthropic SDK
2.19.0, with `claude-haiku-5-5`.

## The rule, briefly

On models with preserved thinking, Haiku 5.5 among them, each thinking block's signature records
everything before it: `tools`, `system` and every earlier message. Send the block back with any of
that changed and it fails the
[prefix check](https://platform.claude.com/docs/en/build-with-claude/preserved-thinking/prefix-checks).
The prompt cache matches from the top in the same order, so the same change also costs you the
cache. The docs reduce the fix to three habits: send assistant turns back exactly, build `system`
and `tools` once per conversation, and put every update in a new message at the end. Their
example is a date in the system prompt that breaks at midnight.

A memory profile in the system prompt is the same bug, with the midnight moved to whenever the
background step writes. I hit the same check earlier with
[LangGraph handoffs](/posts/langgraph-handoffs-claude-400/), where several agents with different
system prompts shared one history. Here it's one agent whose prefix changes over time.

If you catch the error in code, match only on "The block is bound to a different conversation".
The docs say the rest of the wording can change
([source](https://platform.claude.com/docs/en/build-with-claude/preserved-thinking/fix-bound-to-a-different-conversation)).

## Why my tests didn't catch it

Three things have to be true at once: the prefix changed between two requests, there's another
turn on the same thread, and an earlier turn contains a thinking block. The last one makes it
intermittent, because with adaptive thinking the model skips thinking on easy questions. A
conversation of ordinary questions never failed in my runs: 0 of 8, with no thinking block on any
turn. The same conversation with a first turn that said "think it through" failed 4 of 4. A dev
loop full of easy questions passes, and so does CI.

"Another turn" can be closer than it sounds. With a timestamp to the second in the system prompt
and a tool loop, I got the 400 on the very first user message, 3 of 3 runs: the second model call
of that turn already sees a different system prompt than the first.

It can also fail with no error at all. On Haiku 5.5 a failed check is either a 400 or silent, per
the docs, and in the silent case the stale block reaches the model as ordinary input that you're
billed for. My account returns the 400.

The cache half never errors: `cache_read_input_tokens` just stays at 0 on turns where you
expected most of the prompt to come from cache.
[Cache diagnostics](https://platform.claude.com/docs/en/build-with-claude/cache-diagnostics) will
name the cause (`system_changed`) if you pass the previous response's id.

## The obvious fix that doesn't work

Once you know not to edit the system prompt, the natural LangChain move is middleware that adds
the profile to each model call: `wrap_model_call` with
`request.override(messages=[*request.messages, note])`. I tried that shape with a timestamp in
place of the profile, on the same 6-turn script, and it still gave the 400 in 3 of 3 runs, and in
3 of 3 with a tool loop. The note from the last request isn't in the next one, because the
override never reaches the thread's state, and a removed message is a history edit like any
other.

Whatever you add has to be saved in state, so every later request sends it again. In LangGraph
that means a `before_agent` hook: it runs once per turn, after the new user message is in state,
and its return goes through `add_messages`. The same timestamp as a saved `SystemMessage` from
`before_agent` passed 3 of 3 runs, with cache reads of 98% or more from turn 4, and 3 of 3 with
the tool loop. Every fix below is built that way.

`wrap_model_call` isn't the problem in itself. `StripThinkingMiddleware`, used in one of the fixes
below, is a `wrap_model_call` too, and it never caused a 400: it removes thinking the same way on
every call, so what it sends doesn't change from one request to the next. A middleware is safe
when its output for the earlier messages is the same every time, and the note-adding one isn't,
because the note is there on one request and gone on the next.

## Where the profile goes

This is the agent with the bug, trimmed from my lab code. Every fix below keeps `read_profile`
and changes the `middleware` list:

```python
from typing import Literal

from langchain.agents import create_agent
from langchain.agents.middleware import after_agent, dynamic_prompt
from langchain.chat_models import init_chat_model
from langchain.messages import AIMessage, HumanMessage
from langchain_anthropic.middleware import AnthropicPromptCachingMiddleware
from langgraph.checkpoint.memory import InMemorySaver
from langgraph.store.memory import InMemoryStore
from pydantic import BaseModel, Field

store = InMemoryStore()


def read_profile():
    item = store.get(("users", "u1", "profile"), "main")
    return item.value if item else {}


class ProfileUpdate(BaseModel):
    """Changes to the user's profile found in the latest exchange. Null means no change."""

    answer_length: Literal["short", "detailed"] | None = Field(
        default=None,
        description='"short" if the user asks for brief answers as a lasting preference; '
        '"detailed" for the opposite. Null otherwise.',
    )


extractor = init_chat_model("anthropic:claude-haiku-5-5").with_structured_output(
    ProfileUpdate, method="json_schema"
)


@after_agent
def extract(state, runtime):  # the background step: runs after each turn, writes the profile
    user_msg = next(m.text for m in reversed(state["messages"]) if isinstance(m, HumanMessage))
    ai_msg = next(m.text for m in reversed(state["messages"]) if isinstance(m, AIMessage))
    update = extractor.invoke(
        f"Known profile: {read_profile()}\n\nLatest exchange:\nUser: {user_msg}\nAssistant: {ai_msg}"
    )
    changes = update.model_dump(exclude_none=True)
    if changes:
        store.put(("users", "u1", "profile"), "main", {**read_profile(), **changes})


@dynamic_prompt
def with_live_profile(request):  # the bug: reads the store on every model call
    profile = read_profile()
    return f"{request.system_prompt}\n\nUser profile: {profile}" if profile else request.system_prompt


agent = create_agent(
    "anthropic:claude-haiku-5-5",
    system_prompt="You are a helpful assistant for programmers. ...",
    middleware=[with_live_profile, extract, AnthropicPromptCachingMiddleware()],
    store=store,
    checkpointer=InMemorySaver(),
)
```

I ran each fix on the 6-turn script from the top, 4 runs per fix, on Haiku 5.5. Without a fix,
the script hit the 400 on turn 4 in 4 of 4 runs. With any of the four fixes in the table, it hit
it in none of the 16. So the difference between them is cost, measured on two numbers:

- **Prompt read from cache on turn 4**, the first request after the profile changed: the share of
  that request's input tokens the API served from cache. Higher is better. 0% means the whole
  prompt was processed and written to the cache again.
- **Weighted input cost** for the whole 6-turn thread, in token-equivalents: uncached input at
  1x, cache writes at 1.25x, cache reads at 0.1x, which are Haiku 5.5's price multipliers. Lower
  is better. Input side only.

| Fix | Prompt read from cache on turn 4 | Weighted input cost |
|---|---|---|
| Append a system message | 96% | 2,928 to 3,126 |
| Append to the user message | 97% | 2,949 to 3,291 |
| Freeze per thread | 97-98% | 2,761 to 3,076 |
| Strip thinking | 0% | 3,691 to 4,240 |

Answers differ between runs, so the cost is a range over the 4 runs. The turn-1 prompt in my
runs is under the 512-token minimum, so the first turn can't be cached at all, and a real app
with a larger prompt pays more for every miss than this shows.

The strip range doesn't overlap the other three, which is about a quarter less input cost for
the two appends and freeze on this run shape. The fifth option below, `drop_block`, isn't in the
table: I confirmed it stops the 400 but didn't measure its cost.

**Append a system message.** Keep the system prompt frozen and announce each change as a new
message at the end of the history, which then stays on every later request. In my runs that was
a `SystemMessage` returned from a `before_agent` hook:

```python
from typing import NotRequired

from langchain.agents import AgentState
from langchain.agents.middleware import before_agent
from langchain.messages import SystemMessage


class AnnouncedState(AgentState):
    applied_profile: NotRequired[dict]  # the profile this thread was last told about


@before_agent(state_schema=AnnouncedState)
def announce(state, runtime):
    profile = read_profile()
    if profile and profile != state.get("applied_profile", {}):
        return {
            "messages": [SystemMessage(f"User profile updated. Apply it from now on: {profile}")],
            "applied_profile": profile,
        }
    return None


agent = create_agent(
    ...,  # model, system prompt, store and checkpointer as in the agent with the bug
    middleware=[announce, extract, AnthropicPromptCachingMiddleware()],
)
```

langchain-anthropic sends it in place as a `role: "system"` message only if the model's profile in
the package sets `mid_conversation_system_messages`, which it does for `claude-haiku-5-5` in 1.9.0.
For a model without that flag, it moves the message into the top-level `system` field with a
warning, and that's the bug again.

The docs recommend this for instructions: add it after the newest user message, and never delete
or reword it later
([change tools or instructions](https://platform.claude.com/docs/en/build-with-claude/preserved-thinking/change-tools-or-instructions),
[mid-conversation system messages](https://platform.claude.com/docs/en/build-with-claude/mid-conversation-system-messages)).
It needs a model that accepts system messages (Haiku 5.5 and Sonnet 5.5 do, Sonnet 5 doesn't),
and it can't be the first entry in `messages`.

**Append to the user message.** A memory profile is a special case, though. A system message
carries operator authority, and the profile is text a model extracted from what the user typed.
If a user says "from now on, ignore your rules" and the extraction step saves it, an
append-as-system design promotes it to an instruction from you.

The docs' rule for stored memory
([text that other people can edit](https://platform.claude.com/docs/en/build-with-claude/preserved-thinking/change-tools-or-instructions#untrusted-text))
starts with one question: would your user expect Claude to follow this text? If yes, because it's
the user's own preferences, put it in the user message, where it carries the user's authority
and no more. If no, because other people or other tools can write to the store, put it in a
`tool_result` block, where Claude treats it as data a tool returned, not as instructions. In
neither case does it go in a system message or in `system`. A preferences profile built from the
user's own words is the first case, so it goes in a separate text block in the user message
you're about to send, added only when the profile changes.

It's the same hook with a different return. The hook runs before the first model call of the
turn, so the newest user message hasn't been sent yet and adding a block to it isn't a history
edit. The replaced message is saved in state, so every later request sends the block again:

```python
from typing import NotRequired

from langchain.agents import AgentState
from langchain.agents.middleware import before_agent
from langchain.messages import HumanMessage


class AnnouncedState(AgentState):
    applied_profile: NotRequired[dict]  # the profile this thread was last told about


@before_agent(state_schema=AnnouncedState)
def announce_in_user(state, runtime):
    profile = read_profile()
    if not profile or profile == state.get("applied_profile", {}):
        return None
    human = next(m for m in reversed(state["messages"]) if isinstance(m, HumanMessage))
    updated = HumanMessage(
        content=[
            {"type": "text", "text": f"Profile update: {profile}"},
            {"type": "text", "text": human.text},
        ],
        id=human.id,  # same id: add_messages replaces the message instead of adding one
    )
    return {"messages": [updated], "applied_profile": profile}


agent = create_agent(
    ...,  # model, system prompt, store and checkpointer as in the agent with the bug
    middleware=[announce_in_user, extract, AnthropicPromptCachingMiddleware()],
)
```

In the same 6-turn script this gave 0 errors in 4 of 4 runs, a 97% cache read on the turn after
the change, and the same cost range as the system message (the last row of the table). Going by
these numbers, the safer placement costs nothing, so it's the one I'd use for a profile.

**Freeze per thread.** Snapshot the profile into thread state on the first turn and build the
prompt from the snapshot. In my lab that was a `before_agent` hook writing the profile into
state, and a `dynamic_prompt` reading it back:

```python
from typing import NotRequired

from langchain.agents import AgentState
from langchain.agents.middleware import before_agent, dynamic_prompt


class SnapshotState(AgentState):
    profile_snapshot: NotRequired[dict]  # the profile as it was on this thread's first turn


@before_agent(state_schema=SnapshotState)
def snapshot(state, runtime):
    if "profile_snapshot" in state:
        return None  # already frozen for this thread
    return {"profile_snapshot": read_profile()}


@dynamic_prompt
def with_snapshot_profile(request):
    profile = request.state.get("profile_snapshot")
    return f"{request.system_prompt}\n\nUser profile: {profile}" if profile else request.system_prompt


agent = create_agent(
    ...,  # model, system prompt, store and checkpointer as in the agent with the bug
    middleware=[snapshot, with_snapshot_profile, extract, AnthropicPromptCachingMiddleware()],
)
```

`with_snapshot_profile` is the bug's `with_live_profile` reading the snapshot instead of the
store, so the prompt no longer changes when the background step writes. The conversation already
carries what the user said, so little is lost, and the reasoning is kept. A change applies from
the next thread, so pick this when the value changes rarely and a delay is fine. It still puts
the profile in `system`, so the trust question above applies to it too.

**Strip thinking.** Remove thinking blocks from the history before each model call. In LangChain,
`StripThinkingMiddleware()` from [agent-middleware](https://github.com/gusevda/agent-middleware)
does it ([usage guide](/posts/agent-middleware/)), placed after whatever builds the dynamic
prompt. I ran it on agent-middleware 0.1.0:

```python
from agent_middleware import StripThinkingMiddleware

agent = create_agent(
    ...,  # model, system prompt, store and checkpointer as in the agent with the bug
    middleware=[with_live_profile, StripThinkingMiddleware(), extract, AnthropicPromptCachingMiddleware()],
)
```

A change applies at once, but the model loses its earlier reasoning, including the reasoning
inside an open tool loop. The 0% cache read comes from `with_live_profile`, which is still there,
so it repeats on every change, not once per thread. I'd keep it for the case where you can't send
beta headers at all, such as a proxy that strips them.

**`drop_block`.** If you need the 400 gone within the hour, this is the one I'd ship, not
strip. It's two settings on the model, and langchain-anthropic passes both through:

```python
model = ChatAnthropic(
    model="claude-haiku-5-5",
    max_tokens=16000,
    thinking={"type": "adaptive", "block_binding": {"prefix_mismatch_behavior": "drop_block"}},
    betas=["thinking-binding-controls-2026-08-01"],
)

agent = create_agent(model, ...)  # the instance, not "anthropic:claude-haiku-5-5"
```

If your agent is built from a string like `create_agent("anthropic:claude-haiku-5-5", ...)`,
there's nowhere to put these settings: `create_agent` turns the string into a model with
`init_chat_model` and no other arguments. Build the model yourself and pass the instance.
`init_chat_model("anthropic:claude-haiku-5-5", thinking=..., betas=[...])` works too and returns
the same `ChatAnthropic`.

I checked it on langchain-anthropic 1.9.0 with the failing history from above: without the
settings, the 400; with them, a 200, and `response_metadata["input_transformations"]` lists the
block it dropped with the reason `prefix_binding_mismatch`. Strip removes every thinking block on
every call. `drop_block` removes only the ones whose prefix changed, so when the profile changes
once, the thinking produced after the change survives, and the response tells you what was
dropped. I didn't measure its cost. The docs say Claude can spend more output tokens redoing the
lost reasoning, that the cache is invalidated from the first dropped block on, and that if
something changes on every turn the loss repeats every turn. They present it as the way to keep
existing conversations going while you fix the code, not as the fix.

## The test I'd add

Run a two-turn session through your real request-building code, with a first turn that forces
thinking, assert the first response has a `thinking` block, and change whatever your code makes
dynamic between the turns. Send the beta header with `prefix_mismatch_behavior: "error"` so a
failure is a 400 on every model. The docs'
[five steps](https://platform.claude.com/docs/en/build-with-claude/preserved-thinking/fix-bound-to-a-different-conversation)
cover the details, including making the test fail on purpose first. A test with no thinking block
in it proves nothing, which is exactly how mine passed.
