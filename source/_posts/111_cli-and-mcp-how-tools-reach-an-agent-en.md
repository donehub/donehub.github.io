---
title: "CLI and MCP: How Tools Reach an Agent"
date: 2026-11-30
categories: AI
tags: [CLI, MCP]
lang: en
---

An agent does not do work by itself; it emits text. Letting it query a database, call an API, or edit a file means handing it external programs that already know how. Two routes exist today: the command line (CLI), and MCP. This article covers what each one is, how tools get handed over, and where each one breaks.

MCP stands for Model Context Protocol, a message protocol for connecting AI applications to external tools in a uniform way. On July 28, 2026 it published a revision that removed the step where the two sides announce their versions and capabilities to each other up front, and replaced it with every request carrying that information itself, so a server no longer has to remember what was said last round. The command line has not moved in fifty years: its rules settled in the 1970s and have held since.

A recent example that makes the point comes from Douyin. Its interest-card tool, released in November, is an npm package with over fourteen hundred files, one directory of documentation written for AI readers, and two subcommands that let the agent open a browser, click through pages, and take screenshots to check its own work. Nothing about the tool is defined at the protocol level; it runs the moment it is installed, and what makes that work is the command line.

Put those two facts side by side and the usual comparison starts to look off target. CLI and MCP get weighed against each other on cost and coverage, but they are contracts at different layers solving different problems. Lay the implementations side by side and they turn out to be closer at the transport layer than at the protocol layer. That mismatch is where most of the bad comparisons begin, and section 6 shows it in code.

<!-- more -->

## 1. A CLI is a process contract

Reading CLI as "command-line interface" is misleading, because the interface is only the shell. The core is a process contract the operating system enforces, with five channels each carrying one thing: argv carries arguments, stdin takes bulk input, stdout emits data, stderr emits diagnostics, and the exit code delivers the verdict.

![The five channels of a CLI](/img/cli-five-channels-en.png)

Of those five, only stdout carries data meant for a parser. stderr exists precisely so diagnostics cannot contaminate the data stream. A command can write JSON to stdout and a progress bar to stderr at the same time without either interfering with the other. The exit code is blunter still: an integer from 0 to 255 with no formatting ambiguity, and the first thing any script checks.

What makes the contract unusual is that the operating system guarantees it, so it does not depend on every implementer having read the same specification. Programs written in C, Go, or Node can be chained by the same shell as long as they honor those five channels. `orderctl list | grep failed`, where one command's output feeds the next, has been in use since the 1970s. That is also why models know it so well. Training data holds decades of shell scripts, and this kind of composition is a familiar construction rather than an obscure bit of syntax.

That familiarity has a boundary. Models recognize the commands that appear over and over in their training corpus: git, grep, curl, awk, tools that have not changed in twenty years, they write correctly without thinking. Hand them a command-line tool released three months ago and they have probably never seen it, so they run `--help`, guess the usage from the output, guess wrong, and try again. That guessing is several rounds on its own, and the tokens it burns may exceed what MCP would have cost. Familiarity correlates with tool age, not with tool quality.

The old Unix discipline of keeping stdout for data and stderr for anything meant for human eyes became valuable again after 2024, and not for Unix's sake. The caller changed: agents started invoking these programs, and an agent's ability to parse text has limits. A command that mixes logs into stdout is merely untidy to a person. An agent reads it as a parse failure.

## 2. MCP is a message contract

MCP is a protocol, not a collection of tools. It has two layers: a data layer that defines what a message looks like, using JSON-RPC 2.0, an existing JSON message format that fixes the shape of method names, arguments, and return values; and a transport layer that handles how the bytes get there, including connection setup, message framing, and authorization. The specification says outright that it drew inspiration from the Language Server Protocol, which gave editors a uniform way to consume language capabilities instead of writing a separate plugin per programming language. MCP applies the same idea to AI applications consuming external capabilities.

![The two layers of MCP](/img/mcp-two-layers-en.png)

The protocol recognizes two roles. The application running the model and initiating calls is the host, whether that is Claude Desktop, an IDE plugin, or an agent framework of your own. The side being called is the server, which wraps a specific capability into a shape MCP understands. The host opens one client per connection, and the protocol describes how client and server talk to each other.

The data layer defines three server primitives, separated by who triggers them. Tools are executable functions the model decides to invoke. Resources are read-only context the application hands to the model, and the model never reaches for them itself. Prompts are templates the user picks from. Each has its own discovery and retrieval methods: `tools/list` and `tools/call`, `resources/list` and `resources/read`, `prompts/list` and `prompts/get`.

The heart of the July 2026 revision is making the protocol stateless. Every request carries its protocol version and client capabilities in `_meta`, so a server never needs to remember anything from a previous round on the same connection. The old `initialize` handshake gave way to `server/discover`, now mandatory, which a client may call before anything else to learn the versions and capabilities a server supports. The result is usually cacheable.

The same revision deprecated a batch of features. Roots, which used to tell a server which directories it was allowed to touch, now travel as tool parameters or resource URIs. Sampling, which let a server ask the client's model to generate text on its behalf, now means calling the model provider's API directly. Protocol-level logging became "write to stderr or use OpenTelemetry." All three existed to widen MCP's coverage. In practice the benefit was thin while the cost was a larger surface every server had to implement. Contraction is itself a signal about what the protocol has decided it is for.

The extension mechanism is the other part worth reading closely. Tasks supports long-running operations by returning a durable handle a client can poll. MCP Apps renders charts, forms, and video players inline in a conversation. Extensions only take effect when both sides declare them: servers in the `server/discover` result, clients in each request's `_meta`. Undeclared means nonexistent, so a new extension can be added without waiting for every implementation to catch up.

## 3. One capability, three delivery methods

Getting a backend capability out into the world leaves three routes: ship it as a library, as a command-line tool, or as an MCP server. Each binds to something different, and each discovers, transports, and authenticates in its own way, which is why comparing them without separating those axes produces bad conclusions.

![Three ways to expose the same capability](/img/cli-mcp-three-ways-en.png)

| Dimension | Library | CLI | MCP |
|---|---|---|---|
| Caller | your own code | people and agents | any host |
| Discovery | import statement | `--help` text | `tools/list` |
| Transport | in-process call | standard I/O | stdio or Streamable HTTP |
| Auth | none, caller's problem | local credential file | OAuth 2.1 |
| Works remotely | no | no | yes |
| Composition | code | pipes | model orchestration |

The binding is the sharpest difference. A library binds to a language, so a new language means a rewrite. A CLI binds to a machine, and only serves the machine it is installed on. MCP binds to a protocol, so service and caller can sit on opposite sides of a network.

There is an economics question buried here that gets skipped. Libraries produce an M×N problem: three AI applications talking to ten internal services means thirty adapters. MCP collapses that to M+N, since each capability implements the protocol once and each host implements a client once, and thirty drops to thirteen. CLI takes a third route. It adds no adapter layer at all; it reuses a process contract the operating system has offered for fifty years, because every machine has a shell and every language can produce an executable, and the composition cost lands on the operating system itself.

## 4. Six constraints for a CLI an agent can use correctly

The gap between a CLI a person can use and one an agent uses correctly comes down to six things. A person fills gaps with context an agent does not have, and all an agent gets is the bytes sitting in stdout.

First, make machine-readable output the default and require an explicit flag for human output. Human reading habits and parser requirements run opposite: people want alignment, color, grouping, and parsers want a stable structure. Emit a small JSON envelope by default and put human formatting behind `-o text`. Get that direction backwards and every downstream tool ends up held together with regular expressions. I once maintained a build script that mixed a progress bar into stdout alongside the artifact list, which read well to a person and forced the agent consuming it to strip dozens of leading lines before every parse, until a `--json` flag let us delete all of that regex.

Second, layer the exit codes. Zero for success is uncontested. All the argument is over how to split failure. Using 1 for everything is the path of least resistance, and the price is that an agent receiving 1 has no idea what happened. The table below is enough in practice.

| Code | Type | Meaning |
|---|---|---|
| 0 | success | nothing to handle |
| 1 | business | server refused; retrying will not help |
| 2 | validation | bad arguments; change them |
| 3 | auth | not logged in or credentials expired; re-authorize |
| 4 | network | timeout or unreachable; safe to retry |
| 5 | internal | the tool itself broke; file a bug |

The value is in the retry policy. An agent seeing 3 walks through the login flow, seeing 4 backs off and retries, seeing 1 stops and reports the reason to a human. Give it nothing but 1 and it retries blindly, turning one bad argument into a string of timeouts.

Third, attach a cause to the error. A human-readable sentence is not enough. A `type` plus a `hint` tells the agent what to do next.

```json
{
  "type": "auth",
  "message": "access_token has expired",
  "hint": "run `orderctl login` first"
}
```

Fourth, anything that mutates production data needs `--dry-run`. The semantics are: run argument parsing, authentication, signing, and URL assembly to completion, then print the request that would have been sent without sending it. Agents use this for two-phase execution, previewing first, handing the key arguments to a user for confirmation, then sending the same request without the flag.

```bash
$ orderctl refund --order 20261205001 --amount 29.90 --dry-run
{"ok":true,"dry_run":true,"data":{"method":"POST",
 "url":"https://pay.internal/v1/refunds",
 "body":{"order_id":"20261205001","amount":2990}}}
$ echo $?
0
```

Fifth, be idempotent or expose an explicit idempotency key. Agents retry with less caution than people do, and a brief network hiccup is enough to trigger a resend. Refunds, orders, and message sends either need to be idempotent by construction or need an `--idempotency-key` flag so the caller decides the deduplication boundary. The hard case is the response that times out after the server already succeeded, which looks like a failure from the agent's side, becomes a second refund after the retry, and surfaces at reconciliation.

Sixth, package the manual with the program. `--help` is written for people, one line per item with field descriptions crammed together. What an agent needs is documentation it can read as a whole: which subcommand fits which situation, what constraints hold between arguments, how to recover from a failure. Ship that as `SKILL.md` files inside the package, list them through a `skills` subcommand, and print the one that matches on demand. That produces a progressive disclosure path: the agent reads a light index first, judges which entry is relevant, and only then loads that one document's body.

Once they are in place the CLI goes from an opaque box to an interface an agent can plan around. The reverse holds too: a tool that skips them can be functionally perfect and still fail constantly in an agent's hands. None of the six needs protocol support; they all live in the program's input and output design.

## 5. What a minimal MCP server looks like

Deliver the same capability over MCP and the code is not large either. With the official TypeScript SDK, a server exposing a single tool runs about thirty lines including imports and blank lines, and the business logic is one call to a function that already exists.

```ts
import { McpServer } from '@modelcontextprotocol/sdk/server/mcp.js';
import { StdioServerTransport } from '@modelcontextprotocol/sdk/server/stdio.js';
import { z } from 'zod';

const server = new McpServer({ name: 'order-service', version: '0.1.0' });

server.registerTool(
  'refund_order',
  {
    title: 'Issue a refund',
    description: 'Issue a full or partial refund for an order; amount is in cents',
    inputSchema: {
      // Order IDs are int64 in the backend and exceed JS safe integers, so pass them as strings
      orderId: z.string().regex(/^\d+$/).describe('Order ID, digits only'),
      amountCents: z.number().int().positive().describe('Refund amount in cents'),
    },
  },
  async ({ orderId, amountCents }) => {
    const r = await pay.refund(orderId, amountCents, {
      idempotencyKey: `refund-${orderId}`,
    });
    return {
      content: [{ type: 'text', text: `Refund submitted: ${r.refundId}` }],
      structuredContent: r,
    };
  }
);

await server.connect(new StdioServerTransport());
```

Two details are worth pointing out. `registerTool` is the current spelling; the older `server.tool(...)` is marked deprecated in 1.x, so code copied from older tutorials still runs and still warns, which is how I found out when I first followed the official quickstart. The return value carries `content` as text for humans and for the model, and `structuredContent` as the structured result validated against `outputSchema`. Provide both and let the client take what it needs.

For a host to find the server at all, the project root needs an `.mcp.json` naming the command that starts it. When the host loads that config, it runs the command.

```json
{
  "mcpServers": {
    "order-service": {
      "command": "node",
      "args": ["dist/order-server.js"]
    }
  }
}
```

Three lines of actual information, and they say one thing: which command starts this server. `command` plus `args` is an ordinary command line, and the host runs it the same way a shell would. That detail becomes important in section 6.

In production, a single call looks like this on the wire. The client starts with discovery to learn the versions and capabilities the server supports, and `params._meta` carries the protocol version, client info, and client capabilities.

```json
{
  "jsonrpc": "2.0",
  "id": 1,
  "method": "server/discover",
  "params": {
    "_meta": {
      "io.modelcontextprotocol/protocolVersion": "2026-07-28",
      "io.modelcontextprotocol/clientInfo": { "name": "example-client", "version": "1.0.0" },
      "io.modelcontextprotocol/clientCapabilities": { "elicitation": {} }
    }
  }
}
```

Those three fields in `_meta` are the cost and the payoff of statelessness. The cost is a few dozen bytes repeated on every request that follows. The payoff is that a server holds no connection-level state, so one process serves any number of clients and load balancing and horizontal scaling return to being ordinary web service problems. Discovery is followed by the actual call, `tools/call`, with arguments matching `inputSchema`.

```json
{
  "jsonrpc": "2.0",
  "id": 2,
  "method": "tools/call",
  "params": {
    "name": "refund_order",
    "arguments": { "orderId": "20261205001", "amountCents": 2990 },
    "_meta": { "io.modelcontextprotocol/protocolVersion": "2026-07-28" }
  }
}
```

This is far more verbose than one shell command, and it buys something a CLI cannot offer: the caller never needs to know which machine the service runs on. Start the same server with `StdioServerTransport` and it is a local child process. Swap in `StreamableHTTPServerTransport` and it is a remote service. Tool definitions and call semantics do not change by a single character.

## 6. stdio transport is just starting a child process

The ability to swap in a remote transport without touching a line of code comes from something plainer than it sounds. The spec defines exactly two transports: stdio, which runs over standard input and output, and Streamable HTTP, which runs over the network. Reading that, I assumed local use needed an implementation of its own, until the SDK source showed it spawning a child process along the same path a shell takes.

![stdio transport: the client starts a child process, exactly as a shell starts a command](/img/cli-mcp-same-process-en.png)

stdio transport forks a child process, writes JSON-RPC frames to its stdin, and reads them back from its stdout. A shell executing a command forks a child process, puts arguments in its argv, and reads results from stdout. Beyond what flows through the streams, the two are identical at the operating system level, down to how the process lifecycle is managed.

The specification has one sentence that draws the boundary cleanly: local MCP servers using the STDIO transport typically serve a single MCP client, while remote servers using Streamable HTTP typically serve many. The first half confirms the observation above. The second half marks out the territory MCP actually owns.

Three conclusions follow. First, locally, MCP and CLI are equivalent in capability, so the choice is an engineering preference rather than a functional one. Second, MCP's protocol overhead is pure expenditure in the local case, since a local server does nothing a CLI could not do while skipping a JSON-RPC layer. Third, everywhere MCP is genuinely irreplaceable is remote, and the last section goes through those places one at a time.

## 7. How much context tool definitions consume

On cost, the two sides have the problem pointing in opposite directions. MCP's structure requires tool definitions to be injected whole at session start: the client calls `tools/list` to get every tool definition, and all of it has to reach the context for the model to know what is available.

![Load everything versus load on demand](/img/cli-mcp-token-economics-en.png)

With a handful of tools this is fine. With many it becomes a fixed tax. I measured two official servers locally. The npm build of GitHub's server exposes 26 tools, and its `tools/list` response is 1,048 lines of JSON and 6,005 tokens, or 231 per tool. The filesystem server exposes only 16 tools but ships `outputSchema`, `annotations`, and `title` for each, so it costs 6,099 tokens, 381 per tool. Extrapolating linearly, a server with three-digit tool count puts twenty to thirty thousand tokens of listing into context.

Clients usually cut once more, handing the model only name, description, and input schema and discarding the rest. On the filesystem server that measured 6,099 down to 3,887, a 36 percent reduction. GitHub's already emitted only three fields, so there was nothing to cut. Put the remainder into a 128K window and twenty to thirty thousand tokens means a fifth of the budget is gone before the task starts.

Two costs do not show up on the token bill. Longer context decodes more slowly, because every generated token has to re-read the entire history, and the KV cache saves repeated computation rather than that re-read. The other is accuracy: as tools grow from dozens to hundreds, the wrong one gets picked more often, and a wrong pick costs another round, which makes the context longer still.

Public figures point the same way with more extreme numbers. ScaleKit's testing put the cost of the same operation over MCP at 17 times the CLI cost. Perplexity's CTO said MCP consumed as much as 72 percent of their context window. All of it describes one phenomenon: once tool count grows, full injection stops being affordable.

MCP has two answers. Tool Search splits tool selection into two stages, retrieving matching tools from the user's intent and sending only those into context, which the official numbers put at over 85 percent fewer tokens with no drop in selection accuracy. Programmatic tool calling goes further, exposing MCP servers as code APIs so the agent writes code to call them and intermediate results never enter context. I covered both in [Is MCP Dying?](/2026/04/03/076_mcp-future-perspective/) and will not repeat the argument here.

CLI does not have this problem, or has it in a different shape. `--help` is optional, not obligatory. An agent reads it when it does not know which subcommand exists, and reads it again if it forgets, so the cost is per use rather than per session. `SKILL.md` runs on the same logic: names and descriptions in the index are light, and the body is printed only when needed.

## 8. How many rounds one task takes

Everything above is static cost: the tools sit there and you pay for them. The real bill opens up once a task runs, and it has nothing to do with tool definitions.

Take a concrete job: find last week's failed refunds and see which error codes cluster. The server offers two tools, one that lists orders by condition and one that fetches a single order. In round one the model calls the list tool and gets back 20 order summaries, a response that measured 407 lines of JSON and 3,350 tokens, of which the model needs 20 order IDs. From round two it fetches details, 557 tokens each, five in parallel, so 20 orders take four rounds and put 11,189 tokens of order detail through the context. Round six the model summarizes into an error-code table.

Net context growth across the chain is 11,189 tokens, and the final answer accounts for 423 of them. More than ninety percent is process residue the model never looks at again, and it stays in context until the window fills or gets compacted. The same job over CLI is one pipeline, where `jq` pulls fields out of JSON and `xargs` feeds each result into the next command:

```bash
$ orderctl list --status REFUND_FAILED --since 7d --json \
  | jq -r '.items[].order_id' \
  | xargs -n 1 orderctl detail --json \
  | jq -r '.error.code' \
  | sort | uniq -c | sort -rn
     14 ACQ.BALANCE_NOT_ENOUGH
      6 ACQ.TIMEOUT
```

All ten thousand tokens of order detail flow through the pipe without a single byte reaching the model. What enters context is the command and the last two lines.

The comparison does not prove CLI is inherently faster. Six rounds are not mandated by the protocol; tool granularity produces them. Give the server a batch tool that accepts 20 IDs at once and the round count drops to two immediately. But that only packs 20 details into one response, so the same 11,189 tokens still enter context. The pressure does not fall, it changes shape. The only thing that actually keeps process residue out is refusing to route it through the model at all, which is what both programmatic tool calling and a CLI pipeline do.

## 9. Discovery is converging

The claim I hear most often is that the difference is only cost. That was my reading too, until I went through the July 2026 revision and found both sides changing the same thing. Discovery says more about where this is going than any of the cost numbers.

![Two discovery paths converging on one file](/img/cli-mcp-skill-convergence-en.png)

In the July 2026 revision, skills became an official MCP extension under `io.modelcontextprotocol/skills`, with SEP-2640, a protocol enhancement proposal, reaching Final. It defines two methods: `skills/list` for available skills and `skills/get` for metadata, with the skill body retrieved through `resources/read`. A skill itself is a directory holding a `SKILL.md` and optional supporting files, following the Agent Skills specification.

The significance is in the carrier. When the CLI side embedded `SKILL.md`, it used the filesystem. MCP introduces the same concept through the resource primitive. The directory layout matches, the `name` and `description` frontmatter matches, and so does the loading order: read the index, judge relevance, load the body. They separate only at that last step, where MCP routes the read through the host's skill-loading path and may require user approval, while a CLI has no such gate and simply reads the file.

Tool discovery gets the same answer from both forms, differing only in delivery: CLI reads from a local file, MCP reads through `resources/read`. The convergence is not a coincidence. Once tools multiply, full injection must fail, and the remaining options are retrieval-style disclosure and document-style disclosure. Retrieval-style is the Tool Search route, filtering by index and similarity. Document-style is the `SKILL.md` route, relying on the model to judge which document to read. Both end up needing the same two-stage structure of browsing an index and then reading a body, and that structure is precisely `skills/list` plus `skills/get`. The carrier can change; the loading order cannot.

## 10. Where each one cannot reach

Both forms have hard limits, and they sit in opposite directions. CLI cannot reach the cloud: a cloud agent runs in a container with no user shell, no user credential files, and no user network. Stuffing a CLI into a container to make it work means replicating the user's machine up there, and then credential sync, environment variables, and file paths all need reworking at a cost higher than exposing an HTTP endpoint directly.

CLI is also weaker on reliability. A command is one line of string, and the model has to splice arguments into it, which turns quotes, backslashes, and spaces into hazards. A path with a space needs the whole argument quoted, an argument containing quotes needs escaping, and passing JSON as an argument stacks escape layers. Get one of those wrong and the shell splits the command in half, with an error that rarely matches the real cause, costing the model another round to localize. MCP sidesteps the whole class with structured arguments, where a field is a field and a value is a value.

A further set of services offers no command line at all, just a web UI and an API. Those abilities either go through MCP or need a wrapper someone has to write, and the wrapper is worth costing out before committing.

MCP cannot reach high-frequency mechanical work. One `tools/call` involves model judgment, argument generation, and result write-back, each a complete inference round trip. A task needing thousands of iterations, such as renaming a hundred thousand records or running multiple filtering passes over logs, becomes unaffordable over MCP. A CLI takes that same work from thousands of rounds down to one.

The gray area in between is expanding. MCP's programmatic tool calling lets agents write batched code, effectively moving loops out of inference. CLI output grows more standard as `--json` becomes the norm and error structures grow regular, effectively moving toward a structured protocol. Each is learning the other's strengths, and the direction they are converging on is the two-stage structure from section 9.

When choosing, I ask three questions. Does this capability need to be called from the cloud? If yes, use MCP, otherwise keep going. Is it used a few times a day or a few thousand times an hour? High frequency means CLI. Will teams who know nothing about your code integrate against it? If so, put MCP and its protocol on the table, and if it is only for your own people, a well-designed CLI is the cheapest correct answer. My own projects keep both, with local tooling entirely on CLI and only the externally exposed capabilities wrapped as MCP servers.

CLI wins on the economics of a single call; MCP wins on the availability of an interface. The first leans on a process contract unchanged in fifty years, the second on writing version, capability, discovery, and authorization into the message itself. They will coexist for a long time, because their optimization targets were never the same to begin with.
