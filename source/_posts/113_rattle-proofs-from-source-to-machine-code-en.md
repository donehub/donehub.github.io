---
title: "Making AI Deliver a Proof: Inside Anthropic's Rattle"
date: 2026-12-20
categories: AI
tags: [Rattle, Formal Verification, Anthropic]
lang: en
---

On December 17, 2026, Anthropic published the Rattle repository for the first time (commit `3237c149`). The project is a research preview: the team states it is unmaintained, accepts no contributions, and has not been security-audited. This article is based on that release; the code and numbers come from the repository's documentation and examples, with external data cited where it appears. The performance figures are the team's preliminary results, and I did not reproduce them. Building Rattle requires x86-64 Linux, 32 GiB of memory and four to six hours; I had no such environment, so nothing here comes from running it. Two reading notes: `rattle` and `antt` code blocks have no syntax highlighting on most platforms, so read `rattle` as Rust and look up the `antt` symbols in the table in section 4; the full read takes about 40 minutes, and subsections marked "advanced" can be skipped without losing the main thread.

Rattle addresses a concrete problem: as AI writes more and more of the code, reading it by hand and sampling it with unit tests no longer tells us whether it is correct. Its answer is to have AI deliver a mathematical proof alongside the code and let a machine check it. The proof does not stop at the source; it runs all the way down to x86 machine code and finally rests on a mathematical model of x86 processors and Linux processes. The language itself looks like Rust, functions carry contracts, and contracts and proofs are written and checked in a proof assistant called AnTT.

The design rests on an explicit premise: AI writes the code and the proofs, and humans review only the specs. The spec therefore becomes the foundation of every conclusion; if the spec is wrong, no proof, however rigorous, means anything. Parts of the trust chain remain unproved, and the front end is known to miscompile, so at this stage this is a research result. The more awkward problem is AnTT itself, the checker that verifies the proofs: its new kernel and elaborator were written by AI agents, and it faces attacks from the same model family. Whether the checker can be trusted is the softest spot in the whole idea.

<!-- more -->

## 1. A memory-safe sort that is completely wrong

Suppose you ask AI to write a sorting function in Rust, and it hands back this:

```rust
fn sort(data: &mut Vec<i32>) {
    data.clear();
}
```

The code compiles. Nothing goes out of bounds, there are no dangling pointers, and there are no data races. Checked against "the result is sorted", it passes too, because an empty array is sorted. It just deleted all your data.

Rust's borrow checker cannot catch this kind of bug. What it polices is whether memory gets corrupted. It has no idea you wanted a sort, let alone that not one element may go missing.

![A memory-safe, completely wrong sort: it compiles and passes the sorted check, while all the data is deleted](/img/rattle-clear-sort-en.png)

AI can write tens of thousands of lines a day. A person cannot read that fast, and unit tests only sample. So why should we believe the code is right?

Rattle, open-sourced by Anthropic in December 2026, gives one answer. Have AI deliver a mathematical proof along with the code, and let a machine check the proof. What follows starts from the most basic concepts and follows the proof all the way down to the machine code the CPU executes.

## 2. How testing and proving differ

Start with a simple function, the larger of two 64-bit unsigned integers.

Testing picks a few inputs and runs them. `max(3, 5)` returns 5, fine. But `max(3, 6)`? That one was never run, so strictly speaking you do not know. Two 64-bit integers give 2¹²⁸ combinations, about 3.4×10³⁸. Even at a trillion tests a second, that takes about 10¹⁹ years, far longer than the age of the universe.

Proving handles it with a case split:

- If `a > b`, the function returns `a`. `a` is bigger than `b` and is one of the inputs, so it meets the requirement.
- Otherwise the function returns `b`. `b` is no smaller than `a` and is also one of the inputs, so it meets the requirement as well.

Two cases cover every input; a few lines dispose of 2¹²⁸ combinations at once.

![Testing samples a few points; proving covers the whole input space by case split](/img/rattle-test-vs-proof-en.png)

This method has a classic notation, the Hoare triple:

```
{P}  C  {Q}
```

`P` is the precondition: what must hold before the call. `C` is the program. `Q` is the postcondition: what is guaranteed once the program finishes. Tony Hoare proposed it in 1969, and for the decades since, academia has worked on using it to prove real programs.

If the method has been around that long, why has it never caught on? Because it is expensive. A 2009 paper on the seL4 microkernel gave the bill. For a kernel of 8,700 lines of C, the abstract spec took about 4 person-months. Including the Haskell prototype, spec and implementation came to about 2.2 person-years. The proof took about 20 person-years and 200,000 lines of Isabelle scripts, of which roughly 9 person-years went into reusable tools and libraries and about 11 into proofs specific to seL4 (Klein et al., SOSP 2009). An ordinary company cannot afford that.

AI has a chance to change this arithmetic because of an asymmetry. Finding a proof is hard; checking one is easy, and checking can be handed entirely to a machine. AI can fail a hundred times. As long as the proof it finally submits passes the checker, how many attempts it burned changes nothing. We do not need an AI that never makes a mistake; we need a reliable checker and a spec that says the right thing.

Rattle is designed around that idea.

## 3. What Rattle is

The Rattle repository really holds three things:

| Component | What it is | Role in the system |
|---|---|---|
| Rattle | A programming language whose syntax and borrowing rules follow Rust, with linear types by default | Where code is written |
| AnTT | A proof assistant, the same kind of tool as Lean and Agda | Where specs and proofs are written; also checks proofs |
| x86-model | A mathematical model of x86 processors and Linux processes | Where proofs end: the stand-in for what the CPU actually does |

A Rattle project (a crate) spreads its content across three directories:

- `src/` holds code, with contracts on functions stating what they need and what they guarantee.
- `specs/` holds specs: AnTT definitions of the mathematical concepts the contracts mention.
- `proofs/` holds proofs showing why the code satisfies the contracts.

To learn what a crate promises, you only need to read the contracts and `specs/`. `proofs/` can be as messy as it likes: AnTT checks every entry, and a failed check fails the build. Rattle also requires that a spec never refer to anything in `proofs/`, that a proof never leave a hole, and that a crate never declare its own axioms. When a classical axiom such as the law of the excluded middle or the axiom of choice is needed, it is listed explicitly in the Bazel file, and verification prints every axiom that was used.

The division of labour is clear. Humans review specs, AI writes code and proofs, AnTT checks proofs. The proof layer is not meant to be read by anyone, and that is the pivot the whole design turns on.

![Rattle's three pieces, three directories and division of labour](/img/rattle-three-pieces-en.png)

## 4. Reading an example

### 4.1 What a contract looks like

The `max` in the official tutorial uses `u8`. The idea is the same as in the previous section:

```rattle
#[total]
pub fn max(x: u8, y: u8) -> u8
    ensures { result ≡ specs.larger x y }
{
    if x < y { y } else { x }
}
```

Remove the `#[total]` line and the `ensures` line and what remains is a piece of Rust. The two new pieces are:

- `#[total]` asks you to prove the function always terminates and never panics. Strictly speaking, "always terminates" assumes no thread is starved.
- `ensures { ... }` is the postcondition. The braces hold a mathematical proposition. It is never executed. `result` is the return value, and `specs.larger x y` calls a function defined in the spec.

`larger` is defined in `specs/Lib.antt`:

```antt
abbrev pub larger : ℕ → ℕ → ℕ
larger x y = cond (ltb x y) y x
```

The first line says `larger` takes two natural numbers (ℕ) and returns one. The second defines it: `ltb x y` tests `x < y`, `cond` is if-else, so the whole line reads "if `x < y`, take `y`; otherwise take `x`".

![Anatomy of the max contract: the total attribute, the ensures postcondition, and specs.larger](/img/rattle-contract-anatomy-en.png)

The table below lists the main pieces of AnTT syntax used in this article:

| Form | Meaning | Analogy |
|---|---|---|
| `f x y` | function call, no parentheses | `f(x, y)` |
| `≡`, `≢` | equal, not equal | `==`, `!=` |
| `×` | and | `&&` |
| `→` | implies; in a type, a function | "if ... then ..." |
| `(i : ℕ) → P` | for every natural number `i`, `P` holds | "for all i" |
| `λ x. ...` | anonymous function | `\|x\| ...` |
| `abbrev pub` | public definition whose body proofs may unfold | `pub fn`, plus "inlineable" |
| `cond`, `ltb` | if-else, less-than | `if`, `<` |
| `get_elem? xs i` | element `i` of a list, possibly empty | `xs.get(i)` |
| `{𝓁}` | universe-level parameter; copy it into every proof | treat as boilerplate |
| `⟦ P ⟧` | wraps proposition `P` as a term for use in types and record fields | quoting a proposition |
| `⊤` | trivially true (the top type) | no constraint on the result |
| `inl`, `inr` | the left and right injections of a sum type | `Ok`, `Err` |
| `↦` | binds a variable in a branch | `=>` |

In contracts and specs, values are treated as mathematical objects. This mapping is the key to reading a Rattle contract:

| In code | In the contract |
|---|---|
| `u8`, `u64` and `usize` | natural numbers ℕ (subtraction stops at zero) |
| signed integers such as `i32` | integers ℤ |
| `Vec<T>`, arrays | lists `List T` |
| `x: &T` | `x.now`, the value it points to |
| `x: &mut T` | `x.old` is the value before the call, `x.new` the value when the borrow ends |
| `Box<T>` | just `T` |

With `old` and `new`, mutation fits into contracts too. The contract of `Vec::push`, for instance, says the new list is the old list followed by `value`:

```rattle
pub fn push(&mut self, value: T)
    ensures { self.new ≡ self.old ++ [ value ] }
```

### 4.2 What a proof looks like

The Rattle compiler organises everything a function has to prove into a form waiting to be filled in. For `max`, the form is called `max-needs` and has a single field, `returns`: prove that the return value satisfies `ensures`. Writing the proof means filling that form in:

```antt
pub max {𝓁} : needs.max-needs {𝓁}
max = record { returns = λ known. elim known.if-x-y.branch [ inl way ↦ grind_qf | inr way ↦ grind_qf ] }
```

Piece by piece:

- `record { returns = ... }` fills in the `returns` field of the form, much like constructing a struct in Rust.
- `λ known. ...` is a closure. Its parameter `known` carries every fact known at that point in the run.
- `known.if-x-y.branch` records which branch `if x < y` took. `elim` is like `match`: one case per branch.
- `grind_qf` is an automatic tactic that searches for a proof using equalities and arithmetic.

This is the machine version of the case split in section 2.

What do the entries in a form look like in practice, one proof obligation each? The official exprc example printed the obligations the compiler generates for `interpret` (abridged):

```text
args : { expr : RefValue expr-Expr-Value; }
eval : { result : ℕ; ensures : { value : ⟦word result ≡ twin.eval self.now⟧ … }; range : eval.result < (2 ^ 64); }
cast_signed : { result : ℤ; ensures : … }
to_string-text : { result : string-String-Value; ensures : … }
push : { result : ⊤; ensures : { value : ⟦self.new ≡ self.old ++ specs.utf8.encode character⟧ … } }
goal returns : ⟦result ≡ twin.interpret expr.now⟧
```

Every call in the function body adds one entry to the form, holding the callee's contract. The final line, `goal`, is what has to be proved. A caller sees only the contract of the function it calls, never the body, which is what lets each function be proved on its own.

In a real project you rarely write that much by hand. Set a default tactic in `proofs/Lib.antt`, and the compiler tries it on every goal first. You only handle what it cannot chew through:

```antt
pub from Rattle.core.specs.Lemmas.Auto use auto as default_tactic
```

### 4.3 How a loop gets proved: invariant and measure

`max` has no loop. Take one that does: finding the position of a value in a slice.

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

Read aloud, the two `ensures` clauses say:

- `hit`: if it returns `Some(i)`, the element at `i` is `key`.
- `miss`: if it returns `None`, `key` is at no position at all.

`miss` is the hard one, because it claims something about every position while the loop looks at one position per round. The tool for this is a **loop invariant**: a fact that holds on every iteration. Along with it goes a **measure**: a number that shrinks each round, which proves the loop terminates. Both go in `proofs/Invariants.antt`:

```antt
abbrev pub find {𝓁} : find-given {𝓁, _}
find = record {
  loop-i = λ now. (j : ℕ) → j < now.i → get_elem? now.items.now j ≢ Some now.key;
  loop-i-measure = λ now. length now.items - now.i;
}
```

`loop-i` says: every position below the current `i` has been checked and none holds `key`. `loop-i-measure` is length minus `i`, down by one every round. When it reaches zero the loop stops.

With the invariant in place, the default tactic closes most goals and only one case of `miss` is left to write by hand. The official skill document gives a two-line answer:

```antt
pub find-returns-clause-miss {𝓁} : find-returns-clause-miss-goal {𝓁}
find-returns-clause-miss known _ i found = grind (elements, known.loop-i.invariant i)
```

Which says: when the loop exits, `i` is already at least the length. The invariant says no position below `i` holds `key`. Add one lemma about list elements, `elements`, and `grind` derives that no position holds `key` at all.

Note that the invariant, the measure and the proof never enter `src/`. The application code stays as written.

### 4.4 The real development rhythm

The skill document the team wrote for AI puts the workflow plainly:

1. Write the spec, the code and the contracts.
2. Run `bazel run //<package>:<crate>.dev`. A small crate gives an answer in seconds.
3. The output lists every goal not yet proved, with the facts available at that point.
4. For each remaining goal, first ask whether it is actually true. If not, strengthen the invariant or a callee's `ensures`. If it is, add a lemma.
5. Only when the build exits 0 is the work done.

The document also says something honest: expect to run it twenty times or more. It suggests deliberately breaking the function body after each contract and confirming that the build rejects it, as a check that the contract is not too weak. Formal verification was never a write-once affair, and Rattle does not pretend otherwise.

### 4.5 One complete proof, from failure to passing

The examples so far are all finished products that already pass. This section takes one small function from the skill document and walks it from the beginning. The function and spec come from the skill document. The goal names are derived from the naming rules in the compiler documentation. I did not run it, so the details of real output are subject to an actual run.

The task is to pick, from a list of numbers, those below `limit`, keeping their original order, into a new array. First the spec, in `specs/Lib.antt`:

```antt
abbrev pub below : ℕ → List ℕ → List ℕ
below _ [] = []
below limit (x ∷ rest) = cond (ltb x limit) [ x ] [] ++ below limit rest
```

The spec is recursive. An empty list gives an empty result. For a non-empty list, look at the first element: keep it if it is below `limit`, then append the result for the rest. `∷` means "put the element at the front of the list".

Code and contract:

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

**Round 1: no invariant.** The compiler stops at the loop, asks you for an invariant on `loop-x`, and prints a declaration skeleton you can paste. The loop is named after the `for` variable `x`. `now.x-iterator` is the part of the list the loop has not processed yet.

**Round 2: an invariant that is too weak.** The first fact that comes to mind is "every number in `kept` is below `limit`". It holds every round, and both "holds on entry" and "preserved" pass. What sticks is the final `returns`. When the loop exits, the only known fact is that every number in `kept` is below `limit`, and `kept ≡ below limit items` cannot be derived from it, because two things were dropped: which numbers were kept, and in what order. The skill document's advice is to first ask whether the goal holds given the known facts. It does not, so go back and strengthen the invariant.

**Round 3: the right invariant.**

```antt
loop-x = λ now. now.kept ++ below now.limit now.x-iterator ≡ below now.limit now.items.now;
```

Read it as: what has already been kept, appended to what the spec computes for the remainder, equals what the spec computes for the whole list. It stitches "what was done in the past" and "what remains to be done" into the final answer, the most common pattern for writing a loop invariant.

![Three rounds of a loop invariant: unwritten, too weak, then right](/img/rattle-loop-invariant-en.png)

The three goals now each have a way through:

- **On entry**: `kept` is empty, so the remainder is the whole list. `[] ++ ys` reduces to `ys` by the definition of `++`, and the tactic handles it.
- **Preserved**: let the remainder be `x ∷ rest`. By the spec, `below limit (x ∷ rest)` unfolds to `cond (ltb x limit) [ x ] [] ++ below limit rest`. In each branch of the `if`, the tactic learns the value of `ltb x limit` from the test condition, and one application of associativity, `(a ++ b) ++ c ≡ a ++ (b ++ c)`, lines it up. `below` is defined with `abbrev`, so the tactic can see through it.
- **On exit**: the remainder is empty and the invariant becomes `kept ++ [] ≡ below limit items`. Getting to `kept ≡ below limit items` still lacks one step: `xs ++ [] ≡ xs`.

`[] ++ ys ≡ ys` comes by computation, because `++` recurses on its first argument. `xs ++ [] ≡ xs` needs induction on `xs`, and Rattle's tactics do not do induction. Fortunately the standard library already has two lemmas, `append-nil` and `append_assoc`. Add them to the default tactic's ruleset:

```antt
pub ruleset default_tactic = (auto, append-nil, append_assoc)
```

The build exits 0, and `small` is proved.

**When the library has no lemma, prove it yourself.** The recipe is "split into cases, then call yourself recursively". When the spec and the code cut a list in different places, you often need a lemma like this: applying `below` to two concatenated lists equals applying it to each and concatenating.

```antt
pub below-append : (limit : ℕ) (xs ys : List ℕ) → below limit (xs ++ ys) ≡ below limit xs ++ below limit ys
below-append _ [] _ = refl
below-append limit (x ∷ xs) ys = grind (append_assoc, below-append limit xs ys)
```

The second line handles the empty list, which holds by definition. `refl` means both sides compute to the same thing. The third handles `x ∷ xs`, calling itself on `xs` for the conclusion there. That is the induction hypothesis, handed to `grind` with associativity to finish. AnTT checks that the recursive argument really shrinks, so this self-call is a legitimate induction.

**Finally, break it on purpose.** Change `x < limit` to `x <= limit`. If `x` happens to equal `limit`, the code keeps it while the spec does not want it, and "preserved" becomes a false proposition on that branch, so the build fails. The skill document suggests trying this once after every contract. If the broken version still passes, the contract never pinned the behaviour down.

## 5. Five places where it differs from Rust

Rattle's syntax follows Rust, and a handful of differences say a lot about its design.

### 5.1 Operators have to be proved

In Rust, when `a + b` overflows, debug builds panic and release builds wrap by default. Rattle does neither; it asks you to prove there is no overflow:

| You write | You must prove |
|---|---|
| `a + b` or `a * b` | no overflow |
| `a / b` | `b` is not zero |
| `a[i]` | `i` is in bounds |
| `n as u8` | the value fits |
| floating point | the result is not NaN |

A check that has been proved never has to run again. The `Vec` accessor on the repository home page works this way, with no bounds check:

```rattle
#[total]
pub fn at(&self, index: usize) -> &T
    requires { index < length self.now }
    ensures { specs.IsAt self.now index result.now }
{
    unsafe { &*self.buffer.as_ptr().add(index) }
}
```

`requires` hands "the index is in bounds" to every caller to prove. Prove it, and the runtime check can be dropped. Many people assume you must choose between safety and performance; here you get both.

### 5.2 `unsafe` has to be proved too

The example above uses a raw pointer directly. In Rust, the correctness of an `unsafe` block is the developer's own responsibility. In Rattle, `unsafe` only means the borrow checker cannot handle that stretch; correctness is now proved from program logic. The official claim is that a verified program that calls no external code has no undefined behavior.

### 5.3 Types are linear by default

Rust types can be dropped freely. Rattle types must be used exactly once by default. One that is still unused when its scope ends is an error. For Rust-like behavior, write `#[derive(Drop)]`. Generic parameters work the same: to drop a `T`, you write `T: Drop`.

### 5.4 What a function may do is written in its attributes

| Attribute | Meaning |
|---|---|
| none | no undefined behavior, but it may panic or not return, and it cannot do arbitrary IO |
| `#[never_panics]` | never panics |
| `#[total]` | never panics, and always terminates |
| `#[unconfined]` | may exit the process and do arbitrary IO; `println!` needs it |

A `#[total]` function cannot do IO, because a system call may block. `println!` requires the function to be `#[unconfined]`, and an unconfined function can be neither total nor carry `ensures`. So a `main` that prints can promise nothing, and contracts have to sit on the functions it calls.

### 5.5 A Rust dialect to adopt gradually

Write `#![dialect(Rust)]` at the top of a file, or simply use a `.rs` file, and you are in the Rust dialect. There overflow and out-of-bounds panic, NaN is allowed, and behavior is close to plain Rust. The team gives an example: the function below carries not a single contract, and Rattle still proves it memory-safe:

```rattle
fn normalize(word: &str) -> String {
    word.chars()
        .filter(|c| c.is_alphabetic())
        .collect::<String>()
        .to_lowercase()
}
```

That proves safety only; the function can still panic or compute the wrong result. But it gives existing code a low-friction way in.

## 6. Pushing the proof down to machine code

### 6.1 Why the compiler has to be proved too

Suppose you have rigorously proved a piece of source code correct. That source still has to go through the compiler and become machine code the CPU can run. If the compiler has a bug, what you proved is a different program from the one that runs.

Academia has worked on this for years. CompCert is a C compiler proved in Coq (Leroy, CACM 2009); CakeML bootstrapped a compiler in HOL4, down to machine code. Rattle takes the same road, with one difference: it targets a modern systems language with ownership, modelled on Rust.

### 6.2 A trust chain

![Rattle's trust chain: green links are proved, orange links are trusted](/img/rattle-trust-chain-en.png)

Read from top to bottom:

1. **Source to MIR**: MIR is the compiler's intermediate representation. The front end does this step. The front end is proved memory-safe, but whether it translates correctly is trusted.
2. **MIR**: MIR has a complete formal semantics. Contracts become proof goals here, checked by AnTT.
3. **MIR to executable**: the back end is verified. Every optimization has to be proved semantics-preserving. Its theorem is called `IsCompiledFrom`: every fair run of the executable corresponds to a run of the MIR, with the same system calls in the same order and the same way of ending.
4. **Executable to model**: the theorem above holds on a mathematical model of x86 and Linux; whether the model agrees with the real machine rests on testing.

The repository home page also calls the back end O3-class, "competitive with LLVM O3", but the repository gives no comparison data, so for now that is the team's word.

The Rattle compiler itself is written in Rattle. A build first compiles AnTT with Cargo, then uses AnTT to run a small Rattle compiler that builds the real one. The compiler then rebuilds itself four times, and the last two O3 builds must be byte-for-byte identical.

### 6.3 Three demos

**exprc: a compiler with a one-line theorem.** This compiler is written in Rattle and compiles a small expression language to an x86 executable. Its correctness theorem is the contract of `compile`:

```rattle
pub fn compile(expr: Expr) -> Vec<u8>
    ensures { Prints result (twin.interpret expr) }
```

Contracts cannot yet call Rattle functions, so every function a contract needs is written a second time in AnTT under `specs/` as a "twin", here `twin.interpret`. The twin does not have to be trusted, because `interpret`'s own contract requires its result to equal `twin.interpret`. Any disagreement fails the proof.

What `Prints` means: on the x86 and Linux model, however Linux loads the file, every fair run writes that text to standard output, does no other visible action, and exits with status 0. Its preconditions are written into the theorem too, for example that standard output is open, that seccomp does not block `write` and `exit_group`, and that writing to standard output does not fail. The spec is an interpreter, the theorem is one line, and every assumption is laid out in the open.

**zlib: even the assembly is proved.** The team implemented zlib compression and decompression three times in Rattle: a port of lean-zip's algorithm, a faster algorithm, and the faster one plus hand-written AVX-512 inline assembly. All three prove the same theorem against the same yardstick, a reference decoder of about 500 lines written from the RFC. The contract of `decompress` spells out all three outcomes:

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

On success, what gets written equals the reference decoder's output. Returning `Invalid` means the stream itself is bad. Returning `TooSmall` means the buffer really cannot hold the result.

On performance, the team's preliminary figure is that whole-file decompression is about 1.5× faster than libdeflate. Read that number with its conditions attached. It was tuned on a single processor (AMD Zen 5), the reported results use 42 public files that were not involved in tuning, and the implementation still lacks streaming and preset dictionaries. The team says itself that these numbers are only there to show what Rattle can do, not that this is the best zlib.

**Ray tracing: the proof caught bugs in the scenes.** Its spec is a path tracer over the reals, about 170 lines of AnTT. The team proved two things: the spec converges to the rendering equation in the limit, and both implementations satisfy the spec. The fast implementation uses SIMD, a BVH acceleration structure and multithreading.

The performance baseline is a C++ renderer that calls Intel Embree. On large scenes with millions of shapes, the Rattle version takes 0.9 to 1.0 times as long as the baseline; on small scenes, 1.2 to 1.6 times. Those numbers were measured on a shared 12-core cloud VM with an older version of the compiler, the ratio between two runs can differ by about 10%, and the test code is not in the repository.

The more valuable part of this example is the proof process itself. The rendering equation does not have a unique solution for every scene. To prove convergence, the team first had to say what makes a scene "degenerate". A fully sealed room with white walls that absorb no light, and a lamp inside, accumulates light indefinitely and is theoretically infinitely bright. They added a few conditions on scenes, then checked their own demo scenes against them and found bugs: in the `town` scene, 64 differently coloured shapes shared a small patch of surface; in `hall`, 675 shapes reflected all light in one colour channel.

Besides checking the code, a proof also forces you to think the spec itself through.

## 7. More than a language: AnTT and the x86 model

Rattle's two foundations carry weight on their own.

**AnTT can check research-grade mathematics.** It implements Cartesian cubical type theory, in the same family as Cubical Agda. The repository has translated almost all of Lean's Mathlib, with only 88 of 230,940 theorems missing, and the team says a cold-start check takes about 6 minutes on 16 cores. It also checked a Lean proof of the generalized Riemann hypothesis for Dirichlet L-functions, which comes to 1.4 GB of proof term after translation. That proof is by Levent Alpöge. The Lean text was written by Claude, and it has not yet been peer-reviewed.

**The x86 model runs real software.** From reset, the model boots Linux 7.0 to a shell on four processors. GCC compiles programs on it. CPython, OpenJDK with JIT and nginx all run. Doom draws frames. Lean even runs on the model, checking a proof about the model itself. The team also warns that running only shows the model can execute these programs, and that these examples test its rules only weakly. They broke the model's rules on purpose and many of the examples still ran.

## 8. Advanced: where it sits

This section is for readers familiar with formal verification and can be skipped.

### 8.1 Compared with other tools

| Tool | Language you write in | How the proof is made | Where the proof stops | What you still trust afterwards |
|---|---|---|---|---|
| Verus | Rust | SMT solver proves automatically | Rust source | rustc, LLVM, the SMT solver |
| Creusot | Rust | translated to Why3, mostly SMT | Rust source | rustc, LLVM, Why3 |
| Dafny | Dafny | SMT solver proves automatically | Dafny source | the toolchain after compiling to C#, Go, etc. |
| F* (Low*) | F* | dependent types plus SMT | generated C code | the C compiler |
| CompCert | C | Coq proves the compiler itself | assembly | part of the front end, the assembler, the linker |
| CakeML | ML dialect | HOL4 | machine code | the HOL4 kernel, the processor model |
| Rattle | Rust-like | AnTT, dependent types plus tactics | x86 machine code (on a model) | the front end, AnTT, the x86 and Linux model |

Verus and Creusot are the closest to ordinary Rust developers: the SMT solver does most of the proving, at the price of stopping at the source level. Rattle proves deeper, at the price of switching languages and leaning more on hand-written proofs and tactics.

### 8.2 The logical foundation

Rattle's program logic is a concurrent separation logic built directly on the Iris and RustBelt line of research, and the borrow checker follows the ideas of Polonius. A few key design points:

- A function means a "tree of choices", and a contract is a predicate over how that tree runs.
- A caller sees only the callee's contract, never its body, so proofs split by function. One theorem at the end connects all the crates.
- The borrow checker itself is untrusted. Its output generates proofs, which AnTT then checks.

Readers who want to go deeper can start from `rattle/logic/README.md`.

## 9. A step back: what it cannot be trusted with yet

The team's threat model document is candid. A few of its lines are worth remembering.

### 9.1 Links in the trust chain with no proof

- **The front end's translation is not proved.** The front end is proved memory-safe, but the step from source to MIR is trusted. The team acknowledges that the front end silently miscompiles some programs, for instance selecting a method you did not expect. The proof then describes the MIR the front end generated, which does not match the source you read.
- **AnTT's kernel is new.** In the team's own words, nobody has read the kernel line by line, and the documentation records five wrong answers given by the kernel, four of them from the current main kernel. There is a slower second kernel for which the team proved that the axiom-free definitions it accepts have a model in Lean, but the proof does not cover the surrounding code and has not been published. Section 11 comes back to the checker's reliability.
- **The x86 model is established by testing.** Its agreement with real CPUs and real Linux rests on tests, not proofs. It also assumes the CPU and the kernel have no bugs, that no debugger is attached to the process, and that the program does not rewrite its own memory through `/proc/self/mem`.
- **The `rattle` compiler executable itself is not verified**, because it statically links AnTT and musl.
- **When C code is called, the C function's contract is taken as an axiom.** A single false axiom voids every guarantee.

### 9.2 A wrong spec defeats any proof

This is the most fundamental limit of formal verification.

Say you want a deduplication function and the spec only says "the output contains no duplicates". A function that always returns an empty list satisfies it; so does one that keeps only the first element. The spec omits "every element that appeared in the input must be kept" and "the output must not invent elements", so the proof can be completely correct while the program is not what you wanted. This is the same problem as `clear()` at the start.

The Rattle documentation records a subtler trap. A contract pattern written `Some LIMIT` is meant to say "a `Some` holding the constant `LIMIT`", but in fact `LIMIT` is taken as a new variable and matches any `Some`. The contract looks strong and constrains nothing. The skill the team gives AI has a rule written precisely for this: do not weaken a contract or strengthen `requires` to get a proof through. The authors are clearly aware that the spec is the easiest place for AI to cheat.

### 9.3 What it does not cover at all

- Stack overflow and heap exhaustion. The team is blunt about it: a program that overflows its stack at startup can "satisfy" any contract, so you still have to actually run the program.
- Running time, memory usage and side-channel attacks.
- An IO contract describes which system calls a program issues; it does not guarantee what the file ends up containing.

### 9.4 What it costs: next to seL4

I recounted the three demos, this time without blank lines and comments:

| Demo | Code `src/` | Spec `specs/` | Proof `proofs/` | Proof ÷ code |
|---|---|---|---|---|
| zlib | 6,258 | 4,938 | 11,352 | 1.8 |
| ray tracing | 5,325 | 6,904 | 16,596 | 3.1 |
| exprc | 713 | 377 | 3,081 | 4.3 |

For reference, seL4 is 8,700 lines of C with 200,000 lines of Isabelle proofs in total, a ratio of about 23 to 1. On the surface Rattle pushes the proof volume down by an order of magnitude. That conclusion does not hold, for four reasons.

1. **The counting is not the same.** seL4's 200,000 lines include the verification framework, common libraries and generated proofs. The table counts only each demo's own directory. Neither Rattle's program logic (about 390,000 lines of AnTT) nor the standard library's specs and proofs (about 440,000 lines of AnTT) are included. Count that foundation and the ratio changes completely. Put the other way, the foundation is shared by all programs, and the second and third program do not pay for it again. The seL4 paper also estimates that verifying a new kernel by the same method would cut kernel-specific proof effort from 11 person-years to 6.
2. **What is proved differs.** seL4 proves functional correctness of an entire kernel, which makes the spec large by itself: the abstract spec alone took 4 person-months. Rattle's demos all pick problems with very small specs. exprc's spec is an interpreter, zlib's is a 500-line reference decoder, ray tracing's is 170 lines of AnTT. Small spec, complex implementation is exactly where formal verification pays best.
3. **The degree of automation differs.** Rattle's borrow checker handles most of the memory reasoning automatically, and the default tactic swallows a large share of the arithmetic and list goals; a human or AI writes only what is left.
4. **The demos themselves are biased.** zlib's `src/` includes the reference decoder and three implementations, and the reference decoder really belongs to the spec. exprc is small, so fixed costs weigh more, which is why its ratio is the largest.

So the table's 1.8 to 4.3 times (roughly two to four) and "23 times" cannot be compared directly, and "an order of magnitude cheaper" does not follow either. The safer statement is this: for problems with small specs and complex implementations, once the foundation is thick enough, one program's proof volume can be brought down to a few times its code. How many person-years or how much compute those few times cost, the repository does not say.

One more point. `specs/` is also much larger than "a 500-line reference decoder" suggests, but the lemmas inside are themselves proved, so a person only has to review their statements, not their proofs.

Coding style has to accommodate the prover too. The team advises against iterator chains and closures that capture `&mut`, steers clear of `dyn` and `Cell`, and prefers plain `for` loops. Raw pointers need hand-written separation-logic proofs, which costs far more work.

On Zhihu, a user named 酱紫君 criticised this sharply in [this thread](https://www.zhihu.com/question/2117419187467559323), arguing that formal verification bloats application code and drains the model's attention. Half of that is right: the total proof volume is indeed large, and the code does have to be written the way the prover likes. The other half lands less well on Rattle, because invariants, measures and proofs live in separate files and `src/` usually gains only a few lines of contracts.

## 10. What AI actually did here

"AI writes the proofs, humans review the specs" is the design premise. The evidence the repository offers is this:

- **AnTT's new kernel and elaborator were written by AI agents.** The threat model document says both were written by AI agents in December 2026. The new kernel accepted the roughly one million entries the old kernel accepted. With 7,081 errors deliberately injected into the kernel, the tests caught 4,710, and most of the rest were argued to be harmless.
- **Much of the security audit went to AI agents as well.** The front end and the trait solver were attacked by AI agents, and so were contract phrasing and the prover. In one run, more than a thousand false propositions were fed to the prover; not one received a wrong verdict, but the run found several ways of writing source that looks like one thing and means another.
- **The repository ships two skills written for AI**, one teaching Rattle and one teaching AnTT. The workflow quoted earlier comes from them.

The repository does not say how much time or compute AI spent writing these proofs, so "AI makes formal verification cheap" is still a direction, not a settled bill. Outside research offers some reference points. AutoVerus uses a large model to generate Verus proofs for Rust code, and proved 137 of 150 tasks on Verus-Bench, over half of them within 30 seconds or three model calls (Yang et al., OOPSLA 2025).

## 11. The central tension: can the checker itself be trusted

The whole article rests on one premise, namely that AI can afford to be wrong as long as the checker is reliable. That premise deserves a hearing of its own, and the repository's own documents supply plenty of counter-evidence.

### 11.1 "Checking is easier than proving" holds in principle

Proof assistants have an old principle called the de Bruijn criterion. A proof may be generated by a program of arbitrary complexity, but in the end it is re-checked by a kernel small and simple enough to trust. If the kernel is right, bugs in the proof generator do not affect the conclusion. Rattle is built this way: the borrow checker, the proof generator and every tactic are untrusted, and their output has to pass AnTT's kernel.

### 11.2 In practice, the holes are around the kernel

AnTT's soundness record (`antt/docs/soundness-record.md`) counts known cases of "a false proposition accepted as true": 31 in total. Of those, 5 were in the kernel (4 in the current main kernel, 1 in the old one), 5 in the elaborator, and 21 in the cache. At release, 8 were still open.

![Where the 31 known soundness failures came from: 21 in the cache, 5 in the kernel, 5 in the elaborator](/img/rattle-soundness-record-en.png)

Those three spots correspond to three links that are easy to overlook:

- **The cache.** To check large projects quickly, AnTT caches results per declaration. Once a cache goes stale or gets mixed up, old conclusions can carry over. The team says the cache is the weakest link and asks for an empty cache directory when producing formal conclusions.
- **The elaborator.** It translates source into terms the kernel can read. Translate wrong and the kernel checks a different proposition. The kernel can only guarantee "this term has this type", not "this type is what you meant". This is the same class of problem as a wrong spec, only inside the tool.
- **The kernel itself.** The main kernel has proved false propositions four times since going live. Two of those were 32-bit counter overflows that need tens of GiB of memory to trigger.

The trusted code is not small either. Per AnTT's overview document, the main kernel is about 17,000 lines, the code that hands terms to the kernel about 8,000, and the cache reads and rules another 24,000.

### 11.3 Written by one model family, attacked by the same one

AnTT's overview document says it is three months old, and that the cores of the two kernels and the elaborator took only days to write. Apart from the main kernel, none of the checkers here were written independently from scratch. The slower kernel was ported from the main one. The whole system was written by one model family and attacked by the same family, and no outside party has audited it.

That matters more than any individual bug. Safety engineering has a rule of thumb: for redundancy to work, the parts have to fail independently. If the AI writing the code and the AI looking for holes share the same blind spots, attack testing will systematically miss a whole class of problems. The team's own estimate is that old code has about 150 to 200 defects left, of which 1 to 8 might let a false proposition through via the cache or the host program, plus 0 to 2 in the kernel.

### 11.4 The lines of defence the team prepared

From weakest to strongest:

1. Re-check with an empty cache directory, removing the cache question.
2. Re-check with `antt-core` plus the slower kernel. The team proved that the axiom-free definitions this kernel accepts have a model in Lean; the proof does not cover the code around it, and has not been published.
3. Use `recheck.sh` to re-check the program's verdict on AnTT alone, then have a small verified back end recompile the proved MIR. Now even the `rattle` compiler itself can be distrusted.

All of these lower the chance of a single point of failure, but in essence they are still "check it more times". Real reassurance would need a second checker written by an independent team, outside audits, and more real users.

### 11.5 What this means for "AI writes proofs"

"Checking is easier than proving" is not wrong mathematically, but it assumes the checker itself is correct, and a checker is software too. Once AI makes proofs cheap, what is left of the trusted base, namely the kernel and the elaborator plus the cache rules and the spec itself, becomes the bottleneck of the whole system. Those are precisely the parts least suited to being written by one AI and then audited by the same AI. Rattle at least lays the problem out in full in its documentation, which is valuable in its own right.

## 12. How to get started

- **Environment**: x86-64 Linux, a CPU with AVX2, 16 GiB of memory to start. Building from source needs 32 GiB and four to six hours, plus rustup, gcc and Bazelisk. Only x86-64 Linux is supported. There is no package manager, and dependencies are managed by Bazel.
- **First run**: once built, `echo hello | bazel run //tests/programs/cat` proves and runs a small program that copies its input. To try the syntax quickly without proving, `rattle build --unproved` works, but that build carries no guarantees.
- **Reading order**: start with `rattle/docs/GUIDE.md`, then AnTT's `antt/docs/primer.md`, and look up specifics in `rattle/docs/REFERENCE.md`.
- **Hand it to AI**: put the two skills from `skills/` in the repository into your tool's skill directory. They follow the Agent Skills format.
- **Borrow an example**: the skill document has a table of which example to start from for which task, for instance stdin/stdout from `tests/programs/cat`, recursive data structures and compilers from `examples/exprc`.

## 13. What this has to do with ordinary engineers

Whether Rattle becomes a mainstream language is hard to say right now. The direction it points in is already clear.

**The engineer's centre of gravity moves toward the spec.** AI will write code and proofs faster and faster; the gate a person can still hold is the spec. Writing down "what I want" accurately, accurately enough that not even `clear()` can slip through, will be worth more and more.

Even if you never touch Rattle, three habits are usable today:

1. **Before writing a function, write its precondition and postcondition in one sentence.** For example, "before the call, `index` is less than the length; after it returns, the result is the element at `index`". Many bugs surface right at this step.
2. **When writing a loop, think through its invariant.** What fact stays true on every iteration? When the loop exits, do that fact and the exit condition imply the result you want? A loop you cannot state an invariant for is usually a loop with a bug.
3. **After writing tests, ask whether an empty implementation would pass.** If an implementation that does nothing, or empties the data, passes your tests, the tests are missing a key property. A test for sorting should check both "sorted" and "no element missing".

In 1949, Alan Turing gave a talk at Cambridge on how to check a large program, published as *Checking a Large Routine*. More than seventy years later, Rattle takes that idea from the source all the way down to machine code, and writes down clearly at every link where there is a proof and where there is trust. How far it goes depends on whether the front end and the kernel can be given proofs, and whether the cost of AI writing proofs really comes down.

## References

**Rattle repository** (commit `3237c149`, https://github.com/anthropics/rattle)

- Language guide: `rattle/docs/GUIDE.md`
- Threat model: `rattle/docs/THREAT_MODEL.md`, `rattle/docs/THREAT_MODEL_DETAILS.md`
- Back end theorem: `rattle/compiler/backend/refinement/README.md`
- Program logic: `rattle/logic/README.md`
- Demos: `rattle/examples/exprc`, `rattle/examples/zlib`, `rattle/examples/ray_tracer`
- AnTT: `antt/README.md`, `antt/docs/primer.md`, `antt/mathlib/README.md`, `antt/docs/overview.md`, `antt/docs/soundness-record.md`
- Naming rules for proof goals: `rattle/compiler/proving/derivation/README.md`
- Re-checking verdicts: `rattle/bootstrap/recheck/README.md`
- x86 model examples: `x86-model/x86-examples/README.md`
- Skills for AI: `skills/rattle/SKILL.md`, `skills/antt/SKILL.md`

**Papers and external sources**

- C. A. R. Hoare. An Axiomatic Basis for Computer Programming. CACM, 1969.
- G. Klein et al. seL4: Formal Verification of an OS Kernel. SOSP, 2009.
- X. Leroy. Formal Verification of a Realistic Compiler. CACM, 2009.
- R. Kumar et al. CakeML: A Verified Implementation of ML. POPL, 2014.
- J. T. Kajiya. The Rendering Equation. SIGGRAPH, 1986.
- R. Jung et al. RustBelt: Securing the Foundations of the Rust Programming Language. POPL, 2018.
- C. Yang et al. AutoVerus: Automated Proof Generation for Rust Code. OOPSLA, 2025. https://arxiv.org/abs/2409.13082
- A. M. Turing. Checking a Large Routine. 1949.
- Zhihu thread: What do people make of the programming language Rattle released by Anthropic? https://www.zhihu.com/question/2117419187467559323
