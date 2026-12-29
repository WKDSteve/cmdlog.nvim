# Picker UI

The picker layer itself: backend choice, previews, and the
keymaps/entry-points around all of it.

## Picker backend: Telescope or fzf-lua

Every subcommand's picker is implemented against both backends;
`opts.picker` picks which one renders. Telescope has the fuller feature
set (previews, known-error highlighting, risky-command highlighting,
`<C-s>` cycling — all Telescope-only, see their own entries); fzf-lua is
the faster, more minimal option, with previews on Linux and macOS (none for
`:!` and `:term`).

- **Module:** `cmdlog/ui/picker_utils.lua`
- **Config:** `opts.picker = "telescope"` (default), `"fzf"`, or `"fzf-lua"` (an alias for `"fzf"`)

## Command previews

Previews what the highlighted entry would do before you commit to reusing
it. `:edit <file>` shows the file's contents if readable — reading is not
running, so that one always works. The same goes for `:e`, `:ed`, `:sp`,
`:split`, `:vs`, `:vsp` and `:vsplit` (and the abbreviations in between) with
exactly one file argument; `:e +10 file` has two and gets no preview.

Everything else needs `preview_execute = true`, which is **off by default**.
With it off, the preview shows the command line and why it was not run:

- `:!<shell>` — runs the shell command and shows its output
- `:term[inal] [cmd]` — runs `cmd` and shows its output, or notes there's no static preview for a bare `:term`
- `:help <topic>` — renders the help page via a headless Neovim instance
- `:lua <expr>` — runs the expression and shows the result (in-process under
  Telescope, in a headless Neovim under fzf-lua)

Under Telescope a `:!` or `:term` preview gets no input and is stopped after 10
seconds, or when the picker closes. Under fzf-lua these two are not previewed.
On Windows cmd.exe does not look for a program in the current folder during a
preview, unlike in a real `:!`; see [../configuration.md](../configuration.md).

The default is off because previewing is a browse action — you move the
cursor down a list — and the entries are not necessarily your own: shell
history and `extra_files` are folded in. Even with it on, an entry matching
`risky_patterns` and an argument that could end the command it is
interpolated into are still refused; see
[`ui/preview_policy.lua`](../../lua/cmdlog/ui/preview_policy.lua) and
[../configuration.md](../configuration.md).

Telescope renders previews everywhere; fzf-lua on Linux and macOS only, and
never for `:!` or `:term`.

- **Module:** `cmdlog/ui/telescope-previewer.lua`, `cmdlog/ui/fzf-previewer.lua`,
  `cmdlog/ui/preview_policy.lua`
- **Config:** `opts.preview_execute = false`

## Origin section dividers (Telescope only)

The combined pickers (`:Cmdlog`, `:Cmdlog full`) mix favorites, Neovim
history, shell history, and any `extra_files` entries into one list; each
non-favorite entry already carries a `[nvim]`/`[shell]`/`[extra]` suffix
(see `HISTORY.md`'s origin labels), but reading every line's suffix is
slower than seeing the blocks at a glance. A non-selectable `── nvim
history ──`-style divider row is spliced in before each origin block's
first entry — skipped entirely when fewer than two blocks are actually
non-empty, since a single-origin list has nothing to divide.

Only meaningful while the prompt is empty: dividers have an empty
`ordinal`, so the fuzzy sorter drops them out of view as soon as you start
typing — filtering has already broken the contiguous blocks by then
anyway. On a divider row `<CR>`, `<Tab>`, `<C-t>` and `<C-x>` do nothing and
the picker stays open (it carries `value = false`, which the mappings in
`ui/mappings.lua` guard on).

- **Module:** `cmdlog/ui/picker_utils.lua` (`M.section_dividers`, the
  `opts.sections` handling in `M.open_picker`)
- **Highlight:** `CmdlogSectionDivider` (linked to `Comment` by default)

## Known-error highlighting (Telescope only)

A command whose last run set a Vim error message is flagged with a `✗`
marker and highlight in the picker — a quiet warning before you reuse
something that already bit you once.

- **Module:** `cmdlog/core/errors.lua` (detection deferred via `vim.schedule()`, since `vim.v.errmsg` only updates after the command-line command actually executes)
- **Config:** `opts.errors_path`, gated by `opts.track_commands`

## Deleting history entries

`<C-x>` removes the selected command from its underlying history
source: Neovim's own `:` history via `histdel()` (in-memory/shada only,
no prompt), or the shell history file, which rewrites the file on disk
after a confirmation prompt since that touches state outside Neovim. In
the combined pickers, both sources are tried — whichever actually
contains the command gets updated.

- **Module:** `cmdlog/ui/mappings.lua`
- **Config:** `mappings.delete` (default `<C-x>`, set `false` to disable)

## Configurable picker keymaps

`<CR>` (insert without executing), `<Tab>` (toggle favorite), `<C-r>`
(refresh), `<C-x>` (delete), `<C-Space>` (mark for batch delete), `<C-t>`
(tag), `<C-s>` (cycle source), `<C-z>` (undo favorite), `<C-Up>`/`<C-Down>`
(reorder favorite) and `<C-g>` (lazygit, project picker) are all
remappable or individually disableable via `setup({ mappings = {...} })`;
`mappings.enabled = false` turns all of them off at once. The Telescope
prompt title shows a legend of the configured select, favorite, refresh and
undo keys, plus delete (bare `:Cmdlog`, `full`, `nvim[-full]`, `shell[-full]`), tag
(favorites) and cycle (`nvim`, `shell`, `favorites`, `project`) in the pickers that bind them,
generated from `config.options.mappings`.

- **Module:** `cmdlog/ui/mappings.lua`, `cmdlog/bindings/picker_mappings.lua`
- **Config:** `opts.mappings` — see [../configuration.md](../configuration.md)
- **Keymaps:** see [../BINDINGS.md#picker-keymaps](../BINDINGS.md#picker-keymaps)

## Optional entry-point keymaps (which-key aware)

`opts.keymaps` maps a `:Cmdlog` subcommand name (`""` for bare
`:Cmdlog`) to a normal-mode `lhs`, registered with a `desc` so
which-key.nvim (v3+) picks it up with no extra registration step.
Derived from the same catalog the command tree itself is built from
(`bindings/usrcmds.lua`), so a newly added subcommand is mappable
immediately — no second list to keep in sync. Naming a subcommand that
doesn't exist logs a warning instead of silently producing a dead
keymap.

- **Module:** `cmdlog/bindings/keymaps.lua`, `cmdlog/integrations/which_key.lua`
- **Config:** `opts.keymaps = { [""] = "<leader>ch", favorites = "<leader>cf", ... }` (empty by default)

## `:checkhealth cmdlog`

Verifies the Neovim version, that `lib.nvim` is installed (the command
tree and cross-platform fs/notify helpers are built on it), that the
configured picker backend is actually installed, and shell-history
detection. Reports unknown or invalid `setup()` options, the configured
picker backend, the detected shell and its history file, and whether
gitsuite.nvim and which-key.nvim are installed.

- **Module:** `cmdlog/health.lua`
- **Usercmds:** `:checkhealth cmdlog`
