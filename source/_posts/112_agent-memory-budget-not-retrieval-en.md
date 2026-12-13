---
title: "Agent Memory Is a Budget Problem, Not a Retrieval Problem"
date: 2026-12-12
categories: AI
tags: [Agent, Memory, Context]
lang: en
---

Same game, same opening. Around ten thousand steps in, Claude Sonnet 3.7 had accumulated 413 memory files spread across 225 folders and earned one badge. Claude Fable 5 kept two subdirectories and nine files plus a single top-level file, and beat the game. On another product line, Hermes Agent compresses its entire memory into two files with a hard cap of 2,200 characters, while Claude Code lets its memory index grow to 25KB. Four numbers on wildly different scales, answering the same question.

The gap is where the money goes. Memory pays three bills. The part read into context at the start of every session is billed per turn. The act of tidying notes is billed per action. A stale note that produces a wrong decision is billed by the damage. The three push against each other: spend more on one and another rises. This article takes the three apart, and explains why remembering more is often a negative return on long tasks.

<!-- more -->

## 1. The part billed every turn

Residency is the slice of memory re-read into context at every session start, and its unit is the turn. It does not care whether the task succeeds. Open a session and you pay once, so this layer can hold almost nothing. At roughly four bytes per token for English text, Claude Code's 25KB ceiling is somewhere around six or seven thousand tokens, while Hermes holds its entire memory in 2,200 characters, a little over five hundred tokens. One product's index ceiling is ten times larger than another product's whole memory.

Claude Code can afford that bill because what it buys is an index. A session loads the first 200 lines or 25KB of `MEMORY.md`, whichever comes first, and each line points at a single topic file whose contents sit on disk waiting to be read. That keeps residency at a level you can budget for. The price is that the model has to know what it does not know before it can decide which file to open.

Choosing files over a vector store is what that arithmetic produces. Claude Code breaks memory into Markdown files you can open directly, Codex treats its memory directory as generated state, Hermes does cross-session recall through SQLite's full-text index, and none of their public documentation puts embedding retrieval at the center. A file can be budgeted, read by a person, and diffed. What it cannot do is make semantic leaps on the model's behalf, so the index has to be accurate enough to compensate.

The two products' reactions to going over budget say a lot. Claude Code measures `MEMORY.md` after Claude writes it, nudges when the file approaches a limit, and returns an error when it exceeds one, because everything past the limit is dropped on the next load. Hermes is blunter: an add that would overflow returns an error stating how many characters short it is and which entries resemble the new one, and the model has to free space within the same turn and retry. Both chose an error over a silent truncation, because both are guarding against the same failure, which is a model that believes it remembered something.

Rule files sit on the same bill, though they are usually discussed as a separate topic. The guidance for `CLAUDE.md` is to stay under 200 lines, and any file over 4 MiB is skipped outright. The stated reason covers both faces of residency at once: longer instruction files consume more context and reduce adherence. Putting more in does not just cost more, it makes the model less obedient.

## 2. The part billed in actions

Maintenance is the turns spent tidying memory, and its unit is the action. What makes it expensive is that it competes with the task for the same resource, and the Pokémon run records that competition in detail.

![Claude Sonnet 3.7's memory directory against Fable 5's](/img/pokemon-memory-compare-en.png)

Around step 10,000, Sonnet 3.7 began its fourth folder of master memory files. Over the next 17 steps it created six files, deleted nine others, and took no actions in the game at all. It was not stuck. It was doing something it considered more urgent, which was tidying a record that expired continuously.

Every system moves that work off the live path, each in its own way. Claude Code calls it dreaming and runs the deduplication, deletion and correction in the background once the session goes idle. Codex is more specific in its documentation: it waits until a chat has been idle long enough, so it does not summarize work still in progress, and it skips the background pass entirely when the remaining rate-limit percentage falls below a configured threshold, so it does not spend quota on housekeeping. Hermes attaches the work to context compaction, with a checkpoint contract whose second version refuses to hand over a half-finished summary instead of carrying it forward.

Codex made one decision more direct than the others: local memories are off by default and need a feature flag. Off by default means the bill does not exist, at the cost of zero benefit. Seen from the product side that trade is reasonable, because memory gains depend heavily on the shape of the task, and letting people hit the need before paying beats turning it on and asking them to turn it off.

Maintenance has a failure mode that gets little attention, which is concurrent writes. The same release documents an experiment where several agents wrote to a shared table of contract terms at once. Of 57 graded facts, 41 survived, a 72% coverage rate, because the agents overwrote each other. Reworked so that each contract got its own page written by a single agent quoting terms verbatim rather than summarizing them into a shared table, all 57 survived. The fix is to partition the namespace by writer. Locking does not help and post-hoc deduplication does not help, because at the moment of the overwrite neither side knows.

## 3. The interest on a stale note

Decay is billed by consequence, and it is the only one of the three that can lose a whole run at once. At Mt. Moon, Claude recorded the Pokémon Center on the east side of the mountain when it was on the west. Walking out of the Center it announced, "Mt Moon is behind me," updated its note to "Mt Moon DONE," and headed for the next city. A few actions later it went over a one-way ledge at the entrance. The navigation tool did not show the drop, so it concluded, "I overshot far west," and confirmed to itself that it had been on the correct side all along. It went over the same ledge three times. After the third it wrote, "I'm going to stop rather than keep looping," and the harness's automatic reply told it to continue, so it walked all the way back to Pewter City and never reached Cerulean City.

A wrong note is worse than a missing one because it bypasses verification. The agent could read its position off the screen every turn. It chose to trust the judgment it had written down earlier instead. Once written, a note carries the same credibility as an observation, and the model has no reason to doubt it, so the error gets restated, cited, and used as a premise. The control run makes this concrete: the run with no memory at all also failed to leave the mountain, but it was lost rather than confidently wrong.

To treat that, it helps to see that memory is layered, because different operations happen at different layers. At the bottom sit transcripts, a searchable event log. Above them are the notes Claude wrote itself. Above those are representations grown from the notes, such as linked wiki pages. The top is the injected context loaded at every session start. The layers differ not in detail but in who reads them and when.

![The four layers of agent memory, and where dreaming acts](/img/agent-memory-hierarchy-en.png)

Dreaming corrects notes by checking them against the session transcript. The transcript holds the sequence of actions that actually happened; the note is the model's explanation of that sequence, and when the two disagree the explanation is wrong. After the correction Claude said, "Now I need to find the Mt Moon cave entrance to re-enter," walked back in, and reached Cerulean City. The same mistake, with and without correction, is the difference between finishing the run and not. The mechanism only works because the raw record is trustworthy, which makes the session log a foundation.

Dreaming also builds representations that did not exist before. Anthropic uses the word wiki for a set of linked pages Claude writes and maintains, one subject per page, where the links themselves form a map. They tested it on internal documents from Stainless, a company they acquired: about 350,000 files, roughly 420 million tokens, and an evaluation set of 25 questions. Dreaming scaled from 2 sessions to 128, each building on the previous one by writing, correcting, merging duplicates and checking claims against the sources. The score went from 13% to 48% of graded criteria.

![Score as dreaming scales, and what the wiki adds to search](/img/wiki-scaling-en.png)

That number needs its control group. On the same corpus, a search tool alone scored 53%. Wiki plus search rose from 54% to 61% as the wiki grew. Wiki alone peaked at 48%. Using both also saved about 20,000 tokens per question. Search answers where to look; the wiki answers what to look for, which decides how many round trips looking takes. The wiki can also run away. On another task it grew larger than the source documents themselves, and Anthropic reached for Borges's one-paragraph story about the map drawn at the scale of the empire, conceding that this particular abstraction abstracted nothing.

Beyond correcting and rebuilding, dreaming also promotes notes into the injected layer, which is the bill from section one. Every line promoted there is paid again in every future session, and promotion is not compliance. Anthropic's own documentation warns that longer instruction files reduce adherence. So most of dreaming's work at this layer runs the other direction: pushing detail down the hierarchy and leaving links behind.

## 4. Three bills, one equation

The three bills are not three independent dials. They are one equation. Sonnet 3.7 had the most memory, and maintenance blew up while decay ran high, because a record that detailed expires continuously. Fable 5 pushed residency and decay down at the same time by deciding at write time whether something was worth keeping. Pruning too hard fails in the other direction: the run with no memory also never left the mountain, because with nothing recorded it could not settle on a direction.

![Three costs pushing against each other](/img/agent-memory-three-costs-en.png)

Promotion is the hardest to calibrate. Adding one line to the injected layer raises residency linearly in the number of sessions while lowering adherence, which is paying more for less. Anthropic's answer is to let the injected layer act as a directory, one line per entry pointing at a file below. Hermes's answer is a hard character cap that forces consolidation on the spot.

So the design variable is where the three boundaries sit. Put the three products side by side and their choices are visible at a glance.

| | How residency is capped | Where maintenance runs | How decay is fought |
|---|---|---|---|
| **Claude Code** | First 200 lines or 25KB of the index, one line per entry pointing at a topic file | Dreaming in the background once idle: dedupe, delete, correct | Notes checked against the session transcript |
| **Codex** | Off by default; summary and full manual are separate layers | Waits for idle; skips the pass when quota is low | A consolidation model rewrites; files are generated state, not meant to be hand-edited |
| **Hermes** | Hard character cap; overflow returns an error and forces consolidation | Checkpoint before context compaction | Frozen at session start; in-session edits land next session |

Two smaller divergences deserve a look. Hermes captures its system-prompt injection once at session start and never changes it mid-session, for a stated reason: it preserves the LLM's prefix cache. The cost is that something you just told it to remember is invisible to the current session; the benefit is a cache hit every turn. Codex declares its memory directory generated state and discourages hand editing, which gives up auditability by a person. Claude Code goes the other way: the index is plain text, and deleting a line is one fewer pointer. Behind all three is the same question, whether the ledger should be readable by the person paying for it.

## 5. Who decides how the budget is spent

The same release carries a finding that runs against intuition, telling Claude what memory is for works and telling it what to remember does not. They tested one specific rule, record only failures. Both Opus 5 and Opus 4.7 lost much of the performance boost that memory had given them. For stronger models, letting them judge what is salient beat fixing the rules in advance, and the rules weakened performance. Weaker models need help in the other direction. Sonnet 4.6 often did not read its memory directory at all and did not test its theories about why an answer was wrong. Prompting it to read memory before answering and to test its theories explicitly nearly doubled its score. Sonnet 5 does this unprompted, reading memory before answering nine times out of ten, against less than half for 4.6.

That finding fits the budget frame. A rule occupies residency itself and lowers adherence, which means spending the most expensive layer to constrain the model's most flexible capability. Letting the model judge in context hands budget allocation to the only party that knows the current situation. The current practice reflects that: simple guidance to write a note when a person asks for it or when something is clearly worth remembering, and the judgment left to Claude.

There is a hard precondition, which is the model generation. The same prompt can reverse sign across generations, so any memory practice worth calling a best practice needs a version number attached. The people writing the rules and the model reading them are not the same generation, and that gap is itself a cost.

## 6. Where the Chinese products spend

Tencent's WorkBuddy entered public beta on March 9, 2026, out of the Tencent Cloud CodeBuddy team, sharing a base with the coding-oriented CodeBuddy. It splits the budget by scope, and the layer worth studying is the project level, whose layout maps almost one to one onto Claude Code's.

![WorkBuddy's project layout against Claude Code's](/img/codebuddy-claude-mapping-en.png)

| WorkBuddy | Claude Code |
|---|---|
| `.codebuddy/CODEBUDDY.md` | `CLAUDE.md` |
| `.codebuddy/rules/` | `.claude/rules/` |
| `.codebuddy/skills/` (one dir per skill, with `SKILL.md`) | skills |
| `.codebuddy/agents/` | subagents |
| `.codebuddy/commands/` | commands |

The mapping is not a coincidence. `CODEBUDDY.md` is defined as a project-level memory file holding architecture, conventions and common commands, with project-level taking precedence over user-level and winning on a name clash. Scope is itself a budget decision: rules closer to the current task deserve context first, and rules further away should fall back to on-demand loading.

Above that sits the cloud layer, where project instructions, skills, experts and connectors are stored and shared across members, where each project gets an asset library on Tencent's cloud drive with a 5GB default, and where handing a task to someone else automatically packs the artifacts plus a summary of the execution that WorkBuddy wrote. The session layer takes the other route entirely: the model extracts facts, preferences, relationships and follow-ups from conversation content, supports queries like what did I do last week, and lets the user add, delete, edit, disable, or import memories from another AI.

That route is a substitution of retrieval for residency, moving the bill from every turn to on demand. The price is auditability, since you cannot see what was stored and cannot delete a line to remove one pointer. The official limitation notice is unusually candid: extraction may carry summarization error or become stale, so verify before relying on memory for an important judgment. That sentence is more honest than most launch material.

I could not verify a matching product for Doubao Work in Doubao's own site or in Volcengine's product catalog. The description of inheriting group chats, documents and meeting minutes through Feishu, with team agents joining meetings under their own identity, exists only as secondhand retelling, so it does not belong in an article as fact. That paragraph stays empty.

## 7. What the budget cannot cover

However carefully you do the arithmetic, one thing stays outside it: rules in a file are still prompts. Both vendors used nearly the same language on this. Claude Code's documentation says `CLAUDE.md` files and auto memory are context, not enforced configuration, and that blocking an action regardless of what Claude decides requires a hook. Codex's documentation says required team guidance belongs in `AGENTS.md` or checked-in docs, and that memories are a helpful recall layer rather than the only source for rules that must always apply.

The distinction matters more than it looks. Memory stores beliefs; hooks execute law. Between a model that remembers not to drop a database and a model that will not drop one sits a single lapse of attention. Which operations must be intercepted in code has a clear test: the irreversible ones, deleting data, sending messages, touching production configuration, never go to a prompt.

The second limit is that ecosystems do not interoperate, and it is messier than a commercial wall. Suppose everyone adopted `MEMORY.md` tomorrow; the semantics still would not line up. `AGENTS.md` is human-authored law scoped by directory, with precedence rules. Hermes's `MEMORY` is a frozen environment snapshot taken at session start, which is fact rather than rule. Claude Code's `MEMORY.md` is a one-line-per-entry index whose only job is pointing. One filename holding three different things moves garbage when you move it. What is missing is not a file format standard but a type system for memory: what kind this is, how it ranks, when it expires.

Back to the four numbers at the top. The difference between 413 and 9 is whether anyone first asked whether the money should be spent. Of the three bills, maintenance is the easiest to miss, because it shows up in no metric except the in-game action count dropping to zero. The three things that look settled for now are moving maintenance off the live path and keeping the injected layer as small as possible, as well as giving irreversible operations to code.
