---
title: "Learning and Using Orca"
date: 2026-12-21
categories: AI
tags: [Orca, AI Coding, Multi-Agent]
lang: en
---

My machine has collected more and more AI coding tools: Claude Code, Codex, DeepSeek Harness and WorkBuddy. Yet I still opened one terminal and talked to one agent at a time. The other tools sat unused, and while an agent worked, I waited. Then I installed Orca, opened it, and had no idea where to start.

[Orca](https://github.com/stablyai/orca) is a free, open-source desktop app that writes no code itself and ships no model; it only runs several AI coding agents (Claude Code, Codex and others) side by side. Its core idea is to give every task its own isolated working copy, let several agents change code in parallel, and let you review, comment and merge from one window. It suits people who already use CLI agents and often want to push several things forward at once; with one agent on one task at a time, the gain is small.

So I took a small project and ran Orca end to end, from installation to cleanup, in December 2026 with Orca 1.4.315 on macOS. Orca ships updates quickly, so details of the UI may differ from what you see. The screenshots show Orca's Chinese UI while the text uses the labels from its English UI; red boxes and numbers mark what the text refers to, and quoted prompts are translated from the Chinese I typed. This guide follows the order a first-time user would go through:

| Section | What it covers | Recommendation |
|---|---|---|
| 1–2 | Key terms, which tools Orca can manage, how models fit in | Read first |
| 3 | Installation and setup | Read first |
| 4 | One task end to end: from worktree to commit | Read and follow along |
| 5 | Going further: parallel agents, built-in browser, agents orchestrating agents | Optional |
| 6 | Wrapping up: merging, conflicts and cleanup | Read; the step people skip |
| 7–8 | Cost and security | Read |
| 9–12 | Orca vs. a few terminal windows, other features, FAQ, summary | As needed |

<!-- more -->

---

## 1. Key terms

| Term | In one sentence |
|---|---|
| **Agent** | An AI coding assistant that can read code, edit files and run commands on its own, such as Claude Code or Codex. Most run in a terminal |
| **Model** | The LLM that does the actual reasoning behind an agent, such as Claude, GPT or DeepSeek. One agent can be pointed at different models |
| **CLI** | A command-line program you use by typing commands in a terminal |
| **Git repository** | A project folder under git version control. Orca's worktrees are built on git, so your project must be a git repo |
| **Branch** | An independent line of changes. Changes on a branch don't affect the main line (usually `main`) until you merge them |
| **Worktree** | A second working copy of the same repository, checked out to its own branch in its own folder. Give each agent its own worktree and they never step on each other |
| **Diff** | The before/after comparison of a change: red lines removed, green lines added |
| **Stage** | Select which changes go into the next commit. Stage first, then commit |
| **Commit** | Save a set of changes as one entry in the history |
| **Merge** | Bring a branch's changes into the main line |
| **Conflict** | Two branches changed the same lines, so git can't decide which version wins; a person (or an agent) has to resolve it |
| **PR** (pull request) | A request on GitHub and similar platforms to merge a branch, so others can review it |
| **Chat mode / terminal mode** | The two ways to talk to an agent in Orca. Chat mode is a graphical conversation view; terminal mode is the agent's own CLI (see Section 5.4) |
| **Token** | The unit models use to meter usage and billing, roughly a short chunk of text. Both your messages and the agent's replies count |

Here is where Orca sits:

![Where Orca sits](/img/00-architecture-en.png)

You assign tasks and make the calls. Orca creates worktrees, lays out the windows, collects the diffs, and can even let agents delegate to other agents. The agents write the code, and each agent decides which model it uses.

## 2. Which tools can it manage?

Orca's own rule of thumb: **any agent that runs in a terminal can run in Orca.** Open **Settings → Agents** to see the agents it detected on your machine:

![Installed agents](/img/01-agents-installed.png)

Scroll down and there are 43 more under **Available to install** (OpenCode, Grok, GitHub Copilot, Cursor, Gemini, and more). Install the corresponding CLI and they work too:

![Agents available to install](/img/02-agents-available.png)

Here is how the tools on my machine fared:

| Tool | Managed by Orca? | Notes |
|---|---|---|
| Claude Code | ✅ Yes | The default agent. Tested in chat mode (I didn't test terminal mode separately) |
| Codex | ✅ Yes | Reuses the account Codex is already signed in with |
| DeepSeek Harness | ⚠️ Chat mode only | Terminal mode needs extra configuration; see the FAQ in Section 11 |
| WorkBuddy | ❌ No | It's a GUI-only desktop app with no CLI, so it doesn't meet Orca's basic requirement for an agent |

**How do models fit in?** **Orca doesn't manage models; each agent brings its own.** Orca only launches the agent, and whatever model the agent normally uses is the model it uses inside Orca.

So to switch models, you change the agent's configuration. (If you don't plan to switch models, skip ahead to Section 3.) Claude Code, for example, can talk to any Anthropic-compatible API endpoint, such as a local model proxy or a third-party model provider, through `~/.claude/settings.json`. Create the file if it doesn't exist; if it does, add these keys to the existing `env` block:

```json
{
  "env": {
    "ANTHROPIC_BASE_URL": "<API endpoint>",
    "ANTHROPIC_AUTH_TOKEN": "<API key from the provider>",
    "ANTHROPIC_MODEL": "<model name>"
  }
}
```

If the provider only serves one or two models, also set `ANTHROPIC_DEFAULT_SONNET_MODEL`, `ANTHROPIC_DEFAULT_OPUS_MODEL` and `ANTHROPIC_DEFAULT_HAIKU_MODEL` to models it supports. Claude Code switches between these tiers automatically in different situations, and requests fail if the provider doesn't have the model. The new settings only apply to Claude Code sessions started afterwards.

That's exactly what I did: I pointed Claude Code at a local model proxy backed by DeepSeek. I didn't change a single setting in Orca, and the "Claude" it launched ran on DeepSeek V4.1 Flash.

Inside Orca, the model picker at the bottom of the chat box lets you switch the agent or the model for the current conversation: ① the left column lists agents, ② the right side lists that agent's models, and ③ the slider at the bottom sets the **reasoning effort** (higher means the model thinks longer: slower and more expensive):

![Agent and model picker](/img/07-model-picker.png)

Codex uses the ChatGPT account it's signed in with (GPT-6-Luna), and DeepSeek Harness uses the DeepSeek model it's configured with. **Settings → AI Provider Accounts** shows usage for each provider. You can add several accounts per provider and have Orca **switch accounts automatically** when one runs out of quota (currently in beta):

![AI provider accounts and usage](/img/03-ai-accounts.png)

## 3. Installation and setup

### 3.1 Prerequisites

Before you open Orca, check the following:

1. **Git is installed.** Open a terminal (on macOS, press ⌘ Space and search for Terminal) and run `git --version`. If it prints a version, you're set.
2. **At least one agent is installed and signed in**, for example Claude Code or Codex. **Run it once in a regular terminal first** (`claude` or `codex`) and make sure you can chat with it. Orca just launches these tools; if one doesn't run on its own, it won't run in Orca either.
3. **Your project is a git repository.** Worktrees, diffs and commits all depend on git. If it isn't one yet, run:

   ```bash
   cd <your project folder>
   git init
   git add -A
   git commit -m "init"
   ```

   If the last step says `Please tell me who you are`, git has no identity configured on this machine. Run `git config --global user.name "Your Name"` and `git config --global user.email "you@example.com"`, then commit again.
4. (Optional) To follow along with the demo project, you also need Node.js 18+ (for the tests) and python3 (to serve the page locally).

### 3.2 Download and install

Download from [orca.dev/download](https://orca.dev/download) or the GitHub [Releases page](https://github.com/stablyai/orca/releases). There are builds for macOS, Windows and Linux; install and open it like any other app.

**UI language:** you can change it under **Settings → Appearance → Language**. My screenshots use the Chinese UI.

### 3.3 (Optional) Use the `orca` command in your own terminal

The `orca` command already works in Orca's built-in terminals. To use it in your system terminal (or iTerm and the like), go to **Settings → General → Command line** and turn on **orca in other terminals**:

![orca in other terminals](/img/28-settings-cli.png)

On macOS this creates the `/usr/local/bin/orca` shim. It needs administrator rights, so you may be asked for your password. Then run `orca status` in a terminal; if it reports that Orca is running, you're done.

You can follow this whole guide in the GUI without the CLI. Only Section 5.2 needs one command, and you can type it in Orca's built-in terminal. The full CLI reference is in Appendix A.

### 3.4 Set permissions first

**I strongly recommend doing this before you hand out your first task.** By default, Orca launches agents with **Full access**, meaning an agent can run any command and edit any file without asking. You can change this under **Settings → Agents → New agents → Permissions**. **For beginners, choose Ask for approval.** The agent then shows an approval card in the chat before each command; check what it wants to do and click **Allow**. Section 8 covers the four levels and what the approval card looks like.

### 3.5 Prepare a practice project

Start with a small project rather than your company's production codebase. I prepared a tiny tip calculator with just a few files and left three known issues in its README:

1. Entering 0 people shows `Infinity`;
2. The result isn't rounded to two decimal places;
3. There's no dark mode.

To follow along, save the script in Appendix B as `create-demo-en.sh` and run:

```bash
bash create-demo-en.sh
```

It creates a `tip-calculator` folder in the current directory containing the demo project, already initialized as a git repository. (My run used a Chinese version of the same project, which is why the screenshots show Chinese text and amounts in Chinese yuan, `¥`.)

## 4. One task end to end: from worktree to commit

Here is the full lifecycle of a task in Orca:

![The full lifecycle of a task](/img/00-lifecycle-en.png)

When the agent finishes editing, you're only halfway there. This section walks through steps 1–4; steps 5–6 (merge and cleanup) get their own section, Section 6.

> Note: in my actual run, three worktrees ran in parallel (covered in Section 5). This section follows just one task, **Codex fixing issue 2 (no rounding to two decimals)**, from assignment through rework. The screenshots for "Create worktree" and "Commit" come from the other worktrees; the steps are identical.

### 4.1 Add your project

The first time you open Orca, you get an empty welcome screen. Click ① **Add Project** and pick your project folder (for example the `tip-calculator` you just created). Later you can also click the + next to **Projects** in the left sidebar.

![Welcome screen](/img/04-welcome.jpg)

Once added, the project shows a `main` entry in the left sidebar. **That entry is your original project folder itself.** New worktrees appear under it, and that's also where they get merged back.

### 4.2 Create a worktree

Press ⌘N (Ctrl+N on Windows/Linux) to create a worktree: ① give it a name; ② pick an agent; ③ click **Create**. To follow along, name it `round-two-decimals` and pick Codex (no Codex? pick Claude; the task stays the same). That's exactly what the screenshot shows. You can also create a worktree from a GitHub issue, a PR or an existing branch.

![Create a worktree](/img/05-create-worktree.png)

A few seconds later the worktree is ready: `round-two-decimals` appears in the left sidebar (red box), the middle pane is the chat with the agent, and the right pane is the file tree.

![The worktree is ready](/img/06-worktree-ready.png)

The first time you create a worktree, Orca also detects `npm install` from `package.json` and offers to save it as a **setup script**. Once saved, it runs automatically every time a worktree is created, so each new worktree is ready to run. The demo project has no dependencies, so it doesn't matter here; for real projects, save it. If you dismissed the prompt, you can fill it in any time under **Settings → Project Settings → your project → Hooks & cleanup** (red box):

![Setup script](/img/06b-setup-script.png)

Keep in mind that **worktrees don't live in your original project folder.** By default they go to `~/orca/workspaces/<project>/<worktree>`, and branch names are prefixed with your git username. Don't go looking for the files in your original directory.

### 4.3 Put the agent to work

In Codex's worktree, `round-two-decimals`, I typed this task into the chat box in the middle and pressed Enter:

> Known issue 2 in the README: the result isn't rounded to two decimal places. Change app.js so the per-person amount shows two decimals with a ¥ sign (e.g. ¥57.50), and mark issue 2 as fixed in the README. Run npm test when you're done. Don't commit.

Codex was done in 41 seconds: it changed `app.js` and `README.md`, the tests passed, and nothing was committed.

How do you know it's done? While an agent works, a spinner shows next to its worktree in the left sidebar, and the send button in the bottom-right of the chat box turns into a stop button ■. When it finishes, the spinner stops and the stop button turns back into send. If it needs your input, the sidebar shows a **Needs you** badge.

![Codex finished the task](/img/11-codex-done.jpg)

Short as it is, the prompt has all five parts of a good task, so you can reuse it as a template:

| Part | In this prompt | Why it matters |
|---|---|---|
| Context | "Known issue 2 in the README: the result isn't rounded to two decimal places" | Tells the agent what problem to solve |
| Requirement | "Two decimals with a ¥ sign (e.g. ¥57.50)" | Gives a concrete target; an example helps |
| Scope | "Change app.js… mark it in the README…" | Limits which files change. Critical when running in parallel because it reduces conflicts (see Section 6.3) |
| Acceptance check | "Run npm test when you're done" | Lets the agent verify its own work |
| Boundary | "Don't commit" | Leaves the commit decision to you, after review |

### 4.4 Review the change and send feedback to the agent

When the agent says it's done, you still have to look. **Review is the most important job you have in this whole workflow.**

Click the **Source control** icon at the top of the right panel (top red box) to see which files changed in this worktree (bottom red box):

![Source control panel](/img/11b-source-control.jpg)

Open `app.js` to get a standard diff view:

![Diff view](/img/12-diff.jpg)

When I read a diff, I check three things in order:

1. **Is the scope right?** Are all changed files expected, or did it also touch unrelated code?
2. **Did the tests run?** The agent's reply usually reports test results; if not, ask it to run them.
3. **Is the implementation reasonable?** Here Codex appended `toFixed(2)` right on the output line. The result is correct, but the formatting logic is hard-coded in UI code, so any other place that displays money would have to repeat it.

If something bothers you, you don't need to go back to the chat and describe the location in a long message. ① Hover over the line and a small "+" appears next to the line number; click it. ② Write your comment in the box that opens. My comment: format the amount with `Intl.NumberFormat`, extract it into a function in `tip.js`, and add a test.

![Writing an inline comment](/img/13-annotate.jpg)

Once the comment is written, ① a **Send 1 comment** button appears at the top; ② you can send it to the original Codex session or to a new agent:

![Sending the comment](/img/14-send-annotation.jpg)

I sent it to the original session. The message Codex received included the file name, the line number and my comment. In under a minute it added a `formatCNY` function to `tip.js` along with a test (its reply is in the red box):

![Rework based on the comment](/img/15-codex-rework.jpg)

Inline comments carry the file and line automatically, and you can batch several before sending, much like reviewing a PR on GitHub. In my view, this is Orca's most useful feature.

### 4.5 Commit

Once you're happy with the review, commit. In the source control panel on the right, click **Stage All**, then click the ✨ button in the commit message box (**Generate commit message with AI**).

> **Note:** ✨ does nothing until something is staged. My first click did nothing for exactly that reason.

The first time you click ✨, a settings dialog asks which agent should write commit messages and what prompt template to use (it can reference variables such as `{branch}` and `{stagedPatch}`). Keep the defaults and click **Generate**:

![Commit message generation settings](/img/20-commit-dialog.jpg)

① Click ✨; ② the generated message is well formed, with a subject line and bullet points. If it looks right, click **Commit** (this screenshot is from the dark-mode worktree):

![AI-generated commit message](/img/21-commit-message.jpg)

That completes the build phase of one task. The change is committed on the worktree's own branch, **but it isn't on `main` yet.** Section 6 covers merging it back and dealing with worktrees you no longer need.

(In my run, I only committed through the UI in the dark-mode worktree. Commits for Codex's and the other worktrees are handled together in Section 6.)

### 4.6 When an agent goes off the rails

**Stop it:** while an agent is working, the send button in the bottom-right of the chat box turns into a stop button ■. Click it to stop the agent:

![The stop button while the agent runs](/img/37-stop-button.png)

After it stops, the transcript shows **Interrupted after …**. The session is still alive, so you can give it new instructions:

![Interrupted after clicking stop](/img/38-interrupted.png)

**Undo it:** if it has already made a mess, the easiest fix is to delete the worktree (see Section 6.4). The changes only exist in that worktree and `main` is untouched, which is the whole point of worktrees. Before deleting, Orca checks for uncommitted changes; confirm you want to discard them and delete. You can also just tell the agent in the chat to revert everything it just changed.

## 5. Going further: several agents at once

Once a single task works, you can run several at once. This is Orca's main selling point.

### 5.1 Three bugs, three agents

Section 4 only followed Codex fixing issue 2. In fact I dispatched all three issues at the same time: Claude on issue 1, Codex on issue 2, and DeepSeek Harness on issue 3 (dark mode). You just repeat Section 4.2 with a different agent and a different task each time. I created the first one in the GUI with ⌘N and the other two with the CLI (commands in Appendix A); the result is the same.

Three worktrees appeared in the left sidebar right away (red box). The small icon next to each shows which agent runs there and whether it's still working:

![Three worktrees in parallel](/img/08-parallel.jpg)

DeepSeek Harness working on dark mode in its own worktree:

![DeepSeek Harness at work](/img/10-dsh-chat.jpg)

All three agents finished within a minute (Claude 23 s, Codex 41 s, DeepSeek Harness 46 s). Each worktree is a separate branch, so the changes don't interfere with each other. Afterwards I ran `npm test` in every worktree, and all passed.

> **Heads-up:** changes are isolated while agents work, but they can still conflict at merge time. Here, Claude and Codex both changed the same line in `app.js`, and sure enough the merge conflicted. Section 6 covers how to resolve and avoid this.

**What should you run in parallel?**

- **Good fits:** unrelated bugs, documentation, tests, small independent features;
- **Poor fits:** tasks that touch the same code (they'll conflict at merge time) and tasks that depend on each other's results;
- **How many:** two or three is plenty at first. The real bottleneck is you. An agent finishes in a minute, but reviewing its diff properly takes you several. Run too many and unreviewed changes just pile up.

### 5.2 The built-in browser and Design Mode

Dark mode is a front-end change; you have to see it to know it's right. Orca has a built-in browser: click the + in the tab bar, choose the browser icon (red box), and enter a URL. The same menu opens terminals and files, or starts another agent. The screenshot was taken in `main`, but the menu is the same in every worktree:

![New tab menu](/img/30-new-tab-menu.png)

To see the page, you first need a local server. In the dark-mode worktree, click + to open a terminal (it opens in that worktree's folder), run `npm start`, then open `http://localhost:5173` in the built-in browser. My screenshot uses port 5174, which works the same. If several worktrees run servers at once, each needs its own port.

I opened the page in a split on the right: chat with the agent on the left, the live page on the right:

![Split view: chat + browser](/img/16-split-browser.jpg)

DeepSeek Harness implemented dark mode with `prefers-color-scheme`, so to see it, the browser has to think the OS is in dark mode. In that Orca terminal I ran `orca set media --color-scheme dark`. It only affects Orca's built-in browser and leaves your system settings alone. (The browser menu also has an **Appearance** option, which I didn't try.)

Next, **Design Mode**: ① click the markup button to the right of the address bar; ② hover over any element and it gets highlighted along with its dimensions:

![Selecting an element in Design Mode](/img/17-design-hover.jpg)

Click it and Orca copies the element's HTML, computed styles, DOM path and more. Paste that into the chat and add one line: "In dark mode, make this button pill-shaped and full card width."

![Element context pasted into the chat](/img/18-design-paste.jpg)

DeepSeek Harness was done in 12 seconds. After a refresh, the button was pill-shaped (red box):

![Design Mode result](/img/19-design-result.jpg)

Design Mode removes the "describe it" step. Instead of explaining "the blue button in the middle of the page", you hand the agent the element itself, with its styles and position, and it won't edit the wrong one.

### 5.3 Orchestration: agents directing agents

So far I've been assigning all the work myself. Orca can hand that job to an agent too.

I started a Claude session in `main` to act as the **coordinator**: ① select `main` in the left sidebar; ② click the + in the tab bar; ③ choose Claude from the menu:

![Starting an agent in main](/img/35-main-new-agent.png)

> **Note:** `main` is your original project folder. An agent started there has no isolation and edits your actual files. Use agents in `main` for coordination and merging, and leave actual code changes to agents in worktrees.

The `/orchestration` at the start of the prompt below is a **skill** that Orca installs into Claude Code. It teaches the agent how to drive Orca: create worktrees, dispatch workers and collect their results. You manage it under **Settings → General → Orca skill for agents** (visible in the screenshot in Section 3.3):

> /orchestration You are the coordinator. Use Orca orchestration to dispatch the two independent tasks below to two workers in parallel, and give me a summary once both are done. Task A (use codex): add a JSDoc comment to the perPerson function in tip.js. Task B (use claude): add a "How to run" section at the end of README.md covering npm test and npm start. Each worker works in its own new worktree. Neither should commit.

It first wrote two task briefs, then called Orca to create two worktrees (`tip-jsdoc` and `readme-run`) and launched Codex and Claude in them. ① The two child worktrees appear under `main` in the left sidebar; ② the chat shows **2 running**:

![The coordinator dispatches two workers](/img/22-orchestration-dispatch.jpg)

Once both workers finished, the coordinator checked their changes and returned a summary:

![The coordinator's summary](/img/23-orchestration-report.jpg)

Note that I deliberately picked **two tasks that touch different files** (one only `tip.js`, the other only `README.md`), so they can't conflict with each other.

**Settings → Orchestration** lets you set the **worker nesting limit**, whether to **auto-close finished workers**, and more. The bottom of the page lists typical patterns, such as splitting a large change into smaller PRs or running a staged workflow:

![Orchestration settings](/img/27-settings-orchestration.png)

**Dispatch manually or orchestrate?** With two or three tasks and a wish to control each step, opening worktrees yourself as in Section 5.1 is more transparent. When a task splits into several pieces and you don't want to babysit them, a coordinator saves effort. The cost is one extra coordinator session, and the split is only as good as the brief you give the coordinator; the five-part task table above applies here too.

### 5.4 Switch between chat and terminal at any time

Chat mode shows the list of changed files and images, and works with inline comments. Terminal mode is the agent's native CLI, so its slash commands (shortcuts that start with /, such as `/help`) and keyboard shortcuts all work. Orca supports both and lets you switch mid-session.

Click the terminal icon in the top-right of the chat pane (red box):

![Terminal icon in the chat header](/img/24a-chat-terminal-icon.png)

Orca forks the current session into a Codex CLI session (a copy of the conversation that continues in the terminal). The earlier conversation and the changed files carry over, and so do the test runs:

![Chat switched to the terminal](/img/24-chat-to-terminal.jpg)

To open an agent in terminal mode by default, change **Settings → Agents → Agents open in**.

## 6. Wrapping up: merging, conflicts and cleanup

At the end of the previous section, my demo project had five worktrees (three from Section 5, plus the two from orchestration). All the changes still lived in their worktrees, and not a single line of `main` had changed. **If you close Orca at this point, it's as if nothing happened.** This section covers the wrap-up.

### 6.1 Commit each worktree first

Because every task said "Don't commit", only the dark-mode worktree had been committed (Section 4.5); the other four still had uncommitted changes. **Uncommitted changes can't be merged**, so step one is to commit them.

In the GUI, that's the Section 4.5 routine in each worktree: stage → ✨ generate a commit message → commit. To save time, I committed the other four from a terminal with git (`<worktree path>` is the `~/orca/workspaces/<project>/<worktree>` path from Section 4.2):

```bash
git -C <worktree path> add -A
git -C <worktree path> commit -m "<commit message>"
```

### 6.2 Merge back into main

This time I let an agent do the merge. In the Claude session in `main` (see Section 5.3 for how to start one), I sent:

> Merge these 5 branches into main, in order: (the 5 branch names). Run npm test after each merge. If there's a conflict, first tell me where and why, then resolve it so both sides' functionality is kept. Give me a summary of the merge results at the end.

(You can find each branch name at the top of the worktree's source control panel. The format is `<your git username>/<worktree name>`, for example `<your git username>/fix-zero-people`.)

39 seconds later the agent returned a summary table. One of the five branches conflicted (top red box), and below it the agent explained the cause and how it resolved it (bottom red box):

![Merge summary](/img/31-merge-summary.jpg)

This is a textbook conflict. Claude, fixing the zero-people issue, rewrote the line that displays the result to show an error message; Codex, fixing the rounding issue, rewrote the same line to format the amount. **Both changed the same line of `app.js`**, so git couldn't choose. The agent kept both: format first, and show the error message on failure. The test file had a similar situation (both branches appended tests at the end of the file), and the agent kept both sets.

After the merge I verified it myself: all five branches were merged into `main`, no conflict markers remained, and all 9 tests passed.

> **Always double-check.** The agent resolved the conflict on its own judgment and may have misread your intent. At minimum, run the tests after merging and look at the page.

If you'd rather merge yourself, use git in a terminal (`main` is your original project folder):

```bash
cd <your project directory>
git checkout main
git merge <branch name>     # on conflict, git lists the files; fix them, then git add and git commit
```

### 6.3 How to get fewer conflicts

**Git decides whether there's a conflict by whether both sides changed the same lines.** Look at the summary table above:

- `tip-jsdoc` added a comment to `tip.js`, and `fix-zero-people` also changed `tip.js` (input validation), but in different places, so git merged them automatically;
- `fix-zero-people` and `round-two-decimals` both changed **the same line** in `app.js` that displays the result, and that's what conflicted.

Some takeaways:

1. **When splitting work, have each agent change different code.** Different files are safest; different functions in the same file usually merge cleanly too.
2. **If several tasks must change the same code, don't run them in parallel; do them one after another.** Create the next worktree from the merged `main`. Issues 1 and 2 here both had to change the result line, so they were better done sequentially.
3. **Merge order matters.** Merge small, foundational branches first, then the ones that build on them.
4. **Don't keep worktrees around for long.** The more `main` moves, the likelier a conflict.

### 6.4 Delete worktrees you're done with

After merging, the worktrees have served their purpose. Leaving them around clutters the sidebar and takes disk space.

Right-click a worktree in the left sidebar and choose **Delete**. I took this context-menu screenshot later, which is why only one worktree is left in the sidebar:

![Worktree context menu](/img/32a-worktree-menu.png)

Orca first checks for uncommitted changes. The confirmation below is from when I deleted `tip-jsdoc`: it shows **No uncommitted changes**, so deleting is safe. It also notes that merged branches are deleted together with the worktree:

![Delete confirmation](/img/32-delete-confirm.jpg)

I deleted the first one in the GUI and the remaining four with `orca worktree rm`. With everything cleaned up, only `main` remains in the sidebar (red box), back to a clean state:

![After cleanup](/img/33-after-cleanup.jpg)

> **One difference:** deleting a worktree in the GUI also deletes its merged branch; `orca worktree rm` keeps the branch, so you need to remove it yourself with `git branch -d <branch name>`.

## 7. Cost: parallel means multiplied spend

Orca itself is free and open source (MIT license). **What costs money is the model behind each agent.**

This is easy to forget when running in parallel:

- Three agents working at once burn roughly three times the tokens or subscription quota;
- With orchestration, the coordinator dispatches workers, and each worker is a separate agent session;
- Every round of review, rework and merging an agent does consumes quota.

**Settings → Usage & accounts** shows these stats (red box). By the time I took the screenshot, I had spawned 18 agents, with about 7 minutes of total agent working time:

![Usage stats](/img/34-usage.png)

A few suggestions:

1. **Don't start with too many at once.** Run two or three in parallel and scale up once you're comfortable.
2. **Use cheaper models for simple tasks.** Comments and docs don't need the strongest model. Switch in the model picker at the bottom of the chat box.
3. **Turn on token tracking.** Further down the usage page, you can enable token tracking for Claude, Codex and others; it scans local logs and totals token usage per provider.
4. **To see how much subscription quota is left**, check **Settings → AI Provider Accounts** (screenshot in Section 2).

## 8. Security: how to set permissions

As mentioned earlier, Orca gives agents **Full access** by default. Concretely, it launches Claude with `--dangerously-skip-permissions` and Codex with `--dangerously-bypass-approvals-and-sandbox`. Both flags say "dangerously" for a reason: the agent runs commands and edits or deletes files without asking you.

My whole test ran with the default Full access because it was a throwaway project, which is why the agents in the earlier screenshots never asked before acting. I don't recommend this for real work.

**Settings → Agents → New agents → Permissions** has four levels:

![The four permission levels](/img/29-permissions.png)

| Level | What it does | When to use it |
|---|---|---|
| Ask for approval | The agent asks before every command or file edit | First-time use, real projects, unfamiliar code |
| Approve for me | Described in the UI as "Reviews approval requests for you", so you don't confirm each one (I didn't test its review rules in depth) | You want fewer interruptions without giving up all control |
| Full access | Never asks, just runs (the default) | Practice projects, isolated test environments |
| Each agent's own settings | Orca doesn't manage permissions; each agent (Claude Code, Codex, …) uses its own configuration | You already have permission rules set up in the agent |

Switching to Ask for approval also changes the launch flags shown on the same settings page: Claude gets `--permission-mode default`, and Codex gets `-a on-request -s read-only` (ask for approval when needed, read-only sandbox by default).

**What does Ask for approval look like in practice?** I started Claude in `main` and asked it to run `npm test`. It paused right before executing: ① the left sidebar shows a **Needs you** badge; ② the chat box is replaced by an approval card showing the tool (Bash), what it's for (running the test suite) and the exact command:

![Approval card](/img/36-approval-prompt.png)

The card has three buttons at the bottom:

- **Deny**: the step doesn't run. The agent tells you it couldn't proceed and asks what to do next;
- **Allow for this session**: approve now, and don't ask again for the same kind of action in this session;
- **Allow** (or press Enter): approve this one request only.

The input on the left (**Or tell Claude what to do instead…**) lets you redirect the agent. The × in the top-right cancels this request.

I also hit a real example during testing. I asked Claude to explain a few files, and it (running on a DeepSeek model) guessed the project path wrong and tried to read outside the project folder. The card's reason field said "Path is outside allowed working directories". I cancelled, and nothing was read. Under Full access, that read would simply have happened.

My recommendations:

1. **Start with Ask for approval.** You'll click a few more times, but you see every step the agent takes, which is also a great way to learn how it works.
2. **Avoid Full access when**: the project contains secrets, passwords or certificates; it's connected to production databases or servers; or your machine holds important data that isn't backed up.
3. **Worktrees isolate code, not your machine.** A worktree only keeps agents' code changes apart. The agent can still access other files on your computer and run any command. Don't treat it as a sandbox.
4. You can also set permissions per agent further down the same settings page.

## 9. How is this different from opening a few terminal windows?

That was my first question too: if I open three terminals and run Claude Code in each, isn't that parallel too?

Here's how they compare:

| | A few terminal windows | Orca |
|---|---|---|
| Isolation | All agents edit the same folder and can overwrite each other; isolation means creating worktrees and managing branches yourself | Every task gets its own worktree and branch automatically |
| Progress | Switch back and forth between windows | The sidebar shows at a glance who's working and who's done |
| Review | Run `git diff` yourself and describe locations by hand | Graphical diffs, with inline comments sent straight back to the agent |
| Page preview | A separate browser; elements described in words | Built-in browser; click an element and send it to the agent |
| Collaboration | Agents don't know about each other | Agents can delegate to other agents and summarize the results |
| Wrap-up | Merge and delete worktrees yourself | Let an agent merge; deletion checks for uncommitted changes first |

In short, **a few terminals solve "running at the same time"; Orca solves "managing things once they're running at the same time."** If you only go parallel occasionally, terminals are plenty. If you do it all the time, Orca saves a lot of context switching and manual steps.

## 10. Other features

**⌘K quick jump.** Once you have many projects and worktrees, this shortcut takes you straight to any chat, terminal or workspace.

![Quick jump](/img/25-quick-open.png)

**Automations.** You can schedule tasks for agents, such as a daily review of the day's code changes or a weekday check of dependencies and failing tests. Orca ships a few templates (Weekday repo audit, Release readiness, Daily change review, Hourly queue check). Scheduled tasks run automatically and keep consuming quota, so I only looked at the creation form and didn't create one:

![Creating an automation](/img/26-automation.png)

**Suggested next steps.** After an agent finishes, the chat box sometimes shows a grayed-out suggestion that you can accept with Tab. Don't accept it on reflex when running in parallel, though. After fixing issue 2, Codex suggested "Please also fix the zero-people validation from issue 1", but Claude was already fixing issue 1 in another worktree. Accepting it would have duplicated work and added another merge conflict.

**What I didn't test.** Remote execution (SSH hosts, a remote Orca server, so agents keep running with your laptop closed), the mobile app (push notifications when an agent needs you), Bots (mention it in Slack, Linear or GitHub to fix a bug), the task board (browse GitHub/Linear PRs and issues), and publishing branches and opening PRs. All of these need a signed-in account or an external service, so they're out of scope here.

## 11. FAQ

**Q1: I installed an agent, but Orca doesn't show it.**

First run its command in a regular terminal (for example `claude` or `codex`) to make sure it works. If it does, go to **Settings → Agents** and click **Refresh** next to **Installed**. If that doesn't help, quit Orca completely and reopen it.

If you just installed the agent or just changed environment variables (such as `PATH`), you also need to restart Orca before it picks them up.

**Q2: The bottom-left corner keeps saying the Orca update failed.**

I saw that the whole time as well. It only means the update check failed; everything else works. It's common on restricted networks or behind a proxy. To update, download the new version from the website or GitHub Releases and install it over the old one.

**Q3: DeepSeek Harness fails in terminal mode.**

Orca launches it with the `dsh-tui` command by default, but that command isn't on my `PATH`, and my DeepSeek Harness has no matching tui profile (only acp, desktop and web), so it failed:

![DeepSeek Harness terminal-mode error](/img/09-dsh-terminal-error.jpg)

The easiest fix is chat mode, which runs `dsh --profile acp` and works out of the box. For terminal mode, enter the full path to the executable under **Settings → Agents → DeepSeek Harness** and make sure the matching profile exists. The same approach applies when other agents fail with "command not found".

**Q4: Where are the files the agent changed? I can't find them in my project folder.**

They're in the worktree, not your original project folder. The default path is `~/orca/workspaces/<project>/<worktree>`. The changes show up in your original folder only after they're merged into `main`.

**Q5: Searching old chats finds nothing.**

Full-text session search is off by default. Turn on **Agent Session Search** under **Settings → Privacy & security**.

**Q6: Can I run several agents in one worktree?**

Yes. In the worktree, click the + in the tab bar and pick an agent (see the screenshot in Section 5.3). But they edit the same copy of the code and can overwrite each other, so as a rule, keep one working agent per worktree.

## 12. Summary

After a full lap, my take is that **Orca turns "one person chatting with one AI to write code" into "one person leading a small team of AI agents."**

- **The three features most worth trying:** parallel worktrees, inline comments sent back to the agent, and Design Mode;
- **The three things most often overlooked:** merging and cleaning up at the end, parallel runs multiplying your spend, and Full access being the default;
- **How to start:** on a small project, take one agent through the whole loop (create worktree → work → review → commit → merge → delete) before adding more in parallel.

So, with a pile of AI coding agents installed, how do you use them together? Orca's answer is to give each one its own worktree to work in parallel while you assign, review and merge. It can take over any agent that runs in a terminal, and models stay configured in the agents themselves. GUI-only apps like WorkBuddy are outside its reach.

---

## Appendix A: CLI cheat sheet

Most of the steps above can also be done from the CLI (inline comments and Design Mode are still easier in the GUI). The CLI is faster if you like typing commands, and it's what makes agents directing agents possible: agents drive Orca through these same commands. `orca --help` lists over four hundred commands; here are the ones used in this guide:

```bash
# Status
orca status                          # check whether Orca is running
orca agent installed                 # list the agents available on this machine

# Projects and worktrees
orca repo add --path <project path>                       # add a project
orca worktree create --repo name:<project> --name <worktree> \
  --agent <agent> --surface chat --prompt "<task>"        # create a worktree and assign a task
orca agent launch --worktree name:<worktree> --agent <agent> --prompt "<task>"   # start another agent in an existing worktree
orca worktree ps                     # status of every worktree's agent, with the last prompt and reply
orca worktree rm --worktree name:<worktree>   # delete a worktree (the branch is kept)

# Terminals and browser
orca terminal create --worktree name:<worktree> --command "<command>"   # open a terminal in a worktree and run a command
orca tab create --worktree name:<worktree> --url <url> --split right    # open a page in a split on the right
orca set media --color-scheme dark   # make the built-in browser emulate dark mode
```

For example, I created the other two parallel tasks from Section 5.1 like this:

```bash
orca worktree create --repo name:demo-repo --name round-two-decimals \
  --agent codex --surface chat --prompt "Known issue 2 in the README: ..."

orca worktree create --repo name:demo-repo --name dark-mode \
  --agent dsh --surface chat --prompt "Known issue 3 in the README: ..."
```

The command I use most is `orca worktree ps`: one screen shows every worktree's agent status, plus the last thing it was asked and what it answered.

## Appendix B: One-step demo project script

Create a new file in any code editor (VS Code, for example), paste the content below, and save it as `create-demo-en.sh`. Then open a terminal (on macOS, press ⌘ Space and search for Terminal), `cd` into the folder that contains the file, and run `bash create-demo-en.sh`. You need git; the tests need Node.js 18+, and serving the page needs python3.

```bash
#!/usr/bin/env bash
# Creates the demo project used in "Hands-On with Orca": a tip calculator with 3 deliberate bugs.
# Usage: bash create-demo-en.sh [directory]   (default: tip-calculator)
# Requires: git, Node.js 18+ (for tests), python3 (to serve the page locally)
set -euo pipefail
DIR="${1:-tip-calculator}"
if [ -e "$DIR" ]; then echo "Directory $DIR already exists. Pick another name."; exit 1; fi
mkdir -p "$DIR" && cd "$DIR"
git init -q -b main

cat > README.md <<'EOF'
# Tip Calculator (Orca demo project)

A tiny project for trying out parallel, multi-agent development in Orca.

Known issues (left for the agents):
1. Entering 0 people shows Infinity; the input needs validation.
2. The result is not rounded to two decimal places.
3. There is no dark mode.
EOF

cat > index.html <<'EOF'
<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <title>Tip Calculator</title>
  <link rel="stylesheet" href="style.css" />
</head>
<body>
  <main class="card">
    <h1>Tip Calculator</h1>
    <label>Bill amount <input id="bill" type="number" value="100" /></label>
    <label>Tip (%) <input id="rate" type="number" value="15" /></label>
    <label>People <input id="people" type="number" value="2" /></label>
    <button id="calc">Calculate</button>
    <p id="result"></p>
  </main>
  <script type="module" src="app.js"></script>
</body>
</html>
EOF

cat > style.css <<'EOF'
body { font-family: system-ui, sans-serif; background: #f3f4f6; display: flex; justify-content: center; padding-top: 60px; }
.card { background: #fff; padding: 24px 32px; border-radius: 12px; box-shadow: 0 2px 8px rgba(0,0,0,.08); width: 320px; }
label { display: block; margin: 12px 0; }
input { width: 100%; padding: 6px; margin-top: 4px; }
button { padding: 8px 16px; background: #2563eb; color: #fff; border: 0; border-radius: 6px; }
EOF

cat > tip.js <<'EOF'
// Amount each person pays, tip included
export function perPerson(bill, ratePercent, people) {
  const total = bill + bill * ratePercent / 100;
  return total / people;
}
EOF

cat > app.js <<'EOF'
import { perPerson } from './tip.js';
document.getElementById('calc').addEventListener('click', () => {
  const bill = Number(document.getElementById('bill').value);
  const rate = Number(document.getElementById('rate').value);
  const people = Number(document.getElementById('people').value);
  document.getElementById('result').textContent = `Each person pays: ${perPerson(bill, rate, people)}`;
});
EOF

cat > tip.test.js <<'EOF'
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { perPerson } from './tip.js';

test('bill 100, 15% tip, 2 people: 57.5 each', () => {
  assert.equal(perPerson(100, 15, 2), 57.5);
});
EOF

cat > package.json <<'EOF'
{ "name": "tip-calculator", "version": "0.1.0", "type": "module", "scripts": { "test": "node --test", "start": "python3 -m http.server 5173" } }
EOF

git add -A
git -c user.name="Orca Demo" -c user.email="demo@example.com" commit -qm "init: tip calculator demo project"
echo "✓ Demo project created: $(pwd)"
echo "  Run tests: npm test      Open the page: npm start, then visit http://localhost:5173"
echo "  Next: in Orca, click + next to Projects in the left sidebar and add this folder"
```
