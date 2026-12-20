---
title: Orca 学习与使用
date: 2026-12-21
categories: AI
tags: [Orca, AI 编程, 多智能体]
---

我电脑上的 AI 编程工具越装越多：Claude Code、Codex、DeepSeek Harness，还有 WorkBuddy。可每次只开一个终端、和一个 agent 来回聊。别的工具装着不用，等它干活的时候我也只能干等。后来装了 Orca，打开以后一时不知道从哪下手。

[Orca](https://github.com/stablyai/orca) 是一个开源、免费的桌面工具，自己不写代码，也不带模型，只负责同时指挥几个 AI 编程 agent（Claude Code、Codex 等）。它的核心做法是给每个任务开一份隔离的工作副本，让几个 agent 并行改代码，你则在一个窗口里统一审阅、提意见，最后把改动合并回主线。已经在用命令行 agent、又经常想同时推进几件事的人适合它；只用一个 agent、一次只做一件事的话，提升有限。

于是我拿一个小项目，把 Orca 从安装到收尾完整跑了一遍，测试时间是 2026 年 12 月，版本为 Orca 1.4.315（macOS）。Orca 更新很快，界面细节可能和你看到的不一样。文章按“小白第一次用”的顺序来写：

| 章节 | 内容 | 建议 |
|---|---|---|
| 一 ~ 二 | 先搞懂几个词，Orca 能管哪些工具，模型怎么接 | 必读 |
| 三 | 安装和准备工作 | 必读 |
| 四 | 走通一个任务：从建工作树到提交 | 必读，跟着做 |
| 五 | 进阶：多个 agent 并行、内置浏览器、agent 指挥 agent | 有兴趣再看 |
| 六 | 收工：合并、冲突和清理 | 必读，最容易被漏掉 |
| 七 ~ 八 | 费用和安全 | 必读 |
| 九 ~ 十二 | 和开几个终端的区别、其他功能、常见问题、总结 | 按需 |

<!-- more -->

---

## 一、先搞懂几个词

| 名词 | 一句话解释 |
|---|---|
| **agent**（智能体） | 能自己读代码、改文件、跑命令的 AI 编程助手，比如 Claude Code、Codex。它们大多运行在终端（命令行）里 |
| **模型** | agent 背后真正“思考”的大模型，比如 Claude、GPT、DeepSeek。同一个 agent 可以换不同的模型 |
| **CLI** | 命令行程序，在终端里输入命令来使用 |
| **git 仓库** | 用 git 管理版本的项目文件夹。Orca 的工作树功能建立在 git 之上，所以项目要是 git 仓库 |
| **分支** | 项目的一条独立修改线。在分支上的改动不会影响主线（通常叫 `main`），确认没问题后再合并回去 |
| **worktree**（工作树） | 同一个仓库的另一份工作副本，对应一个分支，放在单独的文件夹里。几个 agent 各用一个工作树，就不会互相踩脚 |
| **diff** | 改动前后的对比，红色是删掉的，绿色是新增的 |
| **暂存（stage）** | 挑出要放进下一次提交的改动。先暂存，再提交 |
| **提交（commit）** | 把一批改动存成一个版本记录 |
| **合并（merge）** | 把分支上的改动并回主线 |
| **冲突（conflict）** | 两个分支改了同一处代码，git 不知道该听谁的，需要人（或 agent）来决定 |
| **PR**（拉取请求） | 在 GitHub 等平台上请求把分支合并进主线，方便别人审阅 |
| **聊天模式 / 终端模式** | Orca 里和 agent 对话的两种界面。聊天模式是图形化的对话框；终端模式是 agent 原本的命令行界面（见第 5.4 节） |
| **token** | 模型计算用量和计费的单位，大致对应一小段文字。你发的话和 agent 的回复都算 |

Orca 在其中的位置，看这张图：

![Orca 在哪一层](/img/00-architecture.png)

你负责派活和拍板；Orca 负责开工作树、摆窗口、收集 diff，还能让 agent 互相派活；真正写代码的是 agent，用哪个模型由 agent 自己决定。

## 二、它能管理哪些工具

Orca 官方的说法是：**只要能在终端里运行的 agent，都能放进 Orca。** 打开“设置 → 智能体”，可以看到它在本机检测到的 agent：

![已安装的 agent](/img/01-agents-installed.png)

往下翻还有 43 个“可安装”的 agent（OpenCode、Grok、GitHub Copilot、Cursor、Gemini……），装好对应的命令行程序就能用：

![可安装的 agent](/img/02-agents-available.png)

对照我本机装的工具，实测结果如下：

| 工具 | 能否被 Orca 管理 | 说明 |
|---|---|---|
| Claude Code | ✅ 可以 | 默认 agent，聊天模式实测可用（终端模式我没单独测） |
| Codex | ✅ 可以 | 直接沿用 Codex 已登录的账号 |
| DeepSeek Harness | ⚠️ 只能用聊天模式 | 终端模式需要额外配置，见第十一节常见问题 |
| WorkBuddy | ❌ 不能 | 它是纯图形界面的桌面应用，没有命令行程序，不符合 Orca 管理 agent 的前提 |

**模型是怎么接进来的？** **Orca 不管模型，模型由各个 agent 自己决定。** Orca 只负责启动 agent，agent 平时用什么模型，在 Orca 里就用什么模型。

所以想换模型，改的是 agent 自己的配置。（不打算换模型的话，可以直接跳到第三节。）以 Claude Code 为例，它可以通过配置文件 `~/.claude/settings.json` 接入任何兼容 Anthropic 接口的模型服务，比如本地模型代理、第三方模型平台。`~` 指你的用户主目录。文件不存在就新建一个，已经有内容的话，把下面几项加进已有的 `env` 里：

```json
{
  "env": {
    "ANTHROPIC_BASE_URL": "<模型服务地址>",
    "ANTHROPIC_AUTH_TOKEN": "<服务给你的密钥>",
    "ANTHROPIC_MODEL": "<模型名>"
  }
}
```

如果这个服务里只有一两个模型，最好把 `ANTHROPIC_DEFAULT_SONNET_MODEL`、`ANTHROPIC_DEFAULT_OPUS_MODEL`、`ANTHROPIC_DEFAULT_HAIKU_MODEL` 这几个默认模型变量也设成它支持的模型。Claude Code 在不同场景会自动切换这几档模型，服务里没有的话就会报错。改完后，新启动的 Claude Code 会话才会用上新配置。

我自己就是这么做的：把 Claude Code 指向了一个本地模型代理，后面接的是 DeepSeek。Orca 这边一项设置都没改，启动的“Claude”就用上了 DeepSeek V4.1 Flash。

在 Orca 里，聊天框底部有个模型切换器，可以给当前对话换 agent 或换模型：①左边一列是 agent，②右边是这个 agent 可用的模型，③下面是推理强度滑块（让模型多想一会儿还是快点回答，调得越高越慢、越费额度）：

![模型与 agent 切换器](/img/07-model-picker.png)

Codex 用的是它自己登录的 ChatGPT 账户（GPT-6-Luna），DeepSeek Harness 用的是它自己配置的 DeepSeek 模型。在“设置 → AI 提供商账户”里，可以看到各家账户的用量。一个提供商还能添加多个账户，额度用完时自动切换到下一个（目前是测试功能）：

![AI 账户与用量](/img/03-ai-accounts.png)

## 三、安装和准备

### 3.1 前置条件

在打开 Orca 之前，先确认这几件事：

1. **电脑上装了 git。** 打开终端（macOS 上按 ⌘ 空格，搜索“终端”），输入 `git --version`，能看到版本号就行。
2. **至少装好并登录了一个 agent。** 比如 Claude Code 或 Codex。**先在普通终端里单独运行一次**（输入 `claude` 或 `codex`），确认能正常对话，再去 Orca 里用。Orca 只是调用它们，它们自己跑不起来，Orca 里也跑不起来。
3. **你的项目是一个 git 仓库。** 工作树、diff 和提交都依赖 git。如果还不是，在终端里依次运行：

   ```bash
   cd <你的项目文件夹>
   git init
   git add -A
   git commit -m "init"
   ```

   如果最后一步提示 `Please tell me who you are`，说明这台电脑还没配过 git 用户名，先运行 `git config --global user.name "你的名字"` 和 `git config --global user.email "你的邮箱"`，再重新提交。
4. （可选）想跟着本文的演示项目做，还需要 Node.js 18 以上（跑测试）和 python3（起本地网页）。

### 3.2 下载安装

从官网 [orca.dev/download](https://orca.dev/download) 下载，或者去 GitHub 的 [Releases 页面](https://github.com/stablyai/orca/releases)。macOS、Windows、Linux 都有安装包，装好后像普通软件一样打开。

**界面语言**：本文截图是中文界面。如果你打开看到的是英文，可以在“设置 → 外观 → 语言”里切换。

### 3.3 （可选）在普通终端里使用 orca 命令

Orca 自带的终端里已经可以直接用 `orca` 命令。如果你想在系统自带的终端（或 iTerm 等）里也用，到“设置 → 通用 → 命令行”打开“在其他终端中使用 orca”：

![在其他终端中使用 orca](/img/28-settings-cli.png)

在 macOS 上，它会创建 `/usr/local/bin/orca` 这个命令入口，这一步需要管理员权限，可能会让你输入电脑密码。装好后在终端里输入 `orca status`，看到 Orca 在运行就说明成功了。

本文的主线基本都用图形界面完成，不装命令行也能跟着做。只有第 5.2 节要敲一条命令，在 Orca 自带的终端里就能敲。命令行的完整用法统一放在文末附录。

### 3.4 先把权限调好

**这一步强烈建议在第一次派任务之前做。** Orca 默认用“完全访问”权限启动 agent，也就是 agent 执行任何命令、改任何文件都不会再问你。到“设置 → 智能体 → 新智能体 → 权限”可以改成别的档位。**新手建议选“请求批准”。** 选了之后，agent 每次执行命令前都会在聊天框里弹出一张批准卡片，看清它要做什么再点“允许”就行。四个档位的区别和批准卡片的样子，见第八节。

### 3.5 准备一个练手项目

建议先拿一个小项目练手，不要一上来就用公司的正式项目。我准备了一个只有几个文件的“小费计算器”，故意在 README 里留了 3 个问题：

1. 人数填 0 时会显示 Infinity；
2. 结果没有保留两位小数；
3. 没有深色模式。

想跟着做的话，把文末附录 B 的脚本存成 `create-demo.sh`，然后运行：

```bash
bash create-demo.sh
```

它会在当前目录下创建一个 `tip-calculator` 文件夹，里面就是和本文一模一样的演示项目，已经初始化成 git 仓库。

## 四、走通一个任务：从建工作树到提交

一个任务在 Orca 里的完整生命周期是这样的：

![一个任务的完整生命周期](/img/00-lifecycle.png)

agent 改完代码，只走完了一半。这一节先走通第 1 ~ 4 步，第 5 ~ 6 步（合并和清理）放到第六节单独讲。

> 说明：实测时我是三个工作树同时做的（第五节细讲）。这一节只盯住其中一个任务：**让 Codex 修问题 2（没有保留两位小数）**，从派活一直跟到返工。“创建工作树”和“提交”这两步的截图来自另外两个工作树，操作完全一样。

### 4.1 添加项目

第一次打开 Orca 是一个空白欢迎页。点①“添加项目”，选中你的项目文件夹（比如刚才创建的 `tip-calculator`）。以后也可以点左侧边栏“项目”旁边的 + 号添加。

![欢迎页](/img/04-welcome.jpg)

添加后，左侧边栏的项目下面会出现一个 `main`，它**就是你原来的项目文件夹本身**。后面新建的工作树会出现在它下面，合并时也是合并回它。

### 4.2 创建工作树

按 ⌘N（Windows/Linux 上是 Ctrl+N）新建一个工作树：①填个名字；②选一个 agent；③点创建。跟着本文做的话，名字填 `round-two-decimals`，agent 选 Codex（没装 Codex 就选 Claude，后面的任务不用改），截图里就是这样填的。工作树也可以直接从 GitHub issue、PR 或某个分支创建。

![创建工作树](/img/05-create-worktree.png)

几秒钟后工作树就建好了。左侧边栏多了 `round-two-decimals` 这一项（红框处），中间是和 agent 的聊天窗口，右侧是文件树。

![工作树就绪](/img/06-worktree-ready.png)

第一次建工作树时，Orca 还会从 `package.json` 识别出 `npm install`，问你要不要存成“设置脚本”。存下来以后，每次新建工作树都会先自动跑一遍，新工作树拿到手就能直接运行。演示项目没有依赖，存不存都行。正式项目建议存下来。错过了这个提示也没关系，在“设置 → 项目设置 → 你的项目 → 钩子与清理”里随时可以填（红框处）：

![设置脚本](/img/06b-setup-script.png)

需要注意的是，**工作树不在你原来的项目文件夹里**，默认放在 `~/orca/workspaces/<项目名>/<工作树名>`。分支名会自动加上你的 git 用户名作为前缀。找文件时别在原目录里翻。

### 4.3 让 agent 干活

我在 Codex 的工作树 `round-two-decimals` 里，在中间的聊天框输入了这样一段任务，回车发送：

> README 里的已知问题 2：结果没有保留两位小数。请修改 app.js，让每人应付金额显示为两位小数并带 ¥ 符号（例如 ¥57.50），并在 README 里把问题 2 标记为已修复。完成后运行 npm test。不要提交。

41 秒后 Codex 改完了：改了 `app.js` 和 `README.md` 两个文件，测试通过，没有提交。

怎么知道它干完了？agent 干活时，左侧边栏里这个工作树旁边会有一个转圈的图标，聊天框右下角的发送键会变成停止键 ■。干完后图标停下，停止键变回发送键。如果它需要你确认什么，侧边栏会出现“需要你”的标记。

![Codex 完成任务](/img/11-codex-done.jpg)

这段任务不长，但包含了一个好任务该有的五个要素，可以当模板用：

| 要素 | 这段任务里对应的话 | 作用 |
|---|---|---|
| 背景 | “README 里的已知问题 2：结果没有保留两位小数” | 让 agent 知道要解决什么问题 |
| 要求 | “两位小数并带 ¥ 符号（例如 ¥57.50）” | 给出具体标准，最好附一个例子 |
| 范围 | “修改 app.js……在 README 里……” | 限定改哪些文件。并行时尤其重要，能减少冲突（见第 6.3 节） |
| 验收 | “完成后运行 npm test” | 让 agent 自己检查结果 |
| 边界 | “不要提交” | 把提交的决定权留给你，审阅完再提交 |

### 4.4 审阅改动，把意见发回给 agent

agent 说“改完了”，你还得自己看一遍。**审阅是你在整个流程里最重要的工作。**

点右侧面板顶部的“源代码管理”图标（上方红框），能看到这个工作树里改了哪些文件（下方红框）：

![源代码管理面板](/img/11b-source-control.jpg)

点开 `app.js`，就是标准的 diff 视图：

![diff 视图](/img/12-diff.jpg)

看 diff 时，我会依次检查这三件事：

1. **改动范围对不对**：改的文件是不是都在预期内，有没有顺手改了无关的地方；
2. **测试有没有跑**：agent 的回复里一般会写测试结果，没写就让它补跑；
3. **实现方式合不合适**：这次 Codex 在输出那一行直接加了 `toFixed(2)`，结果是对的，但格式化逻辑写死在界面代码里，以后别处要显示金额还得再写一遍。

觉得哪里不满意，不用回到聊天框里打一大段话描述位置。①鼠标移到那一行，行号旁边会出现一个小小的 “+”，点一下；②在弹出的框里写批注。我提的意见是：金额格式化改用 `Intl.NumberFormat`，抽成 `tip.js` 里的一个函数，再补个测试。

![写行级批注](/img/13-annotate.jpg)

批注写好后，①顶部出现一个“发送 1 条备注”按钮；②可以发给原来那个 Codex 会话，也可以另开一个新 agent 来处理：

![发送批注](/img/14-send-annotation.jpg)

发给原会话后，Codex 收到的消息里带着文件名、行号和我的批注。不到一分钟，它就按批注在 `tip.js` 里加了 `formatCNY` 函数并补了测试（红框处是它的回复）：

![按批注修改](/img/15-codex-rework.jpg)

行级批注会自动带上“哪个文件、哪一行”，可以攒几条意见一次性发送，习惯和在 GitHub 上审阅 PR 一样。在我看来，这是 Orca 最实用的功能。

### 4.5 提交

审阅满意后就可以提交了。在右侧源代码管理面板里先点“全部暂存”，再点提交信息框里的 ✨ 按钮。

> **注意**：必须先暂存，✨ 按钮才有反应。我第一次点了没动静，就是因为还没暂存。

第一次点 ✨ 会弹出一个设置框：用哪个 agent 来写提交信息、提示词模板是什么（可以引用 `{branch}`、`{stagedPatch}` 等变量）。保持默认，点“生成”即可：

![生成提交信息的设置](/img/20-commit-dialog.jpg)

①点 ✨；②生成的提交信息挺规范，有标题有要点。确认没问题，点“提交”就完成了（截图来自深色模式那个工作树）：

![AI 生成的提交信息](/img/21-commit-message.jpg)

到这里，一个任务的“开工”部分就走完了。改动提交在工作树自己的分支上，**但还没有回到 main**。怎么合并回去、用完的工作树怎么处理，见第六节。

（实测时我只在深色模式那个工作树里用界面提交了，Codex 等其他几个工作树的提交留到第六节一起处理。）

### 4.6 agent 跑偏了怎么办

**叫停**：agent 干活时，聊天框右下角的发送键会变成停止键 ■，点一下就能让它停下：

![运行中的停止键](/img/37-stop-button.png)

停下后，聊天记录里会显示“…后中断”，这个会话还在，可以接着给它新的指令：

![点停止后中断](/img/38-interrupted.png)

**撤销**：如果它已经把代码改得一团糟，最省事的办法是直接删掉这个工作树（做法见第 6.4 节）。改动只发生在工作树里，main 完全不受影响，这正是用工作树的好处。删除前 Orca 会检查有没有未提交的更改，你确认放弃再删就行。也可以直接在聊天框里告诉 agent “把刚才的改动全部撤销”。

## 五、进阶：多个 agent 同时干活

单个任务走通后，就可以同时开几个了，这才是 Orca 的核心卖点。

### 5.1 三个 bug 交给三个 agent

第四节只跟踪了 Codex 修问题 2。实际上我是把三个问题同时派出去的：Claude 修问题 1，Codex 修问题 2，DeepSeek Harness 做问题 3（深色模式）。做法就是重复第 4.2 节，每次选不同的 agent、发不同的任务。我是第一个在界面里按 ⌘N 建，另外两个用命令行建的（命令见附录 A），效果一样。

左侧边栏马上出现了三个工作树（红框处），每个旁边的小图标表示里面跑的是哪个 agent、是否还在工作：

![三个工作树并行](/img/08-parallel.jpg)

DeepSeek Harness 在自己的工作树里做深色模式：

![DeepSeek Harness 执行中](/img/10-dsh-chat.jpg)

三个 agent 各自都在一分钟内改完（Claude 23 秒，Codex 41 秒，DeepSeek Harness 46 秒）。每个工作树是独立的分支，改动互不影响。我事后在每个工作树里都跑了一遍 `npm test`，全部通过。

> **提醒**：改的时候互不影响，合并的时候却可能冲突。这次 Claude 和 Codex 都改了 `app.js` 的同一行，合并时果然冲突了。怎么处理、怎么避免，见第六节。

**哪些任务适合并行？**

- **适合**：互不相关的 bug、补文档、补测试、彼此独立的小功能；
- **不适合**：要改同一处代码的任务（合并时会冲突），以及后一个要用到前一个结果的任务；
- **开几个**：刚开始两三个就够了。真正的瓶颈在你身上。agent 一分钟就能改完，你认真审阅一份 diff 却要好几分钟。开得太多，只会让没人审的改动越堆越多。

### 5.2 内置浏览器和设计模式

深色模式是前端效果，要看了才知道改得对不对。Orca 内置了浏览器：点标签栏上的 + 号，选浏览器图标（红框处），输入网址就能打开。从这个菜单还能新开终端、打开文件，或者直接再启动一个 agent。截图是在 main 里打开的，菜单在哪个工作树里都一样：

![新建标签页菜单](/img/30-new-tab-menu.png)

要在浏览器里看页面，先得起一个本地服务：在 dark-mode 工作树里点 + 号新开一个终端（它就开在这个工作树的文件夹里），运行 `npm start`，再在内置浏览器里打开 `http://localhost:5173`。截图里我用的是 5174 端口，效果一样。几个工作树同时起服务时，各自要用不同的端口。

我把页面开在右侧分屏，左边和 agent 聊天，右边看页面效果：

![分屏：聊天 + 浏览器](/img/16-split-browser.jpg)

DeepSeek Harness 是按“跟随系统深色模式”来写的，要看到效果，得让浏览器以为系统处于深色模式。我在刚才那个 Orca 终端里输入了一条命令 `orca set media --color-scheme dark`，它只影响 Orca 的内置浏览器，不用动电脑的系统设置。（浏览器菜单里也有一个“外观”选项，我没试。）

接下来试“设计模式”：①点浏览器地址栏右边的标注按钮；②鼠标移到哪个元素，哪个元素就高亮，还会显示它的尺寸：

![设计模式选中元素](/img/17-design-hover.jpg)

点一下，Orca 会把这个元素的 HTML、计算后的样式、DOM 路径等信息复制下来。粘贴进聊天框，再写一句要求：“把这个按钮在深色模式下改成胶囊样式，宽度占满卡片。”

![元素上下文粘贴进聊天](/img/18-design-paste.jpg)

12 秒后 DeepSeek Harness 改完，刷新页面，按钮变成了胶囊样式（红框处）：

![设计模式效果](/img/19-design-result.jpg)

设计模式省掉了“描述”这一步。不用再费劲向 agent 解释“页面中间那个蓝色按钮”，直接把元素连同它的样式、位置一起交给它，agent 也不会改错元素。

### 5.3 编排：让 agent 指挥 agent

前面都是我自己在派活。Orca 还可以把“派活”这件事也交给 agent。

我在 main 里启动一个 Claude，让它当协调者。①在左侧边栏选中 main；②点标签栏上的 + 号；③在菜单里选 Claude：

![在 main 里启动 agent](/img/35-main-new-agent.png)

> **注意**：main 就是你原来的项目文件夹，在这里启动的 agent 没有任何隔离，它改的就是你的原文件。所以 main 里的 agent 适合做协调、合并这类事，具体改代码还是交给工作树里的 agent。

下面任务开头的 `/orchestration`，是 Orca 安装进 Claude Code 的一个技能（skill），作用是教 agent 怎么调用 Orca 去开工作树、派 worker，最后把结果收回来。这类技能在“设置 → 通用 → 供智能体使用的 Orca 技能”里管理（见第 3.3 节的截图）：

> /orchestration 你是协调者。请用 Orca 编排把下面两个独立任务分派给两个 worker 并行完成，等它们都做完后给我汇总报告：任务 A（用 codex）：给 tip.js 的 perPerson 函数补充 JSDoc 注释；任务 B（用 claude）：在 README.md 末尾增加“如何运行”一节，说明 npm test 和 npm start。每个 worker 在自己新建的工作树里完成，都不要提交。

它先写好两份任务说明，然后自己调用 Orca 新建了两个工作树（`tip-jsdoc` 和 `readme-run`），分别启动 Codex 和 Claude。①左侧边栏里能看到这两个子工作树挂在 main 下面；②聊天框上方显示“2 个运行中”：

![协调者派出两个 worker](/img/22-orchestration-dispatch.jpg)

两个 worker 都完成后，协调者检查了各自的改动，交回一份汇总报告：

![协调者汇总报告](/img/23-orchestration-report.jpg)

注意我特意挑了**两个改不同文件的任务**（一个只改 `tip.js`，一个只改 `README.md`），这样它们彼此之间不会冲突。

在“设置 → 编排”里还能调整 worker 最多嵌套几层、完成后是否自动关闭等。页面下方列出了几种典型用法，比如把大改动拆成几个小 PR、按阶段依次执行等：

![编排设置](/img/27-settings-orchestration.png)

**手动派活还是用编排？** 任务就两三个、想自己掌控每一步时，像第 5.1 节那样手动开工作树更直观。任务能拆成好几块、又不想自己盯着等结果时，交给协调者更省心。代价是多了一个协调者会话的消耗，而且拆得好不好，取决于你给协调者的任务说明写得清不清楚，上面那张“好任务五要素”的表同样适用。

### 5.4 聊天和终端随时切换

聊天模式能显示改动文件列表、图片，也能配合行级批注；终端模式是 agent 原生的命令行界面，它自带的斜杠命令（以 / 开头的快捷命令，比如 `/help`）、快捷键都能用。Orca 两种都支持，而且能中途切换。

在聊天窗口右上角点终端图标（红框处）：

![聊天窗口右上角的终端图标](/img/24a-chat-terminal-icon.png)

Orca 会从当前会话分叉出一个 Codex 命令行（复制一份当前会话，在命令行里接着聊），前面的对话和改过的文件都会带过去，跑过的测试也在：

![聊天转终端](/img/24-chat-to-terminal.jpg)

如果想让某个 agent 默认就用终端模式打开，可以在“设置 → 智能体 → 智能体打开方式”里改。

## 六、收工：合并、冲突和清理

到上一节结束时，我的演示项目里有 5 个工作树（第五节的 3 个，加上编排派出的 2 个）。改动都还留在各自的工作树里，`main` 一行都没变。**这时候如果直接关掉 Orca，等于什么都没做。** 这一节讲怎么收尾。

### 6.1 先把每个工作树提交

因为每个任务我都写了“不要提交”，到这一步，5 个工作树里只有深色模式那个按第 4.5 节提交过，其余 4 个的改动都还没提交。**没提交的改动是合并不过去的**，所以第一步是把它们都提交了。

在界面里就是第 4.5 节的做法：暂存 → ✨ 生成提交信息 → 提交，每个工作树做一遍。我图省事，在终端里用 git 命令一口气提交了剩下 4 个（`<工作树路径>` 就是第 4.2 节说的 `~/orca/workspaces/<项目名>/<工作树名>`）：

```bash
git -C <工作树路径> add -A
git -C <工作树路径> commit -m "<提交信息>"
```

### 6.2 合并回 main

这次我是让 agent 来合并的。在 main 里的 Claude 会话（启动方法见第 5.3 节）里发了这样一段话：

> 请把这 5 个分支按顺序合并到 main：（5 个分支名）。每合并一个就跑一次 npm test。遇到冲突时先告诉我冲突在哪、为什么，再保留双方的功能来解决。最后给我一个合并结果汇总。

（分支名可以在每个工作树的源代码管理面板顶部看到，格式是 `<你的 git 用户名>/<工作树名>`，比如 `<你的 git 用户名>/fix-zero-people`。）

39 秒后，agent 交回了一张汇总表。5 个分支里有 1 个发生了冲突（上方红框），下面还解释了冲突原因和解决办法（下方红框）：

![合并结果汇总](/img/31-merge-summary.jpg)

这个冲突很典型。负责“人数为 0”的 Claude 把显示结果的那一行改成了带错误提示的写法，负责“两位小数”的 Codex 把同一行改成了金额格式化。**两边改的是 `app.js` 的同一行**，git 不知道该保留哪个。agent 的解决办法是两边都要：先做格式化，出错时显示错误提示。测试文件也有类似的情况，两边都在文件末尾加了测试，agent 把两组测试都保留了。

合并完成后，我自己又检查了一遍：main 上 5 个分支都已合并，没有残留的冲突标记，9 个测试全部通过。

> **一定要自己复查。** 冲突是 agent 自己判断着解决的，它可能理解错你的意图。合并后至少跑一遍测试，再打开页面看一眼。

如果你更习惯自己动手，也可以在终端里用 git 命令合并（main 就是你原来的项目文件夹）：

```bash
cd <你的项目目录>
git checkout main
git merge <分支名>     # 有冲突时，git 会标出冲突的文件，改好后 git add 再 git commit
```

### 6.3 怎样少遇到冲突

**git 判断冲突，看的是两边是不是改了同一处代码。** 看上面的汇总表：

- `tip-jsdoc` 给 `tip.js` 加了注释，`fix-zero-people` 也改了 `tip.js`（加输入校验），两者改的位置不同，git 自动合并了，没有冲突；
- `fix-zero-people` 和 `round-two-decimals` 改的都是 `app.js` 显示结果的**同一行**，这才冲突了。

所以几条经验是：

1. **拆任务时，尽量让每个 agent 改不同的地方。** 改不同的文件最稳妥。同一个文件里改不同的函数，通常也能自动合并。
2. **几个任务必须改同一处代码时，就别并行了，一个做完再做下一个。** 后一个任务从合并后的 main 上新建工作树。比如这次的问题 1 和问题 2 都要改显示结果的那一行，其实更适合先后做。
3. **合并的顺序有讲究。** 先合并改动小、基础性的分支，再合并依赖它的。
4. **工作树不要放太久。** main 变化越多，合并时越容易冲突。

### 6.4 删除用完的工作树

合并完成后，工作树就没用了，留着只会让侧边栏越来越乱、占用磁盘。

在左侧边栏右键点某个工作树，选“删除”。右键菜单这张是后来补拍的，所以侧边栏里只剩一个工作树：

![工作树右键菜单](/img/32a-worktree-menu.png)

Orca 会先帮你检查有没有未提交的更改。下面的确认框是当时删 `tip-jsdoc` 时截的，图里显示“没有未提交的更改”，可以放心删除。说明里还写了，已合并的分支会一并删除：

![删除确认](/img/32-delete-confirm.jpg)

第一个我在界面里删，剩下 4 个用命令行 `orca worktree rm` 删的。全部清理完，侧边栏只剩下 main（红框处），回到了干净的状态：

![清理完成](/img/33-after-cleanup.jpg)

> **一个小差别**：在界面里删除工作树会顺便删掉已合并的分支；用命令行 `orca worktree rm` 删除时，分支会保留下来，需要再用 `git branch -d <分支名>` 手动删掉。

## 七、费用：并行意味着加倍消耗

Orca 本身是开源免费的（MIT 协议），**花钱的是 agent 背后的模型。**

这一点在并行时特别容易被忽略：

- 三个 agent 同时干活，大致就是三倍的 token 消耗或订阅额度；
- 编排时，协调者还会再派出 worker，每个 worker 都是一个独立的 agent 会话；
- 让 agent 审阅、返工、合并，每一轮都要消耗额度。

在“设置 → 用量与账户”里能看到这些统计（红框处）。截图时我已经启动过 18 个 agent，agent 累计工作约 7 分钟：

![用量统计](/img/34-usage.png)

几点建议：

1. **刚开始别一次开太多。** 先两三个并行，熟悉了再加。
2. **简单任务用便宜的模型。** 写注释、改文档这类活，不需要最强的模型。在聊天框底部的模型切换器里就能换。
3. **打开 token 统计。** 用量页面下方可以为 Claude、Codex 等开启 token 跟踪，它会扫描本地日志，汇总各家的 token 用量。
4. **想知道订阅额度还剩多少**，到“设置 → AI 提供商账户”里看（见第二节截图）。

## 八、安全：权限到底怎么设

前面提到，Orca 默认给 agent “完全访问”权限。具体来说，它启动 Claude 时带了 `--dangerously-skip-permissions`，启动 Codex 时带了 `--dangerously-bypass-approvals-and-sandbox`。这两个参数的名字里都有 dangerously（危险），意思是 agent 执行命令、删改文件都不会再征求你的同意。

我这次实测用的就是默认的“完全访问”，因为是练手项目，所以前面截图里的 agent 从来不问就直接执行。正式使用时不建议这样。

在“设置 → 智能体 → 新智能体 → 权限”里，一共有四个档位：

![权限的四个档位](/img/29-permissions.png)

| 档位 | 含义 | 适合什么情况 |
|---|---|---|
| 请求批准 | agent 每次要执行命令、改文件前都先问你 | 第一次用、正式项目、不熟悉的代码 |
| 替我批准 | 界面说明是“代你审核批准请求”，你不用逐个点确认（具体审核规则我没有深入测试） | 想少被打扰，又不想完全放手 |
| 完全访问 | 什么都不问，直接执行（默认值） | 练手项目、隔离的测试环境 |
| 各智能体自己的设置 | 不由 Orca 统一管理，沿用 Claude Code、Codex 等各自的权限配置 | 你已经在 agent 里配好了一套权限规则 |

换成“请求批准”后，同一个设置页里 agent 的启动参数也跟着变了。Claude 变成 `--permission-mode default`，Codex 变成 `-a on-request -s read-only`（按需请求批准、默认只读）。

**选了“请求批准”之后是什么样？** 我在 main 里启动一个 Claude，让它运行 `npm test`。它准备执行命令时停了下来：①左侧边栏出现“需要你”的标记；②聊天框位置换成了一张批准卡片，写着它要用什么工具（Bash）、做什么（运行测试），以及具体的命令：

![批准卡片](/img/36-approval-prompt.png)

卡片底部有三个按钮：

- **拒绝**：这一步不执行。agent 会告诉你没执行成功，问你接下来怎么办；
- **在本次会话中允许**：这次放行，这个会话里同类操作以后不再问；
- **允许**（或按回车）：只放行这一次。

左边的输入框可以直接告诉 agent 改做什么。右上角的 × 是取消这一次请求。

实测时还遇到一个例子。我让 Claude 解释几个文件，它（背后是 DeepSeek 模型）把项目路径猜错了，想去读项目文件夹以外的地方。批准卡片的原因一栏写的是“Path is outside allowed working directories”（路径在允许的工作目录之外），我点了取消，什么都没读到。如果是“完全访问”，这一步就直接执行了。

我的建议：

1. **新手先用“请求批准”。** 虽然会多点几次确认，但能看清 agent 每一步在做什么，也是学习它工作方式的好机会。
2. **以下情况不要用“完全访问”**：项目里有密钥、密码、证书等敏感文件；项目连着生产环境的数据库或服务器；你的电脑上有重要但没备份的数据。
3. **工作树隔离的是代码，不是整台电脑。** 工作树只保证不同 agent 的代码改动互不干扰，agent 仍然能访问你电脑上的其他文件、执行任何命令。别把它当成沙箱。
4. 每个 agent 也可以单独设置权限，在同一个设置页往下翻即可。

## 九、和“开几个终端窗口”有什么区别

我最开始也有这个疑问：我开三个终端，分别跑三个 Claude Code，不也是并行吗？

对比下来，区别主要在这几点：

| | 自己开几个终端 | 用 Orca |
|---|---|---|
| 隔离 | 几个 agent 改同一个文件夹，容易互相覆盖。要隔离得自己建 worktree、管分支 | 每个任务自动建好工作树和分支 |
| 看进度 | 在几个窗口之间来回切 | 侧边栏一眼看到谁在干活、谁改完了 |
| 审阅 | 自己 `git diff`，意见要手动描述位置 | 图形化 diff，行级批注直接发回 agent |
| 预览页面 | 另开浏览器，描述元素要靠文字 | 内置浏览器，点选元素发给 agent |
| 协作 | agent 之间互不知道对方存在 | agent 能自己派活给其他 agent，并汇总结果 |
| 收尾 | 自己合并、自己删 worktree | 可以让 agent 合并，删除前自动检查未提交更改 |

简单说，**开几个终端解决的是“同时跑”，Orca 解决的是“同时跑之后怎么管”**。如果你只是偶尔并行一下，开几个终端完全够用；如果经常这么干，Orca 能省下不少来回切换和手动操作。

## 十、其他功能

**⌘K 快速跳转。** 项目和工作树一多，靠这个快捷键就能直接跳到任意一个聊天、终端或工作区。

![快速跳转](/img/25-quick-open.png)

**自动化。** 可以给 agent 设置定时任务，比如每天回顾当天的代码变更，或者每个工作日检查一遍依赖和失败的测试。Orca 自带几个模板。注意定时任务会按时自动运行、持续消耗额度，我这次只看了创建表单，没有真的建：

![创建自动化](/img/26-automation.png)

**智能提示下一步。** agent 完成任务后，聊天框里有时会出现灰色的建议，按 Tab 键就能直接采用。不过并行时别顺手就按：Codex 修完问题 2 后，给我的建议是“请把问题 1 的人数为 0 校验也修复”，可问题 1 正由 Claude 在另一个工作树里修，采用的话两边会重复劳动，合并时还会多一处冲突。

**这次没测的功能。** 远程运行（SSH 主机、远程 Orca 服务器，电脑合上 agent 也不停）、手机 App（agent 需要你确认时推送通知）、Bots（在 Slack、Linear、GitHub 里 @ 它修 bug）、任务看板（直接浏览 GitHub/Linear 的 PR 和 issue）、发布分支和开 PR。这些都需要登录账号或连接外部服务，本文没有涉及。

## 十一、常见问题

**Q1：我装了某个 agent，但 Orca 里没显示？**

先在普通终端里输入它的命令（比如 `claude` 或 `codex`），确认能运行。能运行的话，到“设置 → 智能体”，点“已安装”旁边的“刷新”。还是不行，就完全退出 Orca 再重新打开。

如果你是刚装完 agent，或者刚改过环境变量（比如 PATH），也需要重启 Orca 才能识别到。

**Q2：左下角一直显示“Orca 更新失败”？**

我这次测试时也一直有这个提示。它只是检查更新失败了，不影响正常使用。在国内网络或开了代理的环境下比较常见。想更新的话，可以直接去官网或 GitHub Releases 下载新版本覆盖安装。

**Q3：DeepSeek Harness 的终端模式报错？**

Orca 默认用 `dsh-tui` 命令启动它，但这个命令不在系统路径里，我本机的 DeepSeek Harness 也没有对应的 tui 配置（只有 acp、desktop、web 三个），所以报错了：

![DSH 终端模式报错](/img/09-dsh-terminal-error.jpg)

最省事的办法是用聊天模式，聊天模式走的是 `dsh --profile acp`，开箱即用。想用终端模式的话，需要在“设置 → 智能体 → DeepSeek Harness”里填上可执行文件的完整路径，并确认对应的配置存在。其他 agent 遇到类似的“找不到命令”报错，思路也一样。

**Q4：agent 改的文件在哪？我在项目文件夹里找不到。**

在工作树里，不在原项目文件夹里。默认路径是 `~/orca/workspaces/<项目名>/<工作树名>`。合并回 main 之后，原项目文件夹里才能看到这些改动。

**Q5：想搜索以前的聊天记录，搜不到？**

会话全文搜索默认是关闭的。到“设置 → 隐私与安全”里打开“智能体会话搜索”。

**Q6：一个工作树里能同时跑好几个 agent 吗？**

可以。在工作树里点标签栏的 + 号，再选一个 agent 就行（见第 5.3 节的截图）。但它们改的是同一份代码，容易互相覆盖，一般建议一个工作树只放一个干活的 agent。

## 十二、总结

用完一圈，我觉得 **Orca 把“一个人和一个 AI 聊天写代码”变成了“一个人带一支 AI 小队”。**

- **最值得一试的三个功能**：并行工作树、行级批注发回 agent、设计模式；
- **最容易忽略的三件事**：收工时要合并和清理、并行会加倍消耗额度、默认权限是完全访问；
- **上手建议**：先在小项目上用一个 agent，把“建工作树 → 干活 → 审阅 → 提交 → 合并 → 删除”完整走一遍，再逐步增加并行数量。

装了一堆 AI 编程助手，怎么一起用？Orca 的答案是让它们各占一个工作树并行干活，你只负责派活、审阅和合并。能在终端里运行的 agent 它都能接管，模型继续由 agent 自己配置。WorkBuddy 这类纯图形界面的应用，不在它的管理范围内。

---

## 附录 A：命令行速查

前面的大部分操作也能用命令行完成（批注、设计模式这类还是在界面上做更方便）。这对喜欢敲命令的人更快，也是 agent 能指挥 agent 的基础（agent 就是通过这些命令操作 Orca 的）。`orca --help` 一共列出了四百多条命令，下面是本文用到的：

```bash
# 基本状态
orca status                          # 查看 Orca 是否在运行
orca agent installed                 # 列出本机可用的 agent

# 项目和工作树
orca repo add --path <项目路径>                    # 添加项目
orca worktree create --repo name:<项目> --name <工作树名> \
  --agent <agent> --surface chat --prompt "<任务>"   # 建工作树并直接派任务
orca agent launch --worktree name:<工作树名> --agent <agent> --prompt "<任务>"   # 在已有工作树里再启动一个 agent
orca worktree ps                     # 查看所有工作树里 agent 的状态、最后的问答
orca worktree rm --worktree name:<工作树名>   # 删除工作树（分支会保留）

# 终端和浏览器
orca terminal create --worktree name:<工作树名> --command "<命令>"   # 在工作树里开终端跑命令
orca tab create --worktree name:<工作树名> --url <地址> --split right  # 在右侧分屏打开网页
orca set media --color-scheme dark   # 让内置浏览器模拟深色模式
```

举个例子，第 5.1 节的另外两个并行任务，我就是用命令行建的：

```bash
orca worktree create --repo name:demo-repo --name round-two-decimals \
  --agent codex --surface chat --prompt "README 里的已知问题 2……"

orca worktree create --repo name:demo-repo --name dark-mode \
  --agent dsh --surface chat --prompt "README 里的已知问题 3……"
```

我最常用的是 `orca worktree ps`，一屏就能看到所有工作树里 agent 的状态，以及最后一次问了什么、答了什么。

## 附录 B：演示项目一键创建脚本

用任意代码编辑器（比如 VS Code）新建一个文件，把下面的内容粘贴进去，保存为 `create-demo.sh`。然后打开终端（macOS 上按 ⌘ 空格，搜索“终端”），用 `cd` 进入这个文件所在的文件夹，运行 `bash create-demo.sh` 即可。需要 git，跑测试需要 Node.js 18 以上，打开网页需要 python3。

```bash
#!/usr/bin/env bash
# 一键创建《Orca 上手实测》里用到的演示项目：一个故意留了 3 个 bug 的小费计算器。
# 用法：bash create-demo.sh [目录名]   （默认 tip-calculator）
# 需要：git、Node.js 18+（跑测试用）、python3（起本地网页用）
set -euo pipefail
DIR="${1:-tip-calculator}"
if [ -e "$DIR" ]; then echo "目录 $DIR 已存在，换个名字吧"; exit 1; fi
mkdir -p "$DIR" && cd "$DIR"
git init -q -b main

cat > README.md <<'EOF'
# 小费计算器（Orca 演示项目）

一个用来演示 Orca 多 agent 并行开发的小项目。

已知问题（留给 agent 去做）：
1. 人数填 0 时会显示 Infinity，需要校验输入。
2. 结果没有保留两位小数。
3. 没有深色模式。
EOF

cat > index.html <<'EOF'
<!doctype html>
<html lang="zh-CN">
<head>
  <meta charset="utf-8" />
  <title>小费计算器</title>
  <link rel="stylesheet" href="style.css" />
</head>
<body>
  <main class="card">
    <h1>小费计算器</h1>
    <label>账单金额 <input id="bill" type="number" value="100" /></label>
    <label>小费比例 (%) <input id="rate" type="number" value="15" /></label>
    <label>人数 <input id="people" type="number" value="2" /></label>
    <button id="calc">计算</button>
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
// 计算每人应付金额（含小费）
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
  document.getElementById('result').textContent = `每人应付：${perPerson(bill, rate, people)}`;
});
EOF

cat > tip.test.js <<'EOF'
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { perPerson } from './tip.js';

test('100 元、15% 小费、2 人，每人 57.5', () => {
  assert.equal(perPerson(100, 15, 2), 57.5);
});
EOF

cat > package.json <<'EOF'
{ "name": "tip-calculator", "version": "0.1.0", "type": "module", "scripts": { "test": "node --test", "start": "python3 -m http.server 5173" } }
EOF

git add -A
git -c user.name="Orca Demo" -c user.email="demo@example.com" commit -qm "init: 小费计算器演示项目"
echo "✓ 演示项目已创建：$(pwd)"
echo "  跑测试：npm test        打开网页：npm start 然后访问 http://localhost:5173"
echo "  下一步：在 Orca 左侧「项目」旁点 +，把这个文件夹加进去"
```
