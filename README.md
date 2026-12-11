# cxbuild.nvim

Auto-detect your project's build system, pick one, and route your build keys to
it — a tiny "brain" for build tooling in Neovim. Zero dependencies.

Detection walks up from your file to the git root, collecting build-system
markers nearest-first (a subproject overrides its parent in a monorepo). One
entry is *current*; you can pin another one per project. Your keymaps then
dispatch through a single `exec()` call no matter what the project uses.

It ships **no build commands of its own**: detection is automatic, execution is
yours to wire. That wiring — the `route` table — is the entire configuration,
and it is deliberately free-form: point it at a task runner, `:make`, a
terminal, an LSP request, anything.

## Why

- overseer.nvim only *lists* templates that are available — it never decides
  which build system a project uses, and has no pin
- compiler.nvim is manual pick + a hidden `.solution.toml`
- Every editor (VS Code, CLion) implements the same marker→tool mapping
  internally; this plugin is that mapping, small enough to read in one sitting

## Features

- Detects: cmake, meson, xmake, cargo, bazel, zig, go, ninja, make, just, npm
- Nearest directory wins; same directory follows rule priority; stops at the
  git root (or at the first hit when there is no git repo)
- Pin a build system per project — persisted to a **visible `cxbuild` file**
  at the project root (one line: the id). Easy to discover, easy to delete;
  unlike `.solution.toml` you won't wonder where it came from
- `exec(action)` routes to your commands; anything without a route warns
  instead of guessing
- Optional `fallback`: with no marker anywhere, answer by buffer filetype —
  a pseudo-entry that routes, pins and picks like any other
- `:CxBuild` picker with completion, `clear` to unpin
- Extensible: pass your own rules or route ids

## Requirements

- Neovim 0.10+
- Nothing else

## Setup

With lazy.nvim:

```lua
{
  "cxwx/cxbuild.nvim",
  cmd = "CxBuild",
  opts = {
    route = { ... },  -- required: see "Configure the routes" below
  },
}
```

## Configure the routes (required)

This is the one part you must set up yourself — `opts = {}` alone gives you
detection and pinning, but every `exec()` will warn *"no route"* until you say
where each build system's actions go. Nothing is guessed and nothing is run
that you did not write down.

`route` maps detected ids to actions. Both sides are free-form: the ids come
from your rules (`cmake`, `make`, …), the actions are whatever strings your
keymaps pass to `exec()` (`build`, `test`, …). Three value forms:

- `"cmd<CR>"` — executed immediately (`vim.cmd`)
- `"cmd "` — placed on the command-line so you can complete arguments
- `function(entry)` — full control; `entry` is `{ id, dir, marker }`

### Example 1: plain commands, no other plugin

```lua
{
  route = {
    cmake = { build = "make<CR>", test = "ctest<CR>" },
    make  = { build = "make<CR>" },
    cargo = { build = "cargo build<CR>", run = "cargo run<CR>" },
    xmake = { build = "xmake<CR>", clean = "xmake clean<CR>" },
  },
}
```

### Example 2: `:make` with quickfix, via a function

`function` routes see the detected entry, so you can act on its directory
(subprojects, out-of-tree builds):

```lua
route = {
  make = {
    build = function(e)
      -- cd to the marker dir; errors land in the quickfix
      vim.bo.makeprg = "make -C " .. vim.fn.shellescape(e.dir)
      vim.cmd("make")
    end,
  },
}
```

### Example 3: a task runner ([neovim-tasks](https://github.com/Shatur/neovim-tasks))

Routes are just command-line text, so they reach *any* plugin through its
user commands:

```lua
route = {
  cmake = {
    conf  = "Task start cmake configure<CR>",
    build = "Task start cmake build<CR>",
    test  = "Task start cmake ctest<CR>",
    debug = "Task start cmake debug ",
  },
  cargo = { run = "Task start cargo run<CR>" },
}
```

Note the plugins behind these commands do **not** become dependencies: cxbuild
never loads them, and by the time `exec()` fires the command, lazy.nvim's
`cmd` stub (declare `cmd = "Task"` on the task runner's spec) loads the target
on first use. A route pointing at something you haven't installed fails with
a plain `E492` at exec time — startup is never affected.

### Example 4: fallback by filetype (`fallback` option)

Some projects have no build system in sight — a loose `main.cpp` you build
with `g++` by hand. `fallback` entries are tried in order when no marker
matches anywhere, against the buffer's filetype:

```lua
opts = {
  fallback = { { id = "cpp", ft = { "cpp" } } },
  route = {
    cpp = {
      build = function()
        vim.bo.makeprg = "g++ -O2 " .. vim.fn.shellescape(vim.fn.expand("%:p"))
        vim.cmd("make")  -- :make goes through the shell, so $(pkg-config ...)
                          -- in your args expands there; errors hit the quickfix
      end,
    },
  },
}
```

The pseudo-entry behaves like a detected one: it is routed, pinnable
(`:CxBuild cpp`), and shows in the picker with marker `ft:cpp`. The id is
yours to choose — it only has to match a key in `route`.

## Keymaps

Recommended default keymaps (`<leader>b` prefix):

```lua
vim.keymap.set("n", "<leader>bb", function() require("cxbuild").exec("build") end, { desc = "build" })
vim.keymap.set("n", "<leader>br", function() require("cxbuild").exec("run") end,    { desc = "run" })
vim.keymap.set("n", "<leader>bt", function() require("cxbuild").exec("test") end,   { desc = "test" })
vim.keymap.set("n", "<leader>bd", function() require("cxbuild").exec("debug") end,  { desc = "debug" })
vim.keymap.set("n", "<leader>bc", function() require("cxbuild").exec("conf") end,   { desc = "configure" })
vim.keymap.set("n", "<leader>bk", function() require("cxbuild").exec("clean") end,  { desc = "clean" })
vim.keymap.set("n", "<leader>bs", ":CxBuild<CR>", { desc = "switch build system" })
```

Actions are free-form strings: `build`, `run`, `test`, `debug`, `conf`,
`clean`, … anything you define routes for.

## Command

- `:CxBuild` — pick from detected candidates (`*` marks the pin)
- `:CxBuild cargo` — pin cargo for this project
- `:CxBuild clear` — unpin (deletes the `cxbuild` file)

## Pin persistence

The pin is stored as a one-line file named `cxbuild` at the project root
(git root, or cwd without git):

```
$ cat cxbuild
make
```

It is an ordinary visible file: add it to `.gitignore`, commit it, or delete
it — it resets to auto-detection. Disable with `setup({ persist = false })`
(pin stays session-local).

## API

```lua
local cxbuild = require("cxbuild")
cxbuild.detect()            -- candidates, nearest first: { { id, dir, marker }, ... }
cxbuild.current()           -- current entry, pinned?
cxbuild.pin("cargo")        -- pin / pin("clear") to unpin
cxbuild.status()            -- notify current
cxbuild.exec("build")       -- dispatch through route
cxbuild.setup({ rules = ..., route = ..., persist = true })
```

`rules` replaces the default marker table:

```lua
rules = {
  { id = "cmake", markers = { "CMakeLists.txt" } },
  { id = "make",  markers = { "Makefile" } },
}
```

## License

MIT
