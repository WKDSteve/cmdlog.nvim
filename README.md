![cmdlog-nvim](assets/icons/cmdlog-nvim/png/cmdlog-nvim-128.png)

> **Beta stage — active development.** This repository is past its first shape and in
> active use, but the surface is not frozen: breaking changes are still possible. Pin a
> commit or tag if you depend on it.

# cmdlog.nvim

```
 ██████╗███╗   ███╗██████╗ ██╗      ██████╗  ██████╗
██╔════╝████╗ ████║██╔══██╗██║     ██╔═══██╗██╔════╝
██║     ██╔████╔██║██║  ██║██║     ██║   ██║██║  ███╗
██║     ██║╚██╔╝██║██║  ██║██║     ██║   ██║██║   ██║
╚██████╗██║ ╚═╝ ██║██████╔╝███████╗╚██████╔╝╚██████╔╝
 ╚═════╝╚═╝     ╚═╝╚═════╝ ╚══════╝ ╚═════╝  ╚═════╝
                                            .nvim
```

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![Neovim](https://img.shields.io/badge/Neovim-0.11%2B-57A143?logo=neovim&logoColor=white)](https://neovim.io)
[![Lua](https://img.shields.io/badge/Lua-5.1%2FLuaJIT-2C2D72?logo=lua&logoColor=white)](https://www.lua.org)
![Status](https://img.shields.io/badge/status-beta-orange)
[![wkd](https://img.shields.io/badge/wkd-family-c6ff3d)](https://wkdsteve.github.io/wkd/p/cmdlog/)

> Part of the [wkd](https://wkdsteve.github.io/wkd/) family — see this plugin's [page](https://wkdsteve.github.io/wkd/p/cmdlog/) on the site.

View, search and reuse the Neovim command-line (`:`) history and the shell
history through Telescope or fzf-lua. A chosen command is put on the command
line, not run.

![Cmdlog Picker UI](./docs/assets/Cmdlog-Picker-UI.png)

---

## Documentation

Start at [docs/README.md](docs/README.md) — what's where, and which question
each page answers.

### The Basics

- [Requirements](docs/installation.md#requirements) — Neovim version, required plugins and one picker backend.
- [Installation](docs/installation.md) — every package manager, and what lazy-loading costs.
- [Quickstart](docs/quickstart.md) — the first thing to run after installing.

### Configuration

- [All options](docs/configuration.md) — every `setup()` option, its default, and where it is read.
- [Commands](docs/commands.md) — each `:Cmdlog` subcommand and its arguments.
- [Bindings](docs/BINDINGS.md) — every user command, in-picker keymap and autocmd.

### The Rest

- [What you get with the defaults](docs/what-you-get.md) — the 5–8 things that matter on day one.
- [Features](docs/FEATURES/README.md) — one page per part of the plugin, and why each has its shape.
- [Glossary](docs/GLOSSARY.md) — the terms this plugin uses, and what they mean here.
- [Workflow](docs/WORKFLOW.md) — how the subcommands, favorites, tags and scoping combine into a habit.
- [Around it](docs/around-it.md) — how this plugin's scope differs from its siblings in the collection.
- [Integrations](docs/integrations.md) — which third-party plugins cmdlog notices when installed.
- [Health check](docs/FEATURES/PICKER.md#checkhealth-cmdlog) — what `:checkhealth cmdlog` reports.
- [Adding a picker backend](docs/add_picker.md) — what a third front end would have to implement.
- [Contributing](docs/CONTRIBUTING.md) — ground rules and project layout.
- [Feedback](https://github.com/WKDSteve/cmdlog.nvim/issues)

`:help cmdlog` is the same reference inside the editor.

---

## License

MIT — see [LICENSE](LICENSE).

<!-- connections:begin (written by the app-icons tool of the workshop; change integrations.json there, not this block) -->
## Connections

![cmdlog.nvim: what it uses and what uses it](assets/graphs/cmdlog.nvim.png)

**Uses**

- [gitsuite.nvim](https://github.com/WKDSteve/gitsuite.nvim): cmdlog.nvim can open the git UI of gitsuite.nvim from a mapping (`gitsuite.features.ui`). ([picture](assets/graphs/pair/cmdlog.nvim--gitsuite.nvim.png))
- [lib.nvim](https://github.com/WKDSteve/lib.nvim): the shared base of the plugins.
<!-- connections:end -->
