# Glossary

The words this repository uses, explained as far as they matter here. It is not
a manual: each entry says what the term means in cmdlog.nvim and where to read
more. How to use the commands is in [commands.md](commands.md).

- [Terms of this plugin](#terms-of-this-plugin)
- [Safety and privacy](#safety-and-privacy)
- [Neovim](#neovim)
- [Tools and libraries](#tools-and-libraries)

## Terms of this plugin

| Term | Meaning here | More |
| --- | --- | --- |
| **Source** | Where a picker's entries come from: Neovim `:` history, shell history, favorites, project history, Lua-mode history, usage stats or extra files. | [HISTORY.md](FEATURES/HISTORY.md) |
| **Combined picker** | `:Cmdlog` and `:Cmdlog full`: favorites first, then Neovim history, shell history and extra files in one list. | [commands.md](commands.md#cmdlog) |
| **`full`** | The variants `full` and `shell-full` keep repeated commands; the plain forms list each command once. `nvim-full` filters nothing, but Neovim itself keeps one entry per command. | [COMPOSER.md](FEATURES/COMPOSER.md#full-vs-non-full) |
| **Reuse (insert)** | `<CR>` puts the chosen command on the command line. It is not run. | [BINDINGS.md](BINDINGS.md#picker-keymaps) |
| **Favorite** (`★`) | A command you marked (`<Tab>`), kept in a JSON file and listed first. | [FAVORITES.md](FEATURES/FAVORITES.md#favorites-management) |
| **Tag** | A free-form label on a favorite (`<C-t>` in the favorites picker), stored apart from the favorites list. | [FAVORITES.md](FEATURES/FAVORITES.md#favorite-tags) |
| **Project-scoped favorites** | Opt-in (`project_scoped.enabled`): one favorites file per Git project instead of the global one. | [FAVORITES.md](FEATURES/FAVORITES.md#project-scoped-favorites-opt-in) |
| **Project history** | The `:` commands cmdlog recorded while you were inside a Git project (`:Cmdlog project`). Older history is not attributed to a project. | [HISTORY.md](FEATURES/HISTORY.md#project-based-history) |
| **Usage stats** | How often and when each recorded command was run (`:Cmdlog stats`). | [HISTORY.md](FEATURES/HISTORY.md#usage-stats) |
| **Extra files** (`extra_files`) | Your own text files with one command per line, listed as read-only entries: no delete. | [HISTORY.md](FEATURES/HISTORY.md#extra_files-folding-in-your-own-history-files) |
| **Origin label, section divider** | In the combined pickers, the mark `nvim`, `shell` or `extra` on an entry and the header row above each block. Telescope only. | [PICKER.md](FEATURES/PICKER.md#origin-section-dividers-telescope-only) |
| **Cycle source** | `<C-s>` in a picker goes on to the next one (nvim, shell, favorites, project) and keeps the typed prompt. Telescope only. | [HISTORY.md](FEATURES/HISTORY.md#cycling-between-pickers) |
| **Picker backend** | The UI that draws the lists: Telescope (default) or fzf-lua, option `picker`. Under fzf-lua only `<CR>` is bound. | [PICKER.md](FEATURES/PICKER.md) |

## Safety and privacy

| Term | Meaning here | More |
| --- | --- | --- |
| **Tracking** (`track_commands`) | Recording every executed `:` command; it feeds project history, usage stats and the error markers. On by default. | [configuration.md](configuration.md) |
| **Privacy filter** (`redact_patterns`) | Commands matching one of these Lua patterns are never written to project history, stats or the error log. | [SAFETY.md](FEATURES/SAFETY.md#privacy-filter-redact_patterns) |
| **Risky command** (`risky_patterns`) | A command matching one of these Lua patterns (`rm -rf`, `git reset --hard`, ...). It is highlighted, and a preview never runs it. | [SAFETY.md](FEATURES/SAFETY.md#risky-command-highlighting) |
| **Known-error marker** (`✗`) | The command's last recorded run set a Vim error message. Telescope only. | [PICKER.md](FEATURES/PICKER.md#known-error-highlighting-telescope-only) |
| **Execution preview** (`preview_execute`) | Lets a preview run a `:!`, `:term`, `:help` or `:lua` entry. Off by default; `:edit` previews only read the file. | [PICKER.md](FEATURES/PICKER.md#command-previews) |

## Neovim

| Term | Meaning here | More |
| --- | --- | --- |
| **Command-line history** (`nvim`) | The `:` commands Neovim remembers itself. Deleting an entry here uses `histdel()`; no file is rewritten by cmdlog. | [`:help cmdline-history`](https://neovim.io/doc/user/cmdline/#cmdline-history) |
| **Lua-mode history** | The part of the `:` history that is `:lua`, `:lua=` or `:=` (`:Cmdlog lua`). | [HISTORY.md](FEATURES/HISTORY.md#lua-mode-history) |
| **Health check** | `:checkhealth cmdlog`: reports Neovim version, lib.nvim, picker backend and shell history file. | [PICKER.md](FEATURES/PICKER.md#checkhealth-cmdlog) |

## Tools and libraries

| Term | Meaning here | More |
| --- | --- | --- |
| **Shell history file** | The file your shell writes (zsh, bash, fish, nu, ksh, csh, PowerShell). Deleting an entry rewrites it, after a confirmation. | [HISTORY.md](FEATURES/HISTORY.md#shell-history-integration) |
| **lib.nvim** | Shared base of the plugins of this family: command layer, notifications, file writes, progress. | [lib.nvim](https://github.com/WKDSteve/lib.nvim) |
| **testing.nvim** | Test runner of this family; runs the specs headless. | [testing.nvim](https://github.com/WKDSteve/testing.nvim) |
