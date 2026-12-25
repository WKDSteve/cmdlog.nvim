# What you get with the defaults

cmdlog reads the Neovim `:` history and the shell history and shows both in one
picker. It adds favorites that persist, per-project scoping, usage counts, and
a warning before re-running a command that failed last time.

![Cmdlog Picker Demo](./assets/Cmdlog-Picker-Demo.gif)

- **Neovim and shell history in one list** — `zsh`, `bash`, `fish`, `nu`, `ksh`,
  `csh` and PowerShell history files are detected per shell; entries in the
  combined pickers are labelled by origin and separated by divider rows.
- **Favorites and tags, persisted** — `<Tab>` marks, `<C-t>` tags, `<C-z>` undoes,
  `<C-Up>`/`<C-Down>` reorder; `:Cmdlog export`/`import` moves the list between
  machines.
- **Project-scoped history and favorites** — history recorded inside the current
  Git root, and optionally a separate favorites file per project.
- **Usage stats** — commands sorted by how often you actually ran them, annotated
  with the last use.
- **Risky-command highlighting** — `rm -rf`, `git reset --hard`, `:qa!` and
  friends stand out before you reuse them; the pattern list is yours to tune, and
  `:Cmdlog risky test <cmd>` says which pattern fired.
- **Known-error markers** — a command whose last run set an error message is
  flagged with `✗`.
- **Privacy filter** — commands matching `password`, `token`, `Bearer`, … are
  never written to cmdlog's own plaintext stores.
- **Previews** — `:edit` shows the file; `:help`, `:lua`, `:!` and `:term` show
  what *would* run, and only actually run it if you opt in with
  `preview_execute = true`.
- **Deleting entries** — `<C-x>` removes a command from its real source, be that
  Neovim's `:` history or the shell history file. In bare `:Cmdlog`, `full`,
  `nvim[-full]` and `shell[-full]` only.
- **Your own history files** — `extra_files` folds arbitrary plain-text command
  lists in as read-only sources.
- **Configurable keys, which-key aware** — every in-picker key is remappable or
  disableable, and optional normal-mode entry points carry a `desc`.

Expect bugs, especially around shell history on Windows.

![Favorites Picker](./assets/Cmdlog-Favorites-Picker.png)

One page per feature, with the reasoning behind each, in
[FEATURES/README.md](FEATURES/README.md). Every command in this list is
detailed in [commands.md](commands.md).
