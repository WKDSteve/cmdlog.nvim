# Composer

## The `:Cmdlog <subcommand>` command tree

Every picker cmdlog offers is a route under one command, `:Cmdlog`, built on
`lib.nvim.bindings.usercmd.composer` instead of ten separate `:CmdlogXxx` commands.
`<Tab>` completes the subcommand name. This replaced an earlier surface of
seven flat commands (`:CmdlogFavorites`, `:CmdlogNvimFull`, ...) — a repo
still on an old `docs/BINDINGS.md` or blog post describing those flat names
is describing the pre-merge plugin, not this one.

- **Tab:** true
- **Module:** `cmdlog/bindings/usrcmds.lua` (`M.catalog`, `M.register`)
- **Usercmds:** see the table below

`M.catalog` is the single list the picker routes and the entry-point keymaps
(`keymaps.*` in `setup()`) derive from — adding a subcommand means adding one
entry here (and documenting it in `commands.md` and `BINDINGS.md`, which are
written by hand). Three routes,
`risky test`, `export` and `import`, are registered directly in `M.register()`
instead of living in `M.catalog`: each takes an argument, unlike every catalog
entry's zero-arg picker function, so they're kept out of the list that
`bindings.keymaps` also reads to build zero-arg entry-point keymaps.

### The current subcommand list

- *(bare)* `:Cmdlog` — favorites + history combined, deduplicated
- `:Cmdlog full` — all commands, including duplicates
- `:Cmdlog nvim` — favorites, then Neovim `:`-command history, deduplicated
- `:Cmdlog nvim-full` — favorites, then Neovim `:`-command history, nothing filtered
- `:Cmdlog shell` — favorites, then shell command history, deduplicated
- `:Cmdlog shell-full` — favorites, then shell command history, including duplicates
- `:Cmdlog favorites` — favorited commands
- `:Cmdlog project` — command history for the current Git project
- `:Cmdlog lua` — Lua-mode command history (`:lua`, `:lua=`, `:=`), deduplicated
- `:Cmdlog stats` — commands sorted by usage frequency
- `:Cmdlog risky test <command>` — *(action, not a picker)* reports which `risky_patterns` match a command line
- `:Cmdlog export [path]` — *(action, not a picker)* writes favorites to JSON
- `:Cmdlog import path` — *(action, not a picker)* merges favorites from JSON

### `full` vs. non-`full`

The plain form of a history subcommand (`nvim`, `shell`, bare `:Cmdlog`)
dedupes by command text, keeping the most recent occurrence — what you
almost always want when hunting for "that command I ran earlier". The
`-full` / `full` variant keeps every occurrence, newest first, including runs
of the exact same command minutes apart (not for Neovim's own `:` history,
which keeps one entry per command). Reach for the
`full` variant when the *repetition itself* is the thing you care about
(e.g. "how many times did I actually run this today", cross-checked
against `:Cmdlog stats`), not as the default way to browse history.

### Discovering the current routes without leaving the editor

The catalog is also readable at runtime, which is the more reliable
source than any static doc page (including this one) if the two ever
disagree:

```
:lua vim.print(require("cmdlog.bindings").catalog())
```
