# cxbuild.nvim

Auto-detect your project's build system, pick one, and route your build keys to
it — a tiny "brain" for build tooling in Neovim. Zero dependencies.

Detection walks up from your file to the git root, collecting build-system
markers nearest-first (a subproject overrides its parent in a monorepo). One
entry is *current*; you can pin another one per project. Your keymaps then
dispatch through a single `exec()` call no matter what the project uses.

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
- `:CxBuild` picker with completion, `clear` to unpin
- Extensible: pass your own rules or route ids

## Requirements

- Neovim 0.10+
- Nothing else

## Setup

With lazy.nvim (use `dir` for a local checkout, or the repo url):

```lua
{
  "cxzx/cxbuild.nvim", -- or: dir = "~/software/nvim/cxbuild.nvim",
  cmd = "CxBuild",
  config = function(_, opts) require("cxbuild").setup(opts) end,
}
```

`route` maps detected ids to your commands (task runner, makeprg, whatever you
use). Route semantics:

- `"cmd<CR>"` — executed immediately (`vim.cmd`)
- `"cmd "` — placed on the command-line so you can complete arguments
- `function(entry)` — called with the current entry (`{ id, dir, marker }`)

```lua
require("cxbuild").setup({
  route = {
    cmake = { build = "make<CR>", test = "ctest<CR>" },
    make  = { build = "make<CR>" },
    cargo = { build = "cargo build<CR>", run = "cargo run<CR>" },
    xmake = { build = "xmake<CR>", clean = "xmake clean<CR>" },
  },
})
```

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
