# Configuration

Every `setup()` option, its default, and where the plugin reads it. Nothing is
mandatory — `setup({})` is a complete configuration.

The defaults live in one place, [`lua/cmdlog/config/DEFAULTS.lua`](../lua/cmdlog/config/DEFAULTS.lua),
each with the comment explaining why it has the value it has. `setup()` merges
your table over a fresh copy of them (through `lib.lua.config`) and exposes the
result as `config.options`, which is the only way plugin code reads an option.

Options are validated *before* that merge: an unknown key -- at the top
level, or inside `extra_files`, `project_scoped`, `mappings`, or
`shell_history` -- is dropped with a did-you-mean hint (`mappings = {
select = false, slect = "<C-s>" }` reports `mappings.slect (did you mean
'mappings.select'?)`), instead of silently surviving the merge as a dead
field with its default still in force. A known key with the wrong type
(`mappings = false`, `track_commands = "no"`, a numeric `mappings.select`),
or a `picker` other than `"telescope"`, `"fzf"` or `"fzf-lua"`, likewise
falls back to its default instead of reaching `config.options` as-is
(`redact_patterns`, `risky_patterns` and the `mappings.*` keys also accept
`false`). Both are reported once via `vim.notify` and again by
`:checkhealth cmdlog`.

## The defaults at a glance

| Option | Default | What it decides |
| --- | --- | --- |
| `picker` | `"telescope"` | Backend: `"telescope"`, `"fzf"`, or `"fzf-lua"` (an alias for `"fzf"`) |
| `favorites_path` | `stdpath("data")/cmdlog/favorites.json` | Where favorites are stored |
| `favorite_tags_path` | `…/cmdlog/favorite_tags.json` | Where favorite tags are stored |
| `project_history_path` | `…/cmdlog/project_history.json` | Per-project command history |
| `stats_path` | `…/cmdlog/stats.json` | Usage counts and last-used timestamps |
| `errors_path` | `…/cmdlog/errors.json` | Commands whose last run errored |
| `shell_history_path` | `"default"` | Auto-detect the shell's history file, or a path |
| `shell_history` | `{}` | `{ parse, matches }` escape hatch for an unknown format |
| `track_commands` | `true` | Record `:` commands at all (gates the three stores above) |
| `redact_patterns` | `{ "password", "secret", "token", "bearer", "api[-_]?key" }` | Never recorded |
| `extra_files` | `{ history = {}, all = {} }` | Your own plain-text history files |
| `project_scoped` | `{ enabled = false }` | One favorites file per Git project |
| `mappings` | see below | In-picker keys (Telescope only) |
| `keymaps` | `{}` | Optional normal-mode entry points |
| `preview_execute` | `false` | Whether a preview may *run* an entry |
| `highlight_risky` | `true` | Highlight destructive-looking commands |
| `risky_patterns` | ten Lua patterns (`rm -rf`, `git reset --hard`, …) | What counts as risky |

Usage counts, project history and the error log are not written per command:
they are collected for up to 30 seconds (less when Neovim exits, loses the
focus or is suspended), so a killed Neovim loses at most those. Several
Neovim instances can share the files: each write reads the file again under a
lock (`.<name>.lock` beside it) and adds its own changes to it.

A file that is broken is copied to `<name>.corrupt` (then `.corrupt.2`, …)
before it is written again. If it cannot be read or copied, it stays as it is,
and changes to it are not saved; a message says so.

## Options in detail

### `mappings`

```lua
mappings = {
  enabled = true,
  select = "<CR>",                 -- insert selected command into the cmdline
  toggle_favorite = "<Tab>",       -- mark/unmark the selected command as favorite
  refresh = "<C-r>",               -- refresh the current picker
  delete = "<C-x>",                -- delete the entry, or every marked one (bare, full, nvim[-full], shell[-full] only)
  toggle_selection = "<C-Space>",  -- mark/unmark an entry for a batch delete
  tag = "<C-t>",                   -- tag the selected favorite (favorites picker only)
  cycle_source = "<C-s>",          -- rotate to the next picker (nvim, shell, favorites, project only)
  undo_favorite = "<C-z>",         -- undo the most recent favorite toggle
  move_favorite_up = "<C-Up>",     -- move the selected favorite up (favorites picker only)
  move_favorite_down = "<C-Down>", -- move the selected favorite down (favorites picker only)
  lazygit = "<C-g>",               -- open gitsuite.nvim's lazygit for the project root (project picker only, optional soft dep)
}
```

Set any `mappings.*` entry to `false` to disable that keybinding, or to a different key string to remap it. Set `mappings.enabled = false` to disable all cmdlog-internal picker mappings at once.

`mappings.tag` only binds in the favorites picker: tags are stored per
favorite, so tagging a command that is not one has nothing to attach to.

`mappings` applies to the **Telescope backend only**. With `picker = "fzf"` the
whole table is ignored: fzf-lua receives a single `default` action that inserts
the selected command into the cmdline (the same as `mappings.select`), and
nothing listed here is bound. See [BINDINGS.md](./BINDINGS.md).

### `keymaps`

Optional map of `:Cmdlog` subcommand name to a normal-mode `lhs`. Use `""`
for bare `:Cmdlog`. Registered via `vim.keymap.set` with a `desc`; also
passed to `which-key.nvim`'s `add()` when it is installed, so the
descriptions show up there too. See `lua/cmdlog/integrations/which_key.lua`.

An entry naming a subcommand that does not exist is skipped with a warning
rather than silently producing a dead keymap.

### Deleting history entries

`mappings.delete` (default `<C-x>`) removes the selected command from its
underlying history source. It is bound in the history pickers (bare `:Cmdlog`,
`full`, `nvim`, `nvim-full`, `shell`, `shell-full`), not in `favorites`,
`project`, `lua` or `stats`:

- Neovim `:` command history — via `vim.fn.histdel()`. In-memory/shada only,
  no confirmation prompt.
- Shell history file — rewrites the file on disk after a confirmation
  dialog (No first and focused), since this touches a file outside of Neovim's own state.
- In the combined `:Cmdlog`/`:Cmdlog full` pickers, both sources are tried;
  whichever one(s) actually contain the command are updated.

**Batch delete.** `mappings.toggle_selection` (default `<C-Space>`) marks
entries; `<C-x>` then deletes every marked one instead of the entry under the
cursor. Telescope's own multi-select key is `<Tab>`, which is already
`toggle_favorite` here, hence a separate key.

A batch asks **once** ("Delete N selected entries…") and then suppresses the
per-command shell prompt — otherwise deleting five entries would ask five
separate questions. With nothing marked, `<C-x>` behaves exactly as before,
including the single-command confirmation for shell entries.

Set `mappings.delete = false` to disable deleting, or
`mappings.toggle_selection = false` to keep single-entry deletion only.

### Project-based favorites (opt-in)

By default all favorites live in one global `favorites_path` file. Set
`project_scoped.enabled = true` to keep a separate favorites file per Git
project instead:

```lua
require("cmdlog").setup({
  project_scoped = { enabled = true },
})
```

When enabled, cmdlog looks for `.git` (a directory, or the file of a worktree
or submodule) upward from the current working directory. If found, favorites are stored in
`<dir of favorites_path>/projects/<repo-name>-<hash>.json` instead of the
global file. Outside of a Git repo (or with `project_scoped.enabled = false`,
the default), the global `favorites_path` is used as before — existing
favorites are unaffected unless you opt in.

### `redact_patterns` (privacy filter)

Lua patterns (`string.find`, same shape as `risky_patterns`) checked in
`core/tracker.lua` before anything is written: a `:` command matching any
pattern, as typed or in lower case (`GITHUB_TOKEN=` matches `token`), is never
recorded to project history, usage stats, or the error
log. This matters because those stores are plaintext JSON under
`stdpath("data")`, and e.g. `:!curl -H "Authorization: Bearer …"` would
otherwise persist the token there forever.

Default: `{ "password", "secret", "token", "bearer", "api[-_]?key" }`. Set
to `false` (or `{}`) to disable.

### `extra_files`

Folds your own plain-text command files (one command per line) into the
pickers as additional read-only history sources — their files are never
changed (no delete), the entries are listed alongside Neovim/shell history:

```lua
require("cmdlog").setup({
  extra_files = {
    history = { "~/my_global_history.txt" },
    all = { "~/my_favs.txt" },
  },
})
```

`history` entries are folded into the Neovim-history-based pickers
(`:Cmdlog nvim`, `:Cmdlog nvim-full`) and the combined pickers (`:Cmdlog`,
`:Cmdlog full`); `all` entries only into the latter. In the combined
pickers, entries from either list are labelled `extra` — see the next
section.

### Origin labels in the combined pickers

`:Cmdlog` and `:Cmdlog full` show where each non-favorite entry came from
— `nvim`, `shell`, or `extra` (from `extra_files`) — next to the command,
via `picker_utils`' `opts.labels` hook. Favorites are already distinguished
by the `★` marker; a favorite row carries no origin label (in `:Cmdlog full`
a favorite that is also in a history stands there a second time, and that row
carries the history's label).

On top of that, both pickers also insert a `── nvim history ──`-style
divider row before each origin block's first entry (Telescope only, and
only visible while the prompt is empty — see
[FEATURES/PICKER.md](./FEATURES/PICKER.md#origin-section-dividers-telescope-only)),
so it's obvious at a glance where e.g. the shell block ends and the nvim
block begins, without reading every label.

### `mappings.cycle_source`

Rotates the open picker to the next one in a fixed order (`nvim` → `shell`
→ `favorites` → `project` → back to `nvim`), carrying over whatever
prompt text was typed so far. Bound in these four pickers only. Telescope only, for the same reason
decoration is Telescope-only (see `risky_patterns` below): fzf-lua entries
double as the value fed back to actions. Default `<C-s>`; set to `false`
to disable.

### Favorites: undo and manual reordering

`mappings.undo_favorite` (default `<C-z>`) reverts the most recent
`<Tab>` toggle — single-level, only the last toggle is remembered, and
only for the project/global favorites file it applied to.

`mappings.move_favorite_up`/`move_favorite_down` (default `<C-Up>`/
`<C-Down>`) swap the selected favorite's position in the persisted list
order. Only bound in the favorites picker, where display order is exactly
that persisted order (elsewhere, order is Telescope's own sort).

### Project: lazygit

`mappings.lazygit` (default `<C-g>`) opens
[gitsuite.nvim](https://github.com/WKDSteve/gitsuite.nvim)'s lazygit
float for the current project's Git root, straight from the project
history picker (`:Cmdlog project` / the `project` source in `cycle_source`
rotation) — no need to leave the picker to run `:Git ui lazygit` yourself.
Only bound in the project picker, since it is the only one with a Git root
to open. Optional soft dependency: without gitsuite.nvim installed, the
mapping notifies instead of erroring; every other mapping still works.

### Favorites export/import

`:Cmdlog export [path]` writes the current favorites list to a JSON file
(`path` defaults to the favorites file's own path with `.json` replaced by
`.export.json`); `:Cmdlog import path` reads one back and merges it with the
current list (existing favorites kept, new ones appended, deduplicated).
See `core/favorites.lua`'s `M.export`/`M.import`. Useful as a migration
path between machines, or a manual backup before a risky edit.

### Risky command highlighting

`risky_patterns` is a list of Lua patterns (`string.find`, not regex) matched
against every entry shown in a picker. A match is highlighted with the
`CmdlogRiskyCommand` highlight group (linked to `DiagnosticError` by default —
override it with `vim.api.nvim_set_hl(0, "CmdlogRiskyCommand", { ... })` after
`setup()`). Set `highlight_risky = false`, or `risky_patterns = {}`, to
disable it. Currently Telescope-only.

**Testing a pattern.** `:Cmdlog risky test <command>` reports which patterns
match a given command line:

```
:Cmdlog risky test git reset --hard HEAD~1
```
```
Command: git reset --hard HEAD~1
Matched 1 of 10 pattern(s):
  git%s+reset%s+%-%-hard
```

Lua patterns are just similar enough to regexes to be written wrong with
confidence, and a picker only shows whether *some* pattern fired — never
which, and never the difference between "my pattern is broken" and "this
command isn't risky". Matching here ignores `highlight_risky`, since someone
tuning patterns wants them evaluated either way; the output says so when that
switch is off. A malformed pattern excludes itself instead of raising.

### `preview_execute` (previews do not run commands)

Off by default. With it off, a picker's preview never executes a history
entry: `:edit <file>` shows the file, and `:help`, `:lua`, `:terminal` and
`:!` show the command line and a note instead of their output.

That is the default because previewing is a browse action — you move the
cursor down a list — and because the entries are not necessarily your own.
`extra_files` folds arbitrary plain-text files in as history sources, and
shell history is folded in too. With execution on, arrowing past
`:!rm -rf build` runs it, past `:lua vim.fn.delete(x)` deletes `x` again,
past `:term <cmd>` spawns it. A `:!` or `:term` preview gets no input and is
stopped after 10 seconds, or when the picker closes.

On Windows such a preview differs from a real `:!` in one point: cmd.exe does
not look for a program in the current folder, only on `%PATH%`, so a `git.exe`
in a cloned project is not started. `:!build` with a `build.bat` beside you is
therefore "not recognized" in the preview; `:!.\build` works in both.

Turn it on if you want the output previews back:

```lua
require("cmdlog").setup({ preview_execute = true })
```

Two things still refuse to run even then:

- **an entry matching `risky_patterns`.** That list exists to name the
  commands whose whole problem is running them a second time; highlighting one
  as destructive and then executing it on hover would contradict the
  highlight.
- **an argument that could end the command it is interpolated into.** A
  `:help` topic goes into a Vim `-c` string, where `|` starts a new command,
  and on the fzf side into a single-quoted shell word as well. `:help x | !cmd`
  was a working injection through exactly that path.

A file on another computer (`\\server\share`) is not previewed: on Windows a
look at it connects there and signs your account in.

Reading a file for `:edit` is unaffected by any of this: reading is not
running.

### Unsupported shell-history formats

`shell_history` is the escape hatch when the built-in per-shell parsers can't
read your history file — a custom `HISTTIMEFORMAT`, a wrapper that rewrites
the file, a shell that isn't covered:

```lua
shell_history = {
  parse   = function(lines, shell) ... end,  -- raw lines -> commands
  matches = function(line, cmd) ... end,     -- does this raw line hold that command
},
```

Both halves belong together. `parse` is what the pickers show; `matches` is
what deleting needs, since `delete_entry` has to find the *raw line* a
command came from in order to remove it. **Setting `parse` without `matches`
makes deletion refuse** rather than fall back to the built-in matcher —
deleting rewrites the history file, and a matcher that doesn't know your
format would remove the wrong lines.

A `parse` that raises is contained: the shell history comes back empty with a
warning, instead of breaking the picker.

Auto-detection failing is not a dead end. When no known shell is found — the
usual case on Windows, where `$SHELL` is unset and the probed default
locations may hold nothing — a `shell_history_path` you set by hand is still
read. Without a known `$SHELL`, its format follows the file name:
`.zsh_history` as zsh, `.bash_history` as bash, `fish_history` as fish,
`ConsoleHost_history.txt` as PSReadLine, any other name one command per line (`parse` then gets that shell, or `""`). It
never takes the format of some other shell whose default history happens to
exist in your home.

### Optional entry-point keymaps

`keymaps` (empty by default) lets you assign normal-mode keys that call
`:Cmdlog` and its subcommands directly, e.g.:

```lua
require("cmdlog").setup({
  keymaps = {
    [""] = "<leader>ch",
    favorites = "<leader>cf",
    project = "<leader>cp",
  },
})
```

Every entry is registered with a `desc`, so [which-key.nvim](https://github.com/folke/which-key.nvim)
picks it up automatically. See [BINDINGS.md](./BINDINGS.md) for the full list
of keys.

### `track_commands`

When `true` (default), every `:` command is recorded via a single
`CmdlineLeave` autocmd (`core/tracker.lua`), feeding `project_history`,
`stats` and `errors`. Set to `false` to disable all three and skip the
autocmd entirely.

Adding a new option to the plugin is a contributor's question, not a user's —
it is in [CONTRIBUTING.md](CONTRIBUTING.md#adding-a-configuration-option).
