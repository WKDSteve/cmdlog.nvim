# Installation

Requirements, the specs for every package manager, and the one decision you
have to make while installing: which picker backend to pull in.

## Requirements

- Neovim **0.11+**
- [lib.nvim](https://github.com/WKDSteve/lib.nvim) — **required**. The
  `:Cmdlog` command tree is built on `lib.nvim.bindings.usercmd.composer`,
  the cross-platform fs/notify/job helpers and the delete-confirmation dialog
  (`lib.nvim.ui.dialog.yesno`, with a `vim.ui.select` fallback) come from there too.
- One picker backend:
  - [telescope.nvim](https://github.com/nvim-telescope/telescope.nvim) — only
    if `picker = "telescope"` (the default)
  - [fzf-lua](https://github.com/ibhagwan/fzf-lua) — only if `picker = "fzf"`
- [gitsuite.nvim](https://github.com/WKDSteve/gitsuite.nvim) — optional.
  Backs `mappings.lazygit` (project picker only, default `<C-g>`), which opens
  a lazygit float for the current project; without it, the mapping notifies
  instead of erroring.

Install the backend you configure, not both. `:checkhealth cmdlog` reports a
missing one as an error.

## Upgrading from 1.x

- **lib.nvim is required**, plenary.nvim no longer is (telescope.nvim still
  needs it).
- The flat commands are gone; everything is a subcommand of `:Cmdlog`:

  | 1.x | now |
  | --- | --- |
  | `:Cmdlog` | `:Cmdlog` |
  | `:CmdlogFull` | `:Cmdlog full` |
  | `:CmdlogNvim` | `:Cmdlog nvim` |
  | `:CmdlogNvimFull` | `:Cmdlog nvim-full` |
  | `:CmdlogShell` | `:Cmdlog shell` |
  | `:CmdlogShellFull` | `:Cmdlog shell-full` |
  | `:CmdlogFavorites` | `:Cmdlog favorites` |

- `favorites_path` now defaults to `stdpath("data")/cmdlog/favorites.json`. A
  favorites file at the old default (`nvim-cmdlog/favorites.json`) is read as
  long as the new one does not exist, and never changed.
- Every `:` command is recorded for `:Cmdlog project` and `:Cmdlog stats`, in
  plain text below `stdpath("data")`. `track_commands = false` turns that off,
  `redact_patterns` keeps single commands out.
- Previews no longer run the command under the cursor unless
  `preview_execute = true`.

## Which backend

`telescope` is the default and has the fuller feature set: previews, risky-
and known-error highlighting, `<C-s>` cycling, and every in-picker keymap
(`<Tab>` to favorite, `<C-x>` to delete, `<C-t>` to tag). Delete, tag and cycle
are bound in some pickers only, see [BINDINGS.md](BINDINGS.md#picker-keymaps). `fzf` is the faster,
more minimal option — under it exactly one action is bound, `<CR>`, which
inserts the selected command into the cmdline (never executes it); previews
work on Linux and macOS but not on Windows.

Everything else is identical: `picker` changes how a picker renders, never
which subcommands exist. Details in
[FEATURES/PICKER.md](FEATURES/PICKER.md) and
[WORKFLOW.md](WORKFLOW.md#telescope-vs-fzf-lua-pick-based-on-what-you-actually-use-pickers-for).

## lazy.nvim

```lua
{
  "WKDSteve/cmdlog.nvim",
  lazy = false,
  dependencies = {
    "WKDSteve/lib.nvim",          -- required
    "nvim-telescope/telescope.nvim", -- or "ibhagwan/fzf-lua"
  },
  opts = {}, -- picker defaults to "telescope"; set `picker = "fzf"` to switch
}
```

`lazy = false` is the recommended form, and the next section is why.

### Lazy-loading costs you the history it is meant to show

`setup()` starts the `CmdlineLeave` tracker that records every `:` command —
that recording *is* the plugin. A `cmd` or `keys` trigger means the tracker
starts at the moment you first ask for the history, so everything you typed
before that was never recorded. It affects `:Cmdlog project`, `:Cmdlog stats`
and the known-error markers; Neovim's own `:` history and your shell history
are read live and are unaffected.

If you want a lazy trigger anyway, use an event — it fires early enough that
almost nothing is lost:

```lua
{
  "WKDSteve/cmdlog.nvim",
  lazy = true,
  event = "VeryLazy", -- or e.g. "BufReadPost"
  dependencies = {
    "WKDSteve/lib.nvim",
    "nvim-telescope/telescope.nvim",
  },
  opts = {},
}
```

On a command or a key trigger, accept the gap knowingly:

```lua
{
  "WKDSteve/cmdlog.nvim",
  lazy = true,
  cmd = { "Cmdlog" },
  -- or: keys = { { "<leader>cl", "<cmd>Cmdlog<CR>", desc = "Command history" } },
  dependencies = {
    "WKDSteve/lib.nvim",
    "nvim-telescope/telescope.nvim",
  },
  opts = {},
}
```

Every picker lives under the single `:Cmdlog` verb (`:Cmdlog favorites`,
`:Cmdlog nvim`, …), so `cmd = { "Cmdlog" }` covers all of them — there is no
list of variants to keep in sync. And a lazy plugin with no trigger at all is
a plugin that never loads: `:Cmdlog` will not exist.

## packer.nvim

```lua
use({
  "WKDSteve/cmdlog.nvim",
  requires = {
    "WKDSteve/lib.nvim",
    "nvim-telescope/telescope.nvim", -- or "ibhagwan/fzf-lua"
  },
  config = function()
    require("cmdlog").setup({ picker = "telescope" })
  end,
})
```

## vim-plug

```vim
Plug 'WKDSteve/lib.nvim'
Plug 'nvim-telescope/telescope.nvim' " or 'ibhagwan/fzf-lua'
Plug 'WKDSteve/cmdlog.nvim'
```

```lua
require("cmdlog").setup({ picker = "telescope" })
```

## Verifying

```
:checkhealth cmdlog
```

Checks the Neovim version, that `lib.nvim` is present, that the *configured*
backend is installed, and whether a shell history file was detected. Then open
`:Cmdlog` — bare, no subcommand — and you should see your recent `:` commands.

Full field-by-field detail is in
[FEATURES/PICKER.md](FEATURES/PICKER.md#checkhealth-cmdlog).

Next: [configuration.md](configuration.md) for every option and its default.
