# Neovim cheat sheet

Neovim is a keyboard-driven text editor. Start it with `nvim` or `nvim file.txt`.
It's also the default editor for anything that opens one (git commit messages,
`sudoedit`, ...). Config: `~/dotfiles/nvim/.config/nvim/`.

**Space is the "leader" key.** Press Space and wait half a second: a menu
(which-key) pops up listing every shortcut that starts with Space. You don't
need to memorise this page: **`Space ?`** opens it inside Neovim.

---

## 1. The one idea: modes

| Mode | What it's for | How to get there |
|------|---------------|------------------|
| Normal | moving around, giving commands | `Esc` (always safe to press) |
| Insert | typing text | `i` (before cursor), `a` (after), `o` (new line below) |
| Visual | selecting text | `v` (characters), `V` (lines) |
| Command | `:` commands like save/quit | `:` |

The current mode is shown at the bottom left of the status line.

## 2. Survival kit

| Keys | Does |
|------|------|
| `Space ?` | **this cheat sheet** in a floating window (`q` closes, `/` searches) |
| `Space w` | save |
| `Space q` | close this window (asks to save if needed) |
| `:qa` Enter | quit everything |
| `u` / `Ctrl + r` | undo / redo (undo history survives closing the file) |
| `Esc` | back to Normal mode, clears search highlight |

## 3. Moving

| Keys | Does |
|------|------|
| `h j k l` or arrows | left, down, up, right |
| `w` / `b` | next / previous word |
| `0` / `$` | start / end of line |
| `gg` / `G` | top / bottom of file |
| `5j` | 5 lines down (the left column shows relative line numbers for this) |
| `/word` Enter, then `n` / `N` | search, next / previous match |
| `%` | jump to the matching bracket |

## 4. Editing (in Normal mode)

| Keys | Does |
|------|------|
| `x` | delete a character |
| `dd` / `yy` / `p` | cut line / copy line / paste (uses the normal clipboard) |
| `dw` / `cw` | delete a word / change a word |
| `ciw` | change the word under the cursor ("change inside word") |
| `ci"` / `ci(` | change text inside quotes / brackets |
| `>` / `<` (in Visual) | indent / unindent the selection |
| `.` | repeat the last change |
| `:%s/old/new/g` Enter | replace everywhere (preview shows live) |

## 5. Files, search, splits

| Keys | Does |
|------|------|
| `Space e` | file tree on the left (Enter opens, `a` add, `d` delete, `r` rename, `?` help) |
| `Space f f` | find a file by name |
| `Space f g` | find text inside all files (ripgrep) |
| `Space f r` | recent files |
| `Space f b` | switch between open files |
| `Space f k` | search all shortcuts |
| `Shift + h` / `Shift + l` | previous / next open file (tabs at the top) |
| `Space b d` | close the current file's tab |
| `Space v` / `Space s` | split side by side / one above the other |
| `Space x` | close this split |
| `Ctrl + h/j/k/l` | move between splits |
| `Ctrl + arrows` | resize the split |
| `Ctrl + \` | floating terminal (press again to hide it, it keeps running) |
| `Space m` | Markdown files: drawn (headings, tables, code boxes, pictures) or all raw text |

**Markdown** (`.md`) files open drawn: headings get coloured bars, tables real
borders, code blocks boxes, and images in the file (`![](pic.png)`) show.
Moving through the file in Normal mode keeps every line drawn, the cursor's
line too. Only in Insert mode (and Visual) does the line you're on show its
raw text, so you edit it normally while the rest stays drawn. This cheat sheet (`Space ?`) is
drawn too. **LaTeX formulas** (`$x^2$`, `$$...$$`) stay as the text you typed,
in colour. To see them typeset, open the file in **Obsidian**, which is what a
double-click on a `.md` file opens.

In the Telescope finder: type to filter, `Ctrl + j/k` or arrows to move,
Enter to open, `Esc` twice (or `Ctrl + c`) to close.

## 6. Code help (language servers)

Installed for: Lua, LaTeX (texlab), Python (pyright), Bash, Markdown, Rust
(rust-analyzer from rustup; Rust files are formatted on save and checked with
clippy; open a file inside a Cargo project, i.e. a folder with `Cargo.toml`),
C/C++ (clangd; single files are checked as GNU C++20, the same standard CP mode
compiles with, section 9).
Errors show as coloured text at the end of the line and signs in the gutter.

| Keys | Does |
|------|------|
| `K` | documentation for the thing under the cursor |
| `gd` | go to where it's defined (`Ctrl + o` jumps back) |
| `gr` | list everywhere it's used |
| `Space d` | show the full error message under the cursor |
| `Space c a` | quick fixes for the error |
| `Space c r` | rename everywhere |
| `Space c s` | suggestions while typing on/off (all files, until you close Neovim) |
| `Space c f` | format the file (fix indentation/spacing); in Visual mode only the selected lines. C/C++ clang-format, LaTeX latexindent, Rust rustfmt (also on save), Python ruff |

**Completion** pops up while typing: `Tab` / `Shift + Tab` move, `Enter` accepts,
`Esc` closes it. `Ctrl + Space` opens it by hand. **`Space c s`** stops it from
popping up by itself, so `Enter` is always a new line; again turns it back on.
In CP mode (section 9) it never pops up by itself.

**Auto-closing brackets:** typing `(` `[` `{` `"` adds the closing one; type the
closing one anyway and the cursor just steps over it. `Backspace` on an empty
pair deletes both, `Enter` between `{}` opens an indented block. Nothing is
added when the cursor sits right before a word. To type a lone bracket without
its partner, press `Ctrl + v` first (e.g. `Ctrl + v` then `(`).

Add another language: `:Mason`, find the server, press `i`, restart Neovim.

## 7. Git

| Keys | Does |
|------|------|
| `Space g g` | lazygit in a floating window (stage, commit, push; `?` for help, `q` quits) |
| `]h` / `[h` | next / previous changed block |
| `Space g p` | preview what changed here |
| `Space g b` | who last changed this line |
| `Space g r` | undo the change in this block |

Gutter signs: green bar = added, blue = changed, red = deleted.

## 8. LaTeX (vimtex + zathura)

1. `nvim paper.tex`
2. `Space l l` starts **continuous compile** (latexmk). The PDF opens in
   zathura beside the editor and updates every time you save (`Space w`).
   Press `Space l l` again to stop.
3. `Space l v` jumps the PDF to where your cursor is (forward search).
4. **Ctrl + click** in the PDF jumps Neovim to that line (inverse search).
5. `Space l e` lists errors and warnings, `Space l t` shows the table of
   contents, `Space l c` deletes the build files (`.aux`, `.log`, ...).
6. **`$` closes itself** (also in Markdown): `$` gives `$|$`, type the math,
   then `$` steps out. It only pairs where math can start (after a space, at
   the line start or after `( [ {`), so `\$`, `5$` and your own closing `$`
   are left alone. `` ` `` and `'` aren't paired in LaTeX (``` ``quotes'' ```).

Zathura keys: `j/k` scroll, `J/K` page, `+/-` zoom, `s` fit width, `a` fit page,
`d` two pages side by side, `Tab` outline, `/` search, **`Ctrl + r` dark mode
for the page**, **`Ctrl + g` glass** (whole window slightly see-through,
text included; on/off, remembered for new windows), **`Ctrl + e` save a
dark-mode copy** (`NAME-nord.pdf` next to the PDF, looks exactly like
`Ctrl + r`; searchable; a notification says when it's done, ~4 s a page;
from a terminal: `pdf-nord FILE.pdf`), `q` quit.

Bibliographies with `biblatex` need `biber` (`sudo pacman -S biber`); plain
`\bibliography{}` with BibTeX works out of the box.

## 9. Competitive programming (C++, "CP mode")

A CP Editor-style setup inside Neovim. **`Space c p` turns it on and off**
(or `:CP`), with or without a file open. Without one the panel waits: click
**+** in Competitive Companion (below), make a file with `Space p n`, or open a
`.cpp`. A new file starts from your template.

```
┌──────────────────┬───────────────────────────────────────────────────────┐
│                  │ Messages  ▶ Compile and Run  Run  Compile    A.cpp · TL│
│                  │ 12:04:31 [Compiler] Compilation has finished          │
│                  │ 12:04:31 [Runner[2]] Execution for test case #2 ...   │
│   your code      ├───────────────────────────────────────────────────────┤
│                  │  #1 AC 12ms    #2 WA 8ms    #3 **    +                │
│                  ├─────────────────┬─────────────────┬───────────────────┤
│                  │ Input #2        │ Output #2 WA    │ Expected #2       │
└──────────────────┴─────────────────┴─────────────────┴───────────────────┘
```

| Keys (only while CP mode is on) | Does |
|------|------|
| `Space r` | **save, compile and run every test** (CP Editor: Compile and Run) |
| `Space p n` | new C++ file (asks for a name; starts in the current problem's folder or `~/cp`) |
| `Space p b` | compile only |
| `Space p r` | run every test again without compiling |
| `Space p t` | run only the test that's shown |
| `Space p k` | stop the running program |
| `]t` / `[t` | next / previous test (or click it in the test row; `+` adds one) |
| `Space p a` / `Space p x` | add a test / delete the shown one |
| `Space p d` | diff: Output and Expected side by side with the differences marked (again to turn off) |
| `Space p y` | copy Output into Expected |
| `Space p e` | run in a terminal and type the input yourself (`Ctrl + d` ends the input; interactive problems) |
| `Space p l` | time limit (default 5000 ms; problems from the browser bring their own) |
| `Space p j` | checker: how Output is compared with Expected (below) |
| `Space p m` | clear Messages |

The three buttons in the Messages title (**Compile and Run**, **Run**,
**Compile**) also work with the mouse. Move between the panel parts with
`Ctrl + h/j/k/l` like any split. Type test data straight into **Input** and
**Expected**; it's saved as you go.

While CP mode is on, **completion doesn't pop up by itself**: `Enter` is
always a new line. Press `Ctrl + Space` when you do want suggestions (then
`Enter` picks one). It's back to normal when CP mode is off.

**Verdicts** (CP Editor's rules): **AC** accepted (green), **WA** wrong answer
(red), **TLE** still running at the time limit (yellow; it may run on until 10
seconds in total, so Output shows what it prints, and Messages says when it
finished or was stopped; `Space p k` stops it sooner),
**RE** crashed or exited with a non-zero code (purple), **\*\*** not checked
(the test has no Expected, or the program printed nothing). Tests with an empty
Input are skipped. Messages shows how long each test took, the compiler's
errors and warnings, and anything the program printed to `cerr`. After a run
the first failed test is shown. Compiler errors are also in the quickfix list:
`]q` / `[q` jump to them in the code.

**Compiler:** `g++ -std=gnu++20 -O2 -Wall -DLOCAL -D_GLIBCXX_ASSERTIONS`.
`-DLOCAL` means code between `#ifdef LOCAL` and `#endif` (debug prints) runs
here but not on the judge. `-D_GLIBCXX_ASSERTIONS` catches `a[i]` outside a
`vector`, `string`, `array` or `deque`, and `back()` / `pop_back()` on an empty
one: the program stops with **RE** and Messages shows a line like `Assertion
'__n < this->size()' failed` (not which line of yours). It doesn't check plain arrays
(`int a[5]`). Programs run a bit slower here than on the judge. The stack is as large as the memory limit (up to 1 GB), so deep recursion
works. The memory limit is the problem's own plus 256 MB (1 GB + 256 MB when it
isn't known); a program that needs more crashes (**RE**).

**Checkers** (`Space p j`): ignore trailing spaces (default: lines must match,
spaces at line ends and blank lines at the end don't count) · strict (only a
newline at the very end is optional) · words
(any spacing) · integers · real numbers with error 1e-4 / 1e-6 / 1e-9 · YES/NO
in any case · your own [testlib](https://github.com/MikeMirzayanov/testlib)
checker (`checker.cpp` with `testlib.h` next to it, compiled for you).

**Files:** tests sit next to the code as `A_1.in` / `A_1.ans`, `A_2.in` /
`A_2.ans`, ... (CP Editor's names). The compiled program goes to
`~/.cache/nvim/cp/`, not into your folder. The time limit and checker are
remembered per file.

**Getting problems from the browser:** install the **Competitive Companion**
extension in Zen (Firefox add-ons). On a problem page (Codeforces, AtCoder,
CodeChef, CSES, ...) click its green **+** while CP mode is on: Neovim creates the file with the
sample tests and the time limit, and opens it. Files go into a folder per
contest under `~/cp`:

| Problem | File |
|---------|------|
| Codeforces 2063 B, from the contest page **or** the problemset | `~/cp/Codeforces/Codeforces_Round_1000_Div_2/2063B.cpp` |
| "A - Welcome", AtCoder Beginner Contest 390 | `~/cp/AtCoder/AtCoder_Beginner_Contest_390/A.cpp` |
| "Weird Algorithm" (CSES, no letter) | `~/cp/CSES/CSES_Problem_Set/Weird_Algorithm.cpp` |

Clicking **+** again on the same problem (from either Codeforces page) just
opens it (your code and tests stay). A different problem that would get the same name becomes `B-2.cpp`.
(Neovim listens on port 10045, CP Editor's, on this laptop only, and only
while CP mode is on.)

**Template:** `~/dotfiles/nvim/.config/nvim/templates/cp.cpp`; the cursor
starts where `/*cursor*/` is. Shortcuts in it (`int` is `long long` there):

| Write | Means |
|------|------|
| `pii` | `pair<int, int>` |
| `auto dp = vec<int>(n, 2, 2, 2, 0);` | n × 2 × 2 × 2 array, all 0. Sizes first, **start value last**; any number of sizes |
| `auto g = vec<char>(h, w, '.');` | h × w grid of `.` |
| `vec<int>(n)` | n zeros (like `vector<int>(n)`) |
| `binpow(a, e)` | plain a^e, no modulus; the result must fit in a `long long` (≤ about 9.2 × 10¹⁸) |
| `powmod(a, e, m)` | a^e mod m, binary exponentiation (`MOD` = 10⁹+7: `powmod(2, n, MOD)`) |
| `modinv(a)` | 1/a mod `MOD` (a not a multiple of `MOD`) |
| `isPrime(n)` | prime test, any 64-bit n |
| `sieve(N);` then `primes`, `factorize(x)` | primes up to N; prime factors of x ≤ N as (prime, exponent) pairs. Call `sieve` once, before the test cases |
| `divisors(x)` | all divisors of x in increasing order, 1 and x included (x ≤ N, after `sieve(N)`) |
| `DSU d(n);` | groups (union-find) for nodes 1…n or 0…n−1; make a new one per test case |
| `d.unite(a, b)` | join their groups; `false` if already together |
| `d.same(a, b)`, `d.size(x)`, `d.comps` | same group? · size of x's group · number of groups |

Careful: `vec<int>(n, m)` is n copies of m (like `vector<int>(n, m)`), not an
n × m table; that's `vec<int>(n, m, 0)`.

## 10. Maintenance

| Command | Does |
|---------|------|
| `:Lazy` | plugin manager: `U` update all, `R` restore the versions in `lazy-lock.json`, `q` close |
| `:Mason` | language servers |
| `:checkhealth` | diagnose problems |
| `:TSUpdate` | update syntax-highlighting parsers |

Plugin versions are pinned in `lazy-lock.json` (in the repo). After `:Lazy`
→ `U`, test, then commit the new `lazy-lock.json`.

Neovim makes kitty fully opaque (including the padding) while it runs and
restores the 80 % transparency when you quit.
