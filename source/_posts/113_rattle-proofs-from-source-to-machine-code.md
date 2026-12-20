---
title: 让 AI 交出证明：拆解 Anthropic 的 Rattle
date: 2026-12-20
categories: AI
tags: [Rattle, 形式化验证, Anthropic]
---

2026 年 12 月 17 日，Anthropic 首次发布 Rattle 仓库（commit `3237c149`）。项目定位是研究预览，官方说明不维护、不接受贡献，也没做过安全审计。本文依据的就是这一版，文中代码和数字出自仓库文档与示例，外部数据另注出处；性能数字都是官方的初步结果，我没有复现。构建 Rattle 需要 x86-64 Linux、32 GiB 内存和四到六小时，我手边没有这样的环境，所以文章里没有实际运行的结果。阅读时还有两点要说明：`rattle` 和 `antt` 代码块在多数平台上没有语法高亮，`rattle` 按 Rust 读即可，`antt` 的符号在第四节有对照表；全文约 40 分钟，标了"进阶"的小节可以跳过，不影响理解主线。

Rattle 针对的是一个具体的困境：AI 写下的代码越来越多，靠人读代码、靠单元测试抽查，已经不足以判断它们对不对。它的办法是让 AI 在交付代码的同时交出一份数学证明，由机器检查，而且证明不止于源码，会一直推到 x86 机器码，最终落在 x86 处理器和 Linux 进程的数学模型上。语言本身长得像 Rust，函数上写契约，契约和证明用配套的证明助手 AnTT 来写和检查。

整套设计有个明确的前提：AI 负责写代码和证明，人只审规格。规格成了所有结论的地基，规格写错，证明再严格也没有意义。信任链上还有若干没被证明的环节，其中前端已知会错误编译，项目现阶段只是研究成果。更棘手的是检查证明的 AnTT 自己，它的新内核和 elaborator 由 AI 代理写成，还要接受同一个模型家族的攻击，检查器可不可靠，是这套思路最大的软肋。

<!-- more -->

## 一、一个内存安全、却完全错误的排序

假设你让 AI 用 Rust 写一个排序函数，它交回来这样一段代码：

```rust
fn sort(data: &mut Vec<i32>) {
    data.clear();
}
```

这段代码能编译，没有越界，没有悬空指针，也没有数据竞争。按"结果有序"来检查，它也过关，因为空数组当然有序。它只是把你的数据全删了。

Rust 的借用检查器拦不住这种错误。它管的是"会不会把内存搞坏"，不知道你想要的是排序，更不知道排序后元素一个都不能少。

![一个内存安全却完全错误的排序：能编译、结果有序都通过，数据却被全删了](/img/rattle-clear-sort.png)

AI 一天能写几万行代码，人读不过来，单元测试又只能抽查。那我们凭什么相信这些代码是对的？

Anthropic 在 2026 年 12 月开源的 Rattle 给出了一个答案。让 AI 在交付代码的同时交付一份数学证明，再由机器检查这份证明。下面从最基础的概念讲起，一直讲到它怎么把证明推到 CPU 执行的机器码。

## 二、测试和证明差在哪里

先看一个简单函数，取两个 64 位无符号整数里较大的那个。

测试的做法是挑几组输入跑一跑。`max(3, 5)` 返回 5，没问题。可 `max(3, 6)` 呢？测试没跑过，严格说你不知道。两个 64 位整数的输入组合有 2¹²⁸ 种，约 3.4×10³⁸。就算每秒测一万亿组，也要跑 10¹⁹ 年左右，远超宇宙的年龄。

证明的做法是分情况讨论：

- 如果 `a > b`，函数返回 `a`。`a` 比 `b` 大，又是输入之一，满足要求。
- 否则函数返回 `b`。`b` 不小于 `a`，也是输入之一，同样满足要求。

两种情况覆盖了所有输入，几行字就把 2¹²⁸ 种组合一次说完了。

![测试抽几个点与证明分情况覆盖全部输入](/img/rattle-test-vs-proof.png)

这套方法有个经典的写法，叫 Hoare 三元组：

```
{P}  C  {Q}
```

`P` 是前置条件，也就是调用前必须成立的事。`C` 是程序。`Q` 是后置条件，即程序结束后保证成立的事。Tony Hoare 在 1969 年提出它，此后几十年，学术界一直在研究怎么用它证明真实的程序。

既然方法早就有了，为什么一直没普及？因为太贵。2009 年 seL4 微内核的论文给过一笔账。8,700 行 C 代码的内核，抽象规格花了约 4 人月，算上 Haskell 原型，规格和实现一共约 2.2 人年。证明花了约 20 人年，写了 20 万行 Isabelle 脚本，其中约 9 人年用在可复用的工具和库上，seL4 本身的证明约 11 人年（Klein et al., SOSP 2009）。普通公司付不起这个成本。

AI 有机会改变这笔账，因为这里有一个不对称。找一个证明很难，检查一个证明却很容易，而且检查可以完全交给机器。AI 可以试错一百次，只要最后交上去的证明能通过检查器，前面失败多少次都不影响结论。我们不需要一个永远不出错的 AI，需要的是一个可靠的检查器，加上一份写对了的规格。

Rattle 就是围绕这个思路设计的。

## 三、Rattle 是什么

Rattle 仓库里其实有三样东西：

| 组件 | 是什么 | 在体系里的角色 |
|---|---|---|
| Rattle | 语法和借用规则沿用 Rust、类型默认采用线性语义的编程语言 | 写代码的地方 |
| AnTT | 一个证明助手，跟 Lean、Agda 是一类东西 | 写规格和证明的地方，也负责检查证明 |
| x86-model | x86 处理器和 Linux 进程的数学模型 | 证明的终点，代表"CPU 实际怎么跑" |

一个 Rattle 项目（crate）把内容拆进三个目录：

- `src/` 放代码，函数上标注契约，写明"需要什么、保证什么"。
- `specs/` 放规格，用 AnTT 定义契约里要用到的数学概念。
- `proofs/` 放证明，说明代码为什么满足契约。

想知道一个 crate 承诺了什么，你只需要读契约和 `specs/`。`proofs/` 写得多乱都没关系，AnTT 会逐条检查，查不过就构建失败。Rattle 还规定规格不能引用 `proofs/` 里的东西，证明里不能留空洞，crate 也不能自己声明公理。需要排中律或选择公理这类经典数学公理时，要在 Bazel 文件里显式列出，验证时会把用到的公理全部打印出来。

分工变得很清楚。人审规格，AI 写代码和证明，AnTT 检查证明。证明这一层不需要人读，这是整套设计的支点。

![Rattle 的三样东西、三个目录和分工](/img/rattle-three-pieces.png)

## 四、动手读一个例子

### 4.1 契约长什么样

官方教程里的 `max` 用的是 `u8`，道理和上一节一样：

```rattle
#[total]
pub fn max(x: u8, y: u8) -> u8
    ensures { result ≡ specs.larger x y }
{
    if x < y { y } else { x }
}
```

去掉 `#[total]` 和 `ensures` 那行，这就是一段 Rust。新增的两样东西分别是：

- `#[total]` 要求证明这个函数一定会结束，并且不会 panic。准确地说，"一定会结束"的前提是没有线程被饿死。
- `ensures { ... }` 是后置条件。花括号里写的是一个数学命题，它不会被执行。`result` 是返回值，`specs.larger x y` 调用了规格里定义的函数。

`larger` 定义在 `specs/Lib.antt` 里：

```antt
abbrev pub larger : ℕ → ℕ → ℕ
larger x y = cond (ltb x y) y x
```

第一行说 `larger` 接收两个自然数（ℕ），返回一个自然数。第二行定义它，`ltb x y` 判断 `x < y`，`cond` 相当于 if-else，所以整行就是"如果 `x < y` 就取 `y`，否则取 `x`"。

![max 的契约解剖：total 属性、ensures 后置条件和 specs.larger](/img/rattle-contract-anatomy.png)

下面这张表列出本文用到的主要 AnTT 写法：

| 写法 | 含义 | 类比 |
|---|---|---|
| `f x y` | 调用函数，不加括号 | `f(x, y)` |
| `≡`、`≢` | 相等、不相等 | `==`、`!=` |
| `×` | 并且 | `&&` |
| `→` | 推出；在类型里表示函数 | "如果……那么……" |
| `(i : ℕ) → P` | 对所有自然数 `i`，`P` 成立 | "for all i" |
| `λ x. ...` | 匿名函数 | `\|x\| ...` |
| `abbrev pub` | 公开定义，并允许证明看穿它的定义体 | `pub fn`，外加"可内联展开" |
| `cond`、`ltb` | if-else、小于比较 | `if`、`<` |
| `get_elem? xs i` | 列表第 `i` 个元素，可能为空 | `xs.get(i)` |
| `{𝓁}` | 宇宙层级参数，每个证明照抄即可 | 可以当成样板代码 |
| `⟦ P ⟧` | 把命题 `P` 包成项，用在类型和记录字段里 | 给命题加引号 |
| `⊤` | 恒真（顶类型） | 没有返回值的约束 |
| `inl`、`inr` | 和类型的左、右两支 | `Ok`、`Err` |
| `↦` | 分支里绑定变量 | `=>` |

在契约和规格里，值都按数学对象处理。下面这张对照表是读懂 Rattle 契约的钥匙：

| 代码里 | 契约里 |
|---|---|
| `u8`、`u64` 和 `usize` | 自然数 ℕ（减法减到 0 为止） |
| `i32` 等有符号整数 | 整数 ℤ |
| `Vec<T>`、数组 | 列表 `List T` |
| `x: &T` | `x.now`，即它指向的值 |
| `x: &mut T` | `x.old` 是调用前的值，`x.new` 是借用结束时的值 |
| `Box<T>` | 就是 `T` |

有了 `old` 和 `new`，"修改"也能写进契约。比如 `Vec::push` 的契约是"新列表等于旧列表后面接上 `value`"：

```rattle
pub fn push(&mut self, value: T)
    ensures { self.new ≡ self.old ++ [ value ] }
```

### 4.2 证明长什么样

Rattle 编译器会把每个函数要证的事情整理成一张"待填表单"。对 `max` 来说，这张表单叫 `max-needs`，里面只有一个字段 `returns`，要证明返回值满足 `ensures`。写证明就是把这张表单填满：

```antt
pub max {𝓁} : needs.max-needs {𝓁}
max = record { returns = λ known. elim known.if-x-y.branch [ inl way ↦ grind_qf | inr way ↦ grind_qf ] }
```

逐段拆开看：

- `record { returns = ... }` 填写表单里的 `returns` 字段，写法跟 Rust 里构造一个结构体差不多。
- `λ known. ...` 是一个闭包。参数 `known` 里装着代码运行到这里时已知的所有事实。
- `known.if-x-y.branch` 记录 `if x < y` 走了哪条分支。`elim` 相当于 `match`，两个分支各处理一次。
- `grind_qf` 是一个自动策略，会用等式和算术自己搜出证明。

这正是第二节那个分情况讨论的机器版本。

表单里的每一项具体长什么样？每一项对应一条证明义务（obligation），官方的 exprc 示例贴出过编译器为 `interpret` 函数生成的义务（有删节）：

```text
args : { expr : RefValue expr-Expr-Value; }
eval : { result : ℕ; ensures : { value : ⟦word result ≡ twin.eval self.now⟧ … }; range : eval.result < (2 ^ 64); }
cast_signed : { result : ℤ; ensures : … }
to_string-text : { result : string-String-Value; ensures : … }
push : { result : ⊤; ensures : { value : ⟦self.new ≡ self.old ++ specs.utf8.encode character⟧ … } }
goal returns : ⟦result ≡ twin.interpret expr.now⟧
```

函数体里每调用一个函数，表单里就多一项，内容是被调函数的契约。最后一行 `goal` 是要证的目标。调用方只看得到被调函数的契约，看不到它的函数体，所以每个函数可以单独证明。

实际项目里，你通常不用手写这么多。在 `proofs/Lib.antt` 里设一个默认策略，编译器会先拿它尝试所有证明目标，你只需要处理它啃不动的部分：

```antt
pub from Rattle.core.specs.Lemmas.Auto use auto as default_tactic
```

### 4.3 循环怎么证：不变式和度量

`max` 没有循环。看一个带循环的例子，在切片里找某个值的位置：

```rattle
#[total]
pub fn find(items: &[u32], key: u32) -> Option<usize>
    ensures hit { (i : ℕ) → result ≡ Some i → item_at items.now i ≡ Some key }
    ensures miss { result ≡ None → (i : ℕ) → item_at items.now i ≢ Some key }
{
    let mut i = 0;
    while i < items.len() {
        if items[i] == key {
            return Some(i);
        }
        i += 1;
    }
    None
}
```

两条 `ensures` 用中文读出来是：

- `hit`：如果返回 `Some(i)`，那么第 `i` 个元素就是 `key`。
- `miss`：如果返回 `None`，那么任何位置上都没有 `key`。

`miss` 有点难证，因为它说的是"所有位置都没有"，而循环每次只看一个位置。这时要给循环写一个**不变式**，也就是每转一圈都保持成立的事实。还要写一个**度量**，它是一个每圈都在变小的数，用来证明循环一定会结束。两者都放在 `proofs/Invariants.antt`：

```antt
abbrev pub find {𝓁} : find-given {𝓁, _}
find = record {
  loop-i = λ now. (j : ℕ) → j < now.i → get_elem? now.items.now j ≢ Some now.key;
  loop-i-measure = λ now. length now.items - now.i;
}
```

`loop-i` 说的是：下标小于当前 `i` 的位置都已经检查过，没有 `key`。`loop-i-measure` 是"长度减去 `i`"，每圈减 1，减到 0 循环就停。

有了不变式，默认策略能证掉大部分目标，`miss` 还剩一个要手写。官方 skill 文档里给出的答案只有两行：

```antt
pub find-returns-clause-miss {𝓁} : find-returns-clause-miss-goal {𝓁}
find-returns-clause-miss known _ i found = grind (elements, known.loop-i.invariant i)
```

它的意思是：循环退出时 `i` 已经不小于长度，不变式说下标小于 `i` 的位置都没有 `key`，再加上一条关于列表元素的引理 `elements`，`grind` 就能推出"任何位置都没有 `key`"。

注意不变式、度量和证明都没有写进 `src/`，业务代码保持原样。

### 4.4 真实的开发节奏

官方给 AI 准备的 skill 文档里，把开发流程写得很直白：

1. 写规格、代码和契约。
2. 运行 `bazel run //包名:crate名.dev`，小 crate 几秒出结果。
3. 输出里会列出每个还没证完的目标，附带当时能用的事实。
4. 对每个剩下的目标，先问它到底成不成立。不成立，就去加强不变式或被调函数的 `ensures`。成立，就补一条引理。
5. 构建以 0 退出，才算完成。

文档里还有一句很实在的话，预计要跑二十次以上。它还建议写完后故意改坏函数体，确认构建会拒绝，以此检查契约是不是写得太弱。形式化验证从来不是写一遍就过的事，Rattle 也没有假装它是。

### 4.5 一次完整的证明：从失败到通过

前面的例子都是已经能通过的成品。这一节拿 skill 文档里的一个小函数，从头走一遍。函数和规格的代码出自 skill 文档，目标的名字按编译器文档的命名规则推出。笔者没有实际运行，真实输出的细节以运行结果为准。

任务是从一组数里挑出小于 `limit` 的，按原来的顺序放进新数组。先写规格，放在 `specs/Lib.antt`：

```antt
abbrev pub below : ℕ → List ℕ → List ℕ
below _ [] = []
below limit (x ∷ rest) = cond (ltb x limit) [ x ] [] ++ below limit rest
```

规格是递归的。空列表的结果为空。非空时看第一个元素，小于 `limit` 就留下，再接上剩余部分的结果。`∷` 表示"把元素放到列表最前面"。

代码和契约：

```rattle
#[total]
pub fn small(items: &[u32], limit: u32) -> Vec<u32>
    ensures { result ≡ specs.below limit items.now }
{
    let mut kept = Vec::new();
    for &x in items {
        if x < limit {
            kept.push(x);
        }
    }
    kept
}
```

**第一轮：没写不变式。** 编译器停在循环上，要你给出 `loop-x` 的不变式，并打印一段可以直接粘贴的声明骨架。循环按 `for` 的变量 `x` 命名，`now.x-iterator` 表示循环还没处理的那部分列表。

**第二轮：写了一个太弱的不变式。** 最容易想到的事实是"`kept` 里的数都小于 `limit`"。它每圈都成立，"循环开始时成立"和"每圈保持"这两个目标都能过。卡住的是最后的 `returns`。循环结束时，已知的事实只有"`kept` 里的数都小于 `limit`"，推不出"`kept` 等于 `below limit items`"，因为它丢了两条信息：留下了哪些数，顺序是什么。按 skill 文档的做法，先问这个目标在已知事实下成不成立。不成立，就回去加强不变式。

**第三轮：写对不变式。**

```antt
loop-x = λ now. now.kept ++ below now.limit now.x-iterator ≡ below now.limit now.items.now;
```

读作"已经留下的，接上剩余部分按规格算出的结果，等于整个列表按规格算出的结果"。它把"过去做了什么"和"将来还要做什么"拼成最终答案，这是写循环不变式最常用的套路。

![循环不变式改了三轮：没写、太弱到写对](/img/rattle-loop-invariant.png)

三个目标这下各自有了着落：

- **开始时**：`kept` 为空，剩余部分就是整个列表。`[] ++ ys` 按 `++` 的定义直接算成 `ys`，策略自动处理。
- **每圈保持**：设剩余部分是 `x ∷ rest`。按规格，`below limit (x ∷ rest)` 展开成 `cond (ltb x limit) [ x ] [] ++ below limit rest`。在 `if` 的两个分支里，策略从测试条件得知 `ltb x limit` 的值，再用一次结合律 `(a ++ b) ++ c ≡ a ++ (b ++ c)` 就能对上。`below` 用 `abbrev` 定义，所以策略能看穿它。
- **退出时**：剩余部分为空，不变式变成 `kept ++ [] ≡ below limit items`，要推出 `kept ≡ below limit items`，还缺 `xs ++ [] ≡ xs` 这一步。

`[] ++ ys ≡ ys` 靠计算就能得到，因为 `++` 是按第一个参数递归定义的。`xs ++ [] ≡ xs` 却要对 `xs` 做归纳，而 Rattle 的策略不做归纳。好在标准库里已有 `append-nil` 和 `append_assoc` 两条引理，把它们加进默认策略的规则集就行：

```antt
pub ruleset default_tactic = (auto, append-nil, append_assoc)
```

构建以 0 退出，`small` 证完了。

**库里没有现成引理时，就自己证。** 写法是"分情况，再递归调用自己"。比如规格和代码切分列表的方式不一致时，常常需要这样一条引理：对两段拼起来的列表套用 `below`，等于分别套用再拼起来。

```antt
pub below-append : (limit : ℕ) (xs ys : List ℕ) → below limit (xs ++ ys) ≡ below limit xs ++ below limit ys
below-append _ [] _ = refl
below-append limit (x ∷ xs) ys = grind (append_assoc, below-append limit xs ys)
```

第二行处理空列表，按定义直接成立，`refl` 就是"两边算出来一样"。第三行处理 `x ∷ xs`，递归调用自己拿到 `xs` 上的结论，这就是归纳假设，再交给 `grind` 和结合律收尾。AnTT 会检查递归的参数确实在变小，所以这个"自己调用自己"是一次合法的归纳。

**最后，故意改坏它。** 把 `x < limit` 改成 `x <= limit`。如果 `x` 恰好等于 `limit`，代码会把它留下，规格却不要它，"每圈保持"在这个分支上变成假命题，构建失败。skill 文档建议每写完一个契约都这样试一次。改坏之后如果还能通过，说明契约根本没约束住这个行为。

## 五、和 Rust 不一样的五个地方

Rattle 的语法跟着 Rust 走，但有几处差别很能说明它的设计思路。

### 5.1 运算符本身就要证明

在 Rust 里，`a + b` 溢出时，debug 模式会 panic，release 模式默认回绕。Rattle 两样都不做，它要求你证明不会溢出：

| 你写 | 你要证明 |
|---|---|
| `a + b` 或 `a * b` | 不溢出 |
| `a / b` | `b` 不为零 |
| `a[i]` | `i` 不越界 |
| `n as u8` | 值放得下 |
| 浮点运算 | 结果不是 NaN |

证明过的检查不用在运行时再做一遍。仓库首页那个 `Vec` 访问函数就是这样，没有边界检查：

```rattle
#[total]
pub fn at(&self, index: usize) -> &T
    requires { index < length self.now }
    ensures { specs.IsAt self.now index result.now }
{
    unsafe { &*self.buffer.as_ptr().add(index) }
}
```

`requires` 把"下标不越界"交给每个调用方去证明。证明成立，运行时就可以省掉检查。很多人以为安全和性能必须二选一，这里两样都拿到了。

### 5.2 `unsafe` 也要证明

上面的例子直接用了裸指针。在 Rust 里，`unsafe` 块的正确性由开发者自己负责。在 Rattle 里，`unsafe` 只表示借用检查器管不了这一段，正确性改由程序逻辑来证明。官方的说法是，一个已验证、且不调用外部代码的程序没有未定义行为。

### 5.3 类型默认是线性的

Rust 的类型默认可以随意丢弃。Rattle 的类型默认必须被用掉恰好一次，离开作用域时还没用掉就报错。想要 Rust 那种行为，就写 `#[derive(Drop)]`。泛型参数也一样，要丢弃一个 `T`，得写 `T: Drop`。

### 5.4 函数能做什么，写在属性里

| 属性 | 含义 |
|---|---|
| 不写 | 没有未定义行为，但可能 panic 或不返回，也不能随意做 IO |
| `#[never_panics]` | 不会 panic |
| `#[total]` | 不会 panic，并且一定会结束 |
| `#[unconfined]` | 可以退出进程、做任意 IO，`println!` 就需要它 |

`#[total]` 的函数不能做 IO，因为系统调用可能阻塞。`println!` 要求函数是 `#[unconfined]`，而 unconfined 的函数既不能是 total，也不能写 `ensures`。所以一个打印结果的 `main` 没法承诺任何东西，契约只能放在它调用的函数上。

### 5.5 有一个 Rust 方言，可以渐进采用

在文件开头写 `#![dialect(Rust)]`，或者直接用 `.rs` 文件，就进入 Rust 方言。这时溢出和越界会 panic，NaN 也允许，行为接近普通 Rust。官方举了一个例子，下面这个函数一行契约都不写，Rattle 也能证明它内存安全：

```rattle
fn normalize(word: &str) -> String {
    word.chars()
        .filter(|c| c.is_alphabetic())
        .collect::<String>()
        .to_lowercase()
}
```

这只证明了安全，函数照样可能 panic 或算错。但它给已有代码提供了一个低门槛的入口。

## 六、把证明推到机器码

### 6.1 为什么编译器也要被证明

假设你严格证明了一段源码是对的。这段源码还要经过编译器，变成 CPU 能跑的机器码。编译器如果有 bug，你证明的就是一个和实际运行的东西不一样的程序。

学术界在这个问题上做了很多年。CompCert 是用 Coq 证明过的 C 编译器（Leroy, CACM 2009），CakeML 在 HOL4 里完成了编译器自举，一直证到机器码。Rattle 走的也是这条路，区别在于它面向的是一门带所有权、对标 Rust 的现代系统语言。

### 6.2 一条信任链

![Rattle 的信任链：绿色环节有证明，橙色环节靠信任](/img/rattle-trust-chain.png)

从上往下读：

1. **源码到 MIR**：MIR 是编译器的中间表示。这一步由前端完成，前端被证明内存安全，但它翻译得对不对是信任的。
2. **MIR**：MIR 有完整的形式语义。契约在这里变成证明目标，由 AnTT 检查。
3. **MIR 到可执行文件**：后端经过验证，每一步优化都要证明保持语义。它的定理叫 `IsCompiledFrom`，意思是可执行文件的每一次公平运行，都对应 MIR 的一次运行，两边发出的系统调用相同、顺序相同，结束方式也相同。
4. **可执行文件到模型**：上面的定理是在 x86 和 Linux 的数学模型上成立的，模型和真实机器是否一致靠测试。

仓库首页还说这个后端是 O3 级的，"能和 LLVM O3 竞争"，但仓库里没有给出对比数据，这一点目前只能当作官方说法。

Rattle 编译器本身也用 Rattle 写成。构建时先用 Cargo 编出 AnTT，再用 AnTT 运行一个小型的 Rattle 编译器，编出真正的编译器。之后编译器再重建自己四次，最后两次 O3 构建必须逐字节一致。

### 6.3 三个演示

**exprc：一行定理的编译器。** 这个编译器用 Rattle 写成，把一门简单的表达式语言编译成 x86 可执行文件。它的正确性定理就是 `compile` 函数的契约：

```rattle
pub fn compile(expr: Expr) -> Vec<u8>
    ensures { Prints result (twin.interpret expr) }
```

契约目前不能直接调用 Rattle 函数，所以契约要用到的函数，都在 `specs/` 里用 AnTT 再写一份"孪生"版本，也就是这里的 `twin`。twin 不用信任，因为 `interpret` 自己的契约就要求它的结果等于 `twin.interpret`，两边不一致就证不过去。

`Prints` 的含义是：在 x86 和 Linux 模型上，不管 Linux 怎么加载这个文件，每一次公平运行都会把这段文字写到标准输出，不做别的可见动作，然后以状态 0 退出。它的前提也写在定理里，比如标准输出已经打开，seccomp 没有拦截 `write` 和 `exit_group`，写标准输出不会失败。规格就是一个解释器，定理只有一行，前提全部摆在明面上。

**zlib：连汇编都证明了。** 官方用 Rattle 实现了三版 zlib 压缩和解压：一版移植 lean-zip 的算法，一版换成更快的算法，一版在更快的算法里加上手写的 AVX-512 内联汇编。三版证明的是同一个定理，标准都是一个约 500 行、照着 RFC 写的参考解码器。`decompress` 的契约把三种结果都写清楚了：

```rattle
pub fn decompress(stream: &[u8], out: &mut [u8]) -> Result<usize, Error>
    ensures {
        elim result [
          | Ok n ↦ (n ≤ length out.new) × (twin.decode stream.now ≡ Some (take n out.new))
          | Err Error.Invalid ↦ twin.decode stream.now ≡ None
          | Err Error.TooSmall ↦ (all : List ℕ) → twin.decode stream.now ≡ Some all → length out.new < length all
        ]
    }
```

成功时，写出来的内容等于参考解码器的结果。返回 `Invalid`，说明数据流本身就是坏的。返回 `TooSmall`，说明缓冲区确实放不下。

性能方面，官方初步数据是整文件解压大约比 libdeflate 快 1.5 倍。这个数字要带着条件读。它是在单一处理器（AMD Zen 5）上调优的，报告结果用的是 42 个没参与调优的公开文件，实现里还缺少流式处理和预设字典。官方自己也说，这些数据只是为了展示 Rattle 能做到什么，不代表这是最好的 zlib。

**光线追踪：证明反过来查出了场景的错误。** 它的规格是一个基于实数的路径追踪器，大约 170 行 AnTT。官方证明了两件事：规格在极限下收敛到渲染方程，两个实现都满足规格。快的那个实现用了 SIMD、BVH 加速结构和多线程。

性能对比的基线是一个调用 Intel Embree 的 C++ 渲染器。在几百万个形状的大场景上，Rattle 版耗时是它的 0.9 到 1.0 倍，小场景上是 1.2 到 1.6 倍。这组数据是在共享的 12 核云主机上测的，用的是较早版本的编译器，两次运行之间的比值能差 10% 左右，测试代码也没有放进仓库。

这个例子更有价值的地方在证明过程本身。渲染方程并不是对每个场景都有唯一解，为了证明收敛，团队必须先说清楚什么样的场景是"退化"的。比如一个完全密封的房间，墙面全白、一点光都不吸收，里面还点着灯，光会无限累积下去，房间理论上无限亮。他们给场景加了几条条件，然后拿这些条件去检查自己的演示场景，结果发现了 bug：`town` 场景里有 64 处不同颜色的形状共享了一小片表面，`hall` 场景里有 675 个形状在某个颜色通道上反射全部光线。

证明除了检查代码，也会逼着你把规格本身想清楚。

## 七、不只是一门语言：AnTT 和 x86 模型

Rattle 的两块地基本身就很有分量。

**AnTT 能检查研究级数学。** 它实现的是笛卡尔立方类型论，和 Cubical Agda 是一个谱系。仓库把 Lean 的 Mathlib 几乎整个翻译了过来，230,940 条定理里只差 88 条，官方说 16 核冷启动检查大约 6 分钟。它还检查了一份广义黎曼猜想（针对狄利克雷 L 函数）的 Lean 证明，翻译后有 1.4 GB 的证明项。这份证明出自 Levent Alpöge，Lean 文本由 Claude 写成，目前还没有经过同行评审。

**x86 模型能跑真实软件。** 这个模型能从复位开始，在四个处理器上把 Linux 7.0 启动到 shell，GCC 能在模型上编译程序，CPython、带 JIT 的 OpenJDK 和 nginx 都能跑，Doom 也能画出画面，甚至能在模型上运行 Lean，检查一个关于这个模型自己的证明。官方也提醒，能跑起来只说明模型能执行这些程序，这些示例对模型规则的检验其实很弱。他们故意弄坏模型的规则，很多示例照样能跑通。

## 八、进阶：它站在什么位置

这一节面向熟悉形式化验证的读者，可以跳过。

### 8.1 和同类工具比

| 工具 | 写代码用的语言 | 证明怎么做 | 证明停在哪里 | 之后要信任什么 |
|---|---|---|---|---|
| Verus | Rust | SMT 求解器自动证明 | Rust 源码 | rustc、LLVM、SMT 求解器 |
| Creusot | Rust | 翻译到 Why3，主要靠 SMT | Rust 源码 | rustc、LLVM、Why3 |
| Dafny | Dafny | SMT 求解器自动证明 | Dafny 源码 | 编译到 C#、Go 等之后的工具链 |
| F*（Low*） | F* | 依赖类型加 SMT | 生成的 C 代码 | C 编译器 |
| CompCert | C | Coq 证明编译器本身 | 汇编 | 部分前端、汇编器、链接器 |
| CakeML | ML 方言 | HOL4 | 机器码 | HOL4 内核、处理器模型 |
| Rattle | 类 Rust | AnTT，依赖类型加策略 | x86 机器码（在模型上） | 前端、AnTT、x86 和 Linux 模型 |

Verus 和 Creusot 离普通 Rust 开发者最近，证明主要交给 SMT 自动完成，代价是证明停在源码层。Rattle 证得更深，代价是要换一门语言，证明也更依赖手写和策略。

### 8.2 逻辑底座

Rattle 的程序逻辑是一套并发分离逻辑，直接建立在 Iris 和 RustBelt 这一系列研究之上，借用检查器则沿用 Polonius 的思路。几个关键设计：

- 一个函数的含义是一棵"选择树"，契约是关于这棵树运行过程的谓词。
- 调用方只看被调函数的契约，看不到函数体，所以证明可以按函数拆开，最后由一条定理把所有 crate 连起来。
- 借用检查器本身不受信任。它的输出会生成证明，再交给 AnTT 检查。

想深入的读者可以从仓库的 `rattle/logic/README.md` 读起。

## 九、冷静一下：它现在还不能信什么

官方的威胁模型文档写得很坦诚，下面这几条值得每个人记住。

### 9.1 信任链上还有没证明的环节

- **前端的翻译没有证明。** 前端被证明内存安全，但从源码到 MIR 的这一步是信任的。官方承认前端会静默地错误编译一些程序，比如选中一个你意想不到的方法。这时证明描述的是前端生成的 MIR，跟你读到的源码对不上。
- **AnTT 的内核很新。** 官方原话是没有人逐行读过它的内核，文档记录了内核给出过五次错误答案，其中四次来自现在的主内核。另有一个较慢的内核，官方证明了它接受的无公理定义有模型，但证明没覆盖周围的代码，也没有公开。第十一节会专门讨论检查器的可靠性。
- **x86 模型是测试出来的。** 它和真实 CPU、真实 Linux 一致，靠的是测试，没有证明。它还假设 CPU 和内核都没有 bug，没有调试器附加在进程上，程序也不会通过 `/proc/self/mem` 改自己的内存。
- **`rattle` 编译器的可执行文件本身没验证**，因为它静态链接了 AnTT 和 musl。
- **调用 C 代码时，C 函数的契约直接被当作公理。** 一条假公理就能让所有保证失效。

### 9.2 规格写错了，证明再严格也没用

这是形式化验证最根本的限制。

举个例子。你要一个去重函数，规格只写了"输出里没有重复元素"。一个永远返回空列表的函数满足它，一个只保留第一个元素的函数也满足它。规格漏了"输入里出现过的元素都要保留"和"输出里不能凭空多出元素"，证明可以完全正确，程序却不是你要的。这和开头那个 `clear()` 是同一个问题。

Rattle 的文档还记录了一个更隐蔽的坑。契约里的模式写 `Some LIMIT`，本意是"等于常量 LIMIT 的 Some"，实际上 `LIMIT` 会被当成一个新变量，匹配任何 `Some`。契约看着很强，其实什么都没约束。官方给 AI 的 skill 里专门写了一条规矩，不许靠弱化契约或加强 `requires` 来让证明通过。显然作者很清楚，AI 最容易钻空子的地方就是规格。

### 9.3 有些事它完全不管

- 栈溢出和堆耗尽。官方说得很直接，一个启动就栈溢出的程序能"满足"任何契约，所以程序还是得真跑一跑。
- 运行时间、内存用量和侧信道攻击。
- IO 契约描述的是程序发出了哪些系统调用，不保证文件最终写成了什么样。

### 9.4 代价有多大：和 seL4 比一比

笔者重新统计了三个演示的行数，这次去掉了空行和注释：

| 演示 | 代码 `src/` | 规格 `specs/` | 证明 `proofs/` | 证明 ÷ 代码 |
|---|---|---|---|---|
| zlib | 6,258 | 4,938 | 11,352 | 1.8 |
| 光线追踪 | 5,325 | 6,904 | 16,596 | 3.1 |
| exprc | 713 | 377 | 3,081 | 4.3 |

作为参照，seL4 是 8,700 行 C 代码，证明一共 20 万行 Isabelle 脚本，比例大约 23 比 1。表面上看，Rattle 把证明量压低了一个数量级。这个结论站不住，原因有四个。

1. **口径不同。** seL4 的 20 万行包含验证框架、通用库和自动生成的证明。上表只算了演示自己的目录，Rattle 的程序逻辑（约 39 万行 AnTT）和标准库的规格与证明（约 44 万行 AnTT）都没算进去。算上这些地基，比例会完全不同。反过来说，地基是所有程序共用的，写第二个、第三个程序时不用再付一次。seL4 论文也估计，用同样的方法再验证一个新内核，内核专属的证明可以从 11 人年降到 6 人年。
2. **证的东西不同。** seL4 证的是整个内核的功能正确性，规格本身就很大，光抽象规格就花了 4 人月。Rattle 的演示挑的都是规格很小的问题。exprc 的规格是一个解释器，zlib 的是 500 行参考解码器，光线追踪的是 170 行 AnTT。规格小、实现复杂，正是形式化验证最划算的场景。
3. **自动化程度不同。** Rattle 的借用检查器自动处理大部分内存推理，默认策略吃掉大量算术和列表目标，人或 AI 只写剩下的部分。
4. **演示自身也有偏差。** zlib 的 `src/` 里包含参考解码器和三套实现，参考解码器其实属于规格。exprc 规模小，固定成本占比高，所以比例反而最大。

所以表里的 1.8 到 4.3 倍（约两到四倍）和"23 倍"不能直接比，也说不出"成本降了一个数量级"。比较稳妥的说法是，对规格小、实现复杂的问题，在地基足够厚之后，单个程序的证明量可以压到代码的几倍。这几倍要花多少人力或算力，仓库没有给数据。

还有一点要补充。`specs/` 也比"500 行参考解码器"这个说法大得多，好在里面的引理本身经过证明，人只需要审它们的陈述，不用审证明过程。

代码风格也要迁就证明器。官方建议少用迭代器链和捕获 `&mut` 的闭包，`dyn` 和 `Cell` 也尽量避开，多用朴素的 `for` 循环。裸指针需要手写分离逻辑证明，工作量大得多。

知乎上，用户酱紫君在[这个问题](https://www.zhihu.com/question/2117419187467559323)下批评得很尖锐，认为形式化验证会让业务代码膨胀，耗光模型的注意力。这个批评一半是对的，证明的总量确实大，代码也确实要按证明器喜欢的方式写。另一半对 Rattle 不太准确，因为不变式、度量和证明都放在单独的文件里，`src/` 里通常只多出几行契约。

## 十、AI 在这里到底做了什么

"AI 写证明、人审规格"是 Rattle 的设计前提，仓库里能找到的证据有这些：

- **AnTT 的新内核和 elaborator 由 AI 代理编写。** 威胁模型文档说，这两部分是 AI 代理在 2026 年 12 月写成的。新内核接受了旧内核接受的约一百万个条目。往内核里人为植入 7,081 处错误，测试抓到 4,710 处，剩下的大多被论证为无害。
- **安全审计大量交给了 AI 代理。** 前端和 trait 求解器被 AI 代理攻击过，契约的表述方式和证明器也是。其中一次用了一千多条假命题去骗证明器，没有一条得到错误的判定，但找到了几种让源码"看着和实际意思不一样"的写法。
- **仓库附带两份给 AI 用的 skill**，分别教它写 Rattle 和 AnTT，前面引用的开发流程就出自这里。

仓库没有公布 AI 写这些证明花了多少时间和算力，所以"AI 让形式化验证变得便宜"还只是一个方向，不是已经算清的账。外部研究给了一些参考。AutoVerus 用大模型为 Rust 代码自动生成 Verus 证明，在 150 个任务的 Verus-Bench 上证出了 137 个，其中一半以上在 30 秒或 3 次模型调用以内完成（Yang et al., OOPSLA 2025）。

## 十一、最大的张力：检查器本身靠得住吗

整篇文章都建立在一个前提上，AI 可以犯错，只要检查器可靠。这个前提值得单独审一审，仓库自己的文档就给出了不少反面材料。

### 11.1 "检查比证明容易"在原理上成立

证明助手领域有一条老原则，叫 de Bruijn 准则。证明可以由任意复杂的程序生成，但最后要交给一个足够小、足够简单的内核重新检查。内核对了，生成证明的程序有多少 bug 都不影响结论。Rattle 就是这样设计的，借用检查器、证明生成器和各种策略都不受信任，它们的产物都要过 AnTT 的内核。

### 11.2 工程上，漏洞出在内核周围

AnTT 的攻击记录（`antt/docs/soundness-record.md`）统计了已知的"假命题被判为成立"的情况，一共 31 起。其中内核 5 起（现在的主内核 4 起，旧内核 1 起），elaborator 5 起，缓存 21 起。截至发布，还有 8 起没有关闭。

![31 起已知误判的出处：缓存 21 起、内核 5 起、elaborator 5 起](/img/rattle-soundness-record.png)

这三处对应三个容易被忽略的环节：

- **缓存。** 为了让大项目检查得快，AnTT 按声明缓存检查结果。缓存一旦过期或被混用，就可能沿用旧结论。官方自己说缓存是最弱的一环，要求正式出结论时用一个空的缓存目录。
- **elaborator。** 它把源码翻译成内核能读的项。翻译错了，内核检查的就是另一个命题。内核只能保证"这个项有这个类型"，管不了"这个类型是不是你想表达的意思"。这和前面说的"规格写错"是同一类问题，只是发生在工具内部。
- **内核本身。** 主内核上线后有 4 次证出了假命题，其中两次是 32 位计数器溢出，要几十 GiB 内存才能触发。

可信代码的体量也不算小。按 AnTT 的概览文档，主内核约 1.7 万行，把项交给内核的代码约 8 千行，缓存的读取和规则又有约 2.4 万行。

### 11.3 同一个模型家族写，同一个模型家族攻

AnTT 的概览文档说，它只有三个月大，两个内核和 elaborator 的核心才写了几天。除主内核外，这里没有哪个检查器是另起炉灶独立写的，较慢的那个内核也是从主内核移植来的。整个系统由同一个模型家族编写，也由同一个模型家族攻击，还没有外部人员审计过。

这一点比任何一个具体 bug 都重要。安全工程有个常识，冗余要起作用，各环节的出错方式就必须相互独立。写代码的 AI 和找漏洞的 AI 如果有相同的盲区，攻击测试就会系统性地漏掉同一类问题。官方自己给了三个估计，旧代码里大约还剩 150 到 200 个缺陷，其中可能有 1 到 8 个能经由缓存或宿主程序让假命题过关，内核里还有 0 到 2 个。

### 11.4 官方准备的几道防线

按强度从低到高：

1. 用空的缓存目录重新检查，排除缓存问题。
2. 用 `antt-core` 加上较慢的那个内核再查一遍。官方证明了这个内核接受的无公理定义在 Lean 里有模型，只是证明没覆盖它周围的代码，也没有公开。
3. 用 `recheck.sh` 只靠 AnTT 重新检查程序的判定，再让一个小型的验证后端重新编译被证明的 MIR。这样连 `rattle` 编译器本身也可以不信任。

这些办法都在降低单点出错的概率，但本质上还是"多查几遍"。要真正让人放心，还需要独立团队写的第二个检查器、外部审计，以及更多真实用户。

### 11.5 这对"AI 写证明"意味着什么

"检查比证明容易"在数学上没有错，但它的前提是检查器本身正确，而检查器也是软件。AI 让写证明变便宜之后，可信基里经过取舍后剩下的那部分，也就是内核和 elaborator，再加上缓存规则和规格本身，就成了整个体系的瓶颈。这些部分恰恰最不适合交给同一个 AI 去写、再交给同一个 AI 去审。Rattle 至少把这个问题完整地摊在了文档里，这本身就很有参考价值。

## 十二、想上手怎么开始

- **环境**：x86-64 Linux，CPU 支持 AVX2，16 GiB 内存起步，从源码构建要 32 GiB、四到六小时，还需要 rustup、gcc 和 Bazelisk。目前只支持 x86-64 Linux，没有包管理器，依赖 Bazel 管理。
- **先跑起来**：构建完成后，`echo hello | bazel run //tests/programs/cat` 会证明并运行一个复制输入的小程序。想跳过证明快速试语法，可以用 `rattle build --unproved`，但这种构建没有任何保证。
- **阅读顺序**：先读 `rattle/docs/GUIDE.md`，再读 AnTT 的 `antt/docs/primer.md`，遇到具体问题查 `rattle/docs/REFERENCE.md`。
- **交给 AI**：把仓库 `skills/` 下的两份 skill 放进你所用工具的 skill 目录。它们遵循 Agent Skills 格式。
- **找例子照抄**：skill 文档里有一张"做什么任务就从哪个例子开始"的对照表，比如标准输入输出从 `tests/programs/cat` 开始，递归数据结构和编译器从 `examples/exprc` 开始。

## 十三、这和普通工程师有什么关系

Rattle 能不能成为主流语言，现在很难说。它代表的方向倒是已经很清楚。

**工程师的重心会往规格那边移。** AI 写代码、写证明的速度会越来越快，人能把住的关口是规格。把"我要什么"准确地写下来，写到连 `clear()` 都钻不了空子，这个能力会越来越值钱。

就算你永远不碰 Rattle，下面三个习惯今天就能用上：

1. **写函数前，先用一句话写下前置条件和后置条件。** 比如"调用前 `index` 小于长度；返回后结果等于第 `index` 个元素"。很多 bug 在这一步就会暴露。
2. **写循环时，想清楚它的不变式。** 每转一圈什么事实保持不变？循环结束时，这个事实加上退出条件能不能推出你要的结果？说不清楚的循环，往往就是有 bug 的循环。
3. **写完测试，问一句"空实现能不能通过"。** 如果一个什么都不做、或者把数据清空的实现也能通过你的测试，测试就漏了关键性质。排序的测试应该同时检查"有序"和"元素一个不少"。

1949 年，Alan Turing 在剑桥的一次会议上讲了怎么检查一个大程序是否正确，那篇报告叫 *Checking a Large Routine*。七十多年后，Rattle 把这件事从源码一路做到了机器码，也把每一环哪里有证明、哪里靠信任写得清清楚楚。它能走多远还要看前端和内核能不能补上证明，AI 写证明的成本能不能真正降下来。

## 参考

**Rattle 仓库**（commit `3237c149`，https://github.com/anthropics/rattle）

- 语言指南：`rattle/docs/GUIDE.md`
- 威胁模型：`rattle/docs/THREAT_MODEL.md`、`rattle/docs/THREAT_MODEL_DETAILS.md`
- 后端定理：`rattle/compiler/backend/refinement/README.md`
- 程序逻辑：`rattle/logic/README.md`
- 演示：`rattle/examples/exprc`、`rattle/examples/zlib`、`rattle/examples/ray_tracer`
- AnTT：`antt/README.md`、`antt/docs/primer.md`、`antt/mathlib/README.md`、`antt/docs/overview.md`、`antt/docs/soundness-record.md`
- 证明目标的命名规则：`rattle/compiler/proving/derivation/README.md`
- 重新检查判定：`rattle/bootstrap/recheck/README.md`
- x86 模型示例：`x86-model/x86-examples/README.md`
- 给 AI 的 skill：`skills/rattle/SKILL.md`、`skills/antt/SKILL.md`

**论文与外部资料**

- C. A. R. Hoare. An Axiomatic Basis for Computer Programming. CACM, 1969.
- G. Klein et al. seL4: Formal Verification of an OS Kernel. SOSP, 2009.
- X. Leroy. Formal Verification of a Realistic Compiler. CACM, 2009.
- R. Kumar et al. CakeML: A Verified Implementation of ML. POPL, 2014.
- J. T. Kajiya. The Rendering Equation. SIGGRAPH, 1986.
- R. Jung et al. RustBelt: Securing the Foundations of the Rust Programming Language. POPL, 2018.
- C. Yang et al. AutoVerus: Automated Proof Generation for Rust Code. OOPSLA, 2025. https://arxiv.org/abs/2409.13082
- A. M. Turing. Checking a Large Routine. 1949.
- 知乎问题：如何评价 Anthropic 公司发布的编程语言 Rattle？ https://www.zhihu.com/question/2117419187467559323
