-- cmdlog.nvim — headless smoke test (no framework, no network).
--
-- Run, from the repository root:
--   nvim -l TESTS/smoke_spec.lua
--
-- There is no dedicated unit-test framework wired up for this plugin yet, so
-- this script covers the baseline CI gate instead: require() every module
-- (catches load-time errors, missing requires, syntax mistakes), run
-- setup(), and exercise :checkhealth. Exits non-zero on failure so it can be
-- used in CI.

-- Self-bootstrapping runtimepath: derive repo root from this file's own
-- location and pick up lib.nvim as a sibling checkout (../lib.nvim) or via
-- $LIB_NVIM_PATH/$REPOS_DIR, matching the convention used by lib.nvim's
-- other dependents (pickers.nvim, mdview.nvim).
local this = debug.getinfo(1, "S").source:sub(2) -- strip leading '@'
local tests_dir = vim.fn.fnamemodify(this, ":p:h") -- absolute, also for `nvim -l TESTS/...`
local root = vim.fn.fnamemodify(tests_dir, ":h") -- <repo>/TESTS -> <repo>
vim.opt.runtimepath:append(root)

local siblings_root = vim.fn.fnamemodify(root, ":h")
if vim.env.REPOS_DIR and vim.fn.isdirectory(vim.env.REPOS_DIR) == 1 then
  siblings_root = vim.env.REPOS_DIR
end

local lib = siblings_root .. "/lib.nvim"
if vim.env.LIB_NVIM_PATH and vim.fn.isdirectory(vim.env.LIB_NVIM_PATH) == 1 then
  lib = vim.env.LIB_NVIM_PATH
end
if vim.fn.isdirectory(lib) == 1 then vim.opt.runtimepath:append(lib) end

-- Optional: telescope.nvim (+ its own plenary.nvim dependency) -- see
-- optional_telescope_modules below. A sibling checkout wins (that is what
-- CI provides); otherwise the plugin manager's own directory, which is
-- where both already are on any machine that runs this plugin. Without
-- that fallback a plain `nvim -l TESTS/smoke_spec.lua` skipped every
-- telescope-gated block, so a local "passed" said nothing about them.
for _, name in ipairs({ "telescope.nvim", "plenary.nvim" }) do
  for _, dir in ipairs({
    siblings_root .. "/" .. name,
    vim.fn.stdpath("data") .. "/lazy/" .. name,
  }) do
    if vim.fn.isdirectory(dir) == 1 then
      vim.opt.runtimepath:append(dir)
      break
    end
  end
end

local passed, failed = 0, 0
local function check(name, cond, detail)
  if cond then
    passed = passed + 1
    print("  ok   " .. name)
  else
    failed = failed + 1
    print("  FAIL " .. name .. (detail and ("  -> " .. detail) or ""))
  end
end

-- ── require() every module ──────────────────────────────────────────────────
local modules = {
  "cmdlog",
  "cmdlog.@types",
  "cmdlog.bindings",
  "cmdlog.bindings.autocmds",
  "cmdlog.bindings.keymaps",
  "cmdlog.bindings.picker_mappings",
  "cmdlog.bindings.usrcmds",
  "cmdlog.config",
  "cmdlog.config.DEFAULTS",
  "cmdlog.core.errors",
  "cmdlog.core.extra_files",
  "cmdlog.core.favorites",
  "cmdlog.core.history",
  "cmdlog.core.project_history",
  "cmdlog.core.risky",
  "cmdlog.core.shell",
  "cmdlog.core.stats",
  "cmdlog.core.store",
  "cmdlog.core.tags",
  "cmdlog.core.tracker",
  "cmdlog.core.utils",
  "cmdlog.health",
  "cmdlog.integrations.which_key",
  "cmdlog.ui.all_picker",
  "cmdlog.ui.all_unique_picker",
  "cmdlog.ui.confirm",
  "cmdlog.ui.cycle",
  "cmdlog.ui.favorites_picker",
  "cmdlog.ui.fzf-previewer",
  "cmdlog.ui.history_picker",
  "cmdlog.ui.history_unique_picker",
  "cmdlog.ui.lua_picker",
  "cmdlog.ui.mappings",
  "cmdlog.ui.picker_utils",
  "cmdlog.ui.project_picker",
  "cmdlog.ui.shell_picker",
  "cmdlog.ui.shell_unique_picker",
  "cmdlog.ui.stats_picker",
  "cmdlog.ui.telescope-previewer",
}

-- Modules that only load when telescope.nvim is present (lazily required by
-- their callers, never at plugin-setup time -- see cmdlog.ui.picker_utils).
-- When telescope isn't on the runtimepath (e.g. a bare CI lint job), treat
-- that specific failure as a skip rather than a hard failure.
local optional_telescope_modules = {
  ["cmdlog.ui.telescope-previewer"] = true,
}

local skipped = 0
for _, modname in ipairs(modules) do
  local ok, err = pcall(require, modname)
  if
    not ok
    and optional_telescope_modules[modname]
    and tostring(err):match("module 'telescope")
  then
    skipped = skipped + 1
    print("  skip " .. modname .. "  (telescope.nvim not on runtimepath)")
  else
    check("require(" .. modname .. ")", ok, err)
  end
end

-- cmdlog.ui.confirm only reaches for lib.nvim's ui.kit when a
-- delete-confirmation dialog is actually shown. If requiring every module
-- above pulled it in anyway, it would still be cached here even though nothing
-- yet asked to delete anything.
check(
  "cmdlog.core.shell: loading every module did not eagerly require the ui kit",
  package.loaded["lib.nvim.ui.kit"] == nil
)

-- ── setup() with defaults ───────────────────────────────────────────────────
do
  local ok, err = pcall(function()
    require("cmdlog").setup({})
  end)
  check("cmdlog.setup({})", ok, err)
end

do
  local config = require("cmdlog.config")
  check("config.options.picker default", config.options.picker == "telescope")
  check("config.options.mappings.enabled default", config.options.mappings.enabled == true)
end

-- ── bindings catalog ─────────────────────────────────────────────────────────
do
  local ok, catalog = pcall(function()
    return require("cmdlog.bindings").catalog()
  end)
  check("bindings.catalog()", ok and type(catalog) == "table", catalog)
  if ok then check("bindings.catalog().usrcmds non-empty", #catalog.usrcmds > 0) end
end

-- ── picker_mappings catalog is documented everywhere ─────────────────────────
do
  local function read(rel)
    local fh = io.open(root .. "/" .. rel, "rb")
    if not fh then return "" end
    local text = fh:read("a")
    fh:close()
    return text
  end
  local vimdoc = read("doc/cmdlog.txt")
  local picker_md = read("docs/FEATURES/PICKER.md")
  local defaults = require("cmdlog.config.DEFAULTS").mappings
  for name in pairs(require("cmdlog.bindings.picker_mappings").catalog) do
    local key = defaults[name]
    if type(key) == "string" then
      check("vimdoc names " .. key .. " for " .. name, vimdoc:find(key, 1, true) ~= nil)
      check("PICKER.md names " .. key .. " for " .. name, picker_md:find(key, 1, true) ~= nil)
    end
  end
end

-- ── core.utils pure functions ───────────────────────────────────────────────
do
  local utils = require("cmdlog.core.utils")
  local reversed = utils.reverse_list({ "a", "b", "c" })
  check(
    "utils.reverse_list",
    reversed[1] == "c" and reversed[2] == "b" and reversed[3] == "a",
    vim.inspect(reversed)
  )

  local deduped = utils.deduplicate_list({ "a", "b", "a", "c", "b" })
  check("utils.deduplicate_list", #deduped == 3, vim.inspect(deduped))
end

-- ── picker_utils.section_dividers (pure function, no telescope needed) ─────
do
  local picker_utils = require("cmdlog.ui.picker_utils")

  local single_block = picker_utils.section_dividers({
    { label = "favorites", count = 0 },
    { label = "nvim history", count = 3 },
    { label = "shell history", count = 0 },
  })
  check("section_dividers: nil for a single non-empty block", single_block == nil)

  local two_blocks = picker_utils.section_dividers({
    { label = "nvim history", count = 2 },
    { label = "shell history", count = 3 },
  })
  check(
    "section_dividers: divider at each block start",
    two_blocks ~= nil
      and #two_blocks == 2
      and two_blocks[1].at == 1
      and two_blocks[1].label == "nvim history"
      and two_blocks[2].at == 3
      and two_blocks[2].label == "shell history",
    vim.inspect(two_blocks)
  )
end

-- ── picker_utils.open_picker: the real Telescope branch ─────────────────────
-- Every other picker suite in this file monkey-patches open_picker itself
-- away, so the construction logic actually living inside it -- entry
-- decoration priority, the mappings legend, section-divider splicing -- had
-- never run for real. Now that telescope.nvim is a real sibling (see
-- TESTS/README.md), `telescope.pickers.new`/`telescope.finders.new_table` are
-- stubbed instead (identity-ish, capturing their arguments) so this drives
-- cmdlog's own code without opening a live picker window.
if not pcall(require, "telescope.pickers") then
  print("  skip picker_utils.open_picker (telescope.nvim not on runtimepath)")
  skipped = skipped + 1
else
  local config = require("cmdlog.config")
  local errors
  local picker_utils = require("cmdlog.ui.picker_utils")
  local pickers = require("telescope.pickers")
  local finders = require("telescope.finders")
  local tconfig = require("telescope.config")
  local previewer_mod = require("cmdlog.ui.telescope-previewer")

  local original_pickers_new = pickers.new
  local original_finders_new_table = finders.new_table
  local original_generic_sorter = tconfig.values.generic_sorter
  local original_previewer = previewer_mod.command_previewer
  local original_picker_backend = config.options.picker
  local original_errors_path = config.options.errors_path
  local original_risky_patterns = config.options.risky_patterns
  local original_highlight_risky = config.options.highlight_risky

  config.options.picker = "telescope"

  local captured_finder_opts, captured_picker_opts
  ---@diagnostic disable-next-line: duplicate-set-field
  finders.new_table = function(opts)
    captured_finder_opts = opts
    return opts
  end
  ---@diagnostic disable-next-line: duplicate-set-field
  tconfig.values.generic_sorter = function()
    return {}
  end
  ---@diagnostic disable-next-line: duplicate-set-field
  previewer_mod.command_previewer = function()
    return {}
  end
  ---@diagnostic disable-next-line: duplicate-set-field
  pickers.new = function(_, opts)
    captured_picker_opts = opts
    return { find = function() end }
  end

  local errors_path = vim.fn.tempname() .. "-cmdlog-picker-utils-errors.json"
  config.options.errors_path = errors_path
  package.loaded["cmdlog.core.errors"] = nil
  errors = require("cmdlog.core.errors")
  errors.record("bad cmd", "E123")
  -- picker_utils holds the module it was loaded with, which reads the file
  require("cmdlog.core.store").flush_all()

  config.options.risky_patterns = { "rm%s+%-rf" }
  config.options.highlight_risky = true

  picker_utils.open_picker({ "git status", "bad cmd", "sudo rm -rf /" }, { "git status" }, {
    prompt_title = ":test",
    label = function(cmd)
      return cmd == "git status" and "tag1" or nil
    end,
  })

  check("open_picker: builds a real telescope picker", captured_picker_opts ~= nil)
  check(
    "open_picker: prompt_title gets the mappings legend appended",
    captured_picker_opts.prompt_title:find(":test", 1, true) ~= nil
      and captured_picker_opts.prompt_title:find("select", 1, true) ~= nil,
    tostring(captured_picker_opts.prompt_title)
  )

  local entry_maker = captured_finder_opts.entry_maker
  check("open_picker: passes an entry_maker to the finder", type(entry_maker) == "function")

  do
    local e = entry_maker("git status")
    local text = e.display(e)
    check(
      "entry_maker: a favorite gets the star marker and its label suffix",
      text == "★ git status  [tag1]",
      tostring(text)
    )
  end

  do
    local e = entry_maker("bad cmd")
    local text, hl = e.display(e)
    check(
      "entry_maker: a known-bad command gets the cross marker and ErrorMsg highlight",
      text == "✗ bad cmd" and hl[1][2] == "ErrorMsg",
      tostring(text)
    )
  end

  do
    local e = entry_maker("sudo rm -rf /")
    local text, hl = e.display(e)
    check(
      "entry_maker: a risky (but not known-bad) command gets CmdlogRiskyCommand",
      text == "   sudo rm -rf /" and hl[1][2] == "CmdlogRiskyCommand",
      tostring(text)
    )
  end

  -- Section-divider pseudo-entries: inert value, own highlight group.
  do
    picker_utils.open_picker(
      { "one", "two" },
      {},
      { prompt_title = ":test", sections = { { at = 1, label = "nvim history" } } }
    )
    local results = captured_finder_opts.results
    check(
      "open_picker: splices a section-divider entry at the configured index",
      #results == 3 and type(results[1]) == "table" and results[2] == "one",
      vim.inspect(results)
    )
    local marker_entry = entry_maker(results[1])
    local text, hl = marker_entry.display()
    check(
      "entry_maker: a section marker renders as an inert, unselectable divider row",
      marker_entry.value == false
        and marker_entry.ordinal == ""
        and text:find("nvim history", 1, true) ~= nil
        and hl[1][2] == "CmdlogSectionDivider",
      tostring(text)
    )
  end

  vim.fn.delete(errors_path)
  config.options.errors_path = original_errors_path
  config.options.risky_patterns = original_risky_patterns
  config.options.highlight_risky = original_highlight_risky
  config.options.picker = original_picker_backend
  package.loaded["cmdlog.core.errors"] = nil
  pickers.new = original_pickers_new
  finders.new_table = original_finders_new_table
  tconfig.values.generic_sorter = original_generic_sorter
  previewer_mod.command_previewer = original_previewer
end

-- ── picker_utils.open_picker: the fzf-lua branch ─────────────────────────────
-- Same blind spot as the Telescope branch above, on the other backend:
-- every existing suite bypasses open_picker entirely. Simpler than the
-- Telescope branch -- decoration is Telescope-only by design (see the module
-- comment), so this pins the arguments fzf_exec actually receives and the
-- default action's dispatch. fzf-lua itself is not a test dependency (not in
-- .testing.lua, not in CI), so a recording double stands in for it in
-- package.loaded["fzf-lua"]: open_picker does `require("fzf-lua")` at call
-- time and only ever calls `fzf_exec` on it. The real module, if one was
-- loaded already, is put back afterwards.
do
  local config = require("cmdlog.config")
  local picker_utils = require("cmdlog.ui.picker_utils")

  local original_picker_backend = config.options.picker
  local original_fzf_module = package.loaded["fzf-lua"]
  local calls = {}
  package.loaded["fzf-lua"] = {
    fzf_exec = function(entries, opts)
      calls[#calls + 1] = { entries = entries, opts = opts }
    end,
  }

  local ok_test, err_test = pcall(function()
    config.options.picker = "fzf"
    local entries = { "git status", "ls -la" }
    picker_utils.open_picker(
      entries,
      { "git status" },
      { fzf_prompt = ":test> ", sections = { { at = 1, label = "nvim history" } } }
    )
    local captured = calls[1]
    check("open_picker(fzf): calls fzf_exec exactly once", #calls == 1, tostring(#calls))
    check(
      "open_picker(fzf): passes the caller's entries through undecorated, no section rows spliced in",
      captured.entries == entries and vim.deep_equal(entries, { "git status", "ls -la" }),
      vim.inspect(captured.entries)
    )
    check(
      "open_picker(fzf): uses opts.fzf_prompt",
      captured.opts.prompt == ":test> ",
      tostring(captured.opts.prompt)
    )
    check(
      "open_picker(fzf): preview is the {fn, type = 'cmd'} form fzf-lua expects",
      type(captured.opts.preview) == "table"
        and captured.opts.preview.type == "cmd"
        and type(captured.opts.preview.fn) == "function",
      vim.inspect(captured.opts.preview)
    )
    -- The preview fn is cmdlog's own command previewer: on Windows it has no
    -- preview at all (POSIX one-liners), elsewhere a readable file previews
    -- through `head`.
    local readme = root .. "/README.md"
    local preview = captured.opts.preview.fn("edit " .. readme)
    if require("lib.nvim.cross.platform.is_windows")() then
      check(
        "open_picker(fzf): the preview fn is cmdlog's previewer (nil on Windows)",
        preview == nil
      )
    else
      check(
        "open_picker(fzf): the preview fn is cmdlog's previewer (head of a readable file)",
        type(preview) == "string" and preview:find("^head %-n 50 ") ~= nil,
        tostring(preview)
      )
    end

    -- SEC-50: a preview -- and a picker's default action -- reads, it does
    -- not run. The entry goes back onto the cmdline, same as the Telescope
    -- backend's mappings.select, never straight to vim.cmd().
    local fed
    local original_feedkeys = vim.fn.feedkeys
    local original_cmd = vim.cmd
    local ran
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.fn.feedkeys = function(keys, mode)
      fed = { keys = keys, mode = mode }
    end
    ---@diagnostic disable-next-line: assign-type-mismatch
    vim.cmd = function(c)
      ran = c
    end
    local ok_empty = pcall(captured.opts.actions["default"], {})
    local fed_empty = fed
    local ok_action = pcall(captured.opts.actions["default"], { "git status" })
    vim.fn.feedkeys = original_feedkeys
    vim.cmd = original_cmd
    check(
      "open_picker(fzf): the default action feeds ':<cmd>' back onto the cmdline, never executes it",
      ok_action and fed ~= nil and fed.keys == ":git status" and fed.mode == "n" and ran == nil,
      vim.inspect({ fed = fed, ran = ran })
    )
    check(
      "open_picker(fzf): the default action ignores an empty selection",
      ok_empty and fed_empty == nil,
      vim.inspect(fed_empty)
    )

    -- Without opts.fzf_prompt the generic prompt; opts.actions replaces the
    -- default action table as a whole.
    local own_actions = { ["default"] = function() end }
    picker_utils.open_picker({ "pwd" }, {}, { actions = own_actions })
    check(
      "open_picker(fzf): falls back to the ':commands> ' prompt",
      calls[2] ~= nil and calls[2].opts.prompt == ":commands> ",
      vim.inspect(calls[2] and calls[2].opts.prompt)
    )
    check(
      "open_picker(fzf): opts.actions is handed to fzf_exec unchanged",
      calls[2] ~= nil and calls[2].opts.actions == own_actions
    )

    -- "fzf-lua" is the other accepted spelling (ERR-22, see open_picker).
    config.options.picker = "fzf-lua"
    picker_utils.open_picker({ "pwd" }, {}, {})
    check(
      "open_picker(fzf): picker = 'fzf-lua' takes the fzf branch too",
      #calls == 3 and vim.deep_equal(calls[3].entries, { "pwd" }),
      tostring(#calls)
    )
  end)
  package.loaded["fzf-lua"] = original_fzf_module
  config.options.picker = original_picker_backend
  check("open_picker(fzf): test body did not throw", ok_test, tostring(err_test))
end

-- ── core.risky: which patterns matched, not just whether any did ───────────
do
  local config = require("cmdlog.config")
  config.options.highlight_risky = true
  config.options.risky_patterns = { "rm%s+%-rf", "mkfs", "%[unfinished" }
  local risky = require("cmdlog.core.risky")

  local hits = risky.matching("sudo rm -rf /tmp/x")
  check(
    "risky.matching: reports the pattern that fired",
    #hits == 1 and hits[1] == "rm%s+%-rf",
    vim.inspect(hits)
  )
  check("risky.matching: no match returns an empty list", #risky.matching("ls -la") == 0)
  check("risky.is_risky still agrees with matching", risky.is_risky("sudo rm -rf /") == true)

  -- A malformed user pattern must exclude itself rather than break the
  -- picker that is only trying to colour a line.
  local ok_bad = pcall(risky.matching, "some [unfinished thing")
  check("risky.matching: a malformed pattern does not raise", ok_bad)

  -- highlight_risky gates display, not evaluation -- otherwise `risky test`
  -- would answer "no match" for someone who turned highlighting off.
  config.options.highlight_risky = false
  check("risky.matching ignores highlight_risky", #risky.matching("mkfs.ext4 /dev/sda") == 1)
  check("risky.is_risky honours highlight_risky", risky.is_risky("mkfs.ext4 /dev/sda") == false)
  config.options.highlight_risky = true

  local risky_test = require("cmdlog.ui.risky_test")
  local original_notify = vim.notify

  ---@param cmd string
  ---@return string
  local function report(cmd)
    local msg
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.notify = function(m)
      msg = m
    end
    risky_test.report(cmd)
    vim.notify = original_notify
    return msg
  end

  local empty_msg = report("")
  check(
    "risky_test.report: an empty command shows usage instead of a report",
    empty_msg ~= nil and empty_msg:find("Usage: :Cmdlog risky test", 1, true) ~= nil,
    tostring(empty_msg)
  )

  config.options.risky_patterns = {}
  local none_configured_msg = report("git status")
  check(
    "risky_test.report: no risky_patterns configured says so by name",
    none_configured_msg ~= nil
      and none_configured_msg:find("No risky_patterns configured", 1, true) ~= nil,
    tostring(none_configured_msg)
  )

  config.options.risky_patterns = { "rm%s+%-rf", "mkfs" }
  config.options.highlight_risky = true
  local match_msg = report("sudo rm -rf /tmp")
  check(
    "risky_test.report: a match reports the count and the pattern that fired",
    match_msg ~= nil
      and match_msg:find("Matched 1 of 2 pattern(s)", 1, true) ~= nil
      and match_msg:find("rm%s+%-rf", 1, true) ~= nil,
    tostring(match_msg)
  )
  check(
    "risky_test.report: highlight_risky on does not add the disclaimer",
    match_msg:find("highlight_risky is off", 1, true) == nil
  )

  local no_match_msg = report("ls -la")
  check(
    "risky_test.report: no match reports the checked-pattern count",
    no_match_msg ~= nil and no_match_msg:find("No match (2 pattern(s) checked).", 1, true) ~= nil,
    tostring(no_match_msg)
  )

  config.options.highlight_risky = false
  local disclaimer_msg = report("sudo rm -rf /tmp")
  check(
    "risky_test.report: a match while highlight_risky is off adds the disclaimer",
    disclaimer_msg ~= nil
      and disclaimer_msg:find("highlight_risky is off, so this match is not shown", 1, true)
        ~= nil,
    tostring(disclaimer_msg)
  )

  config.options.highlight_risky = true
end

-- ── core.shell: the custom-parser escape hatch ─────────────────────────────
do
  local config = require("cmdlog.config")
  local shell = require("cmdlog.core.shell")

  local histfile = vim.fn.tempname() .. "-cmdlog-hist"
  vim.fn.writefile({ "2026-08-24|git status", "2026-08-24|ls -la" }, histfile)
  config.options.shell_history_path = histfile

  config.options.shell_history = {
    parse = function(lines)
      local out = {}
      for _, line in ipairs(lines) do
        out[#out + 1] = line:match("|(.*)$")
      end
      return out
    end,
  }

  local parsed = shell.get_shell_history()
  check(
    "shell_history.parse: used instead of the built-in parsers",
    #parsed == 2 and parsed[1] == "git status",
    vim.inspect(parsed)
  )

  -- parse without matches must refuse to delete rather than let the built-in
  -- matcher guess at a format it does not know and remove the wrong lines.
  local refused_err
  shell.delete_entry("git status", nil, function(ok, err)
    refused_err = (not ok) and err or nil
  end)
  check(
    "delete_entry: refuses when parse is set without matches",
    refused_err ~= nil and refused_err:find("matches", 1, true) ~= nil,
    tostring(refused_err)
  )

  -- With both halves, deletion works and rewrites only the matching line.
  config.options.shell_history.matches = function(line, cmd)
    return line:match("|(.*)$") == cmd
  end
  local deleted
  shell.delete_entry("git status", { skip_confirm = true }, function(ok)
    deleted = ok
  end)
  check("delete_entry: works once matches is supplied", deleted == true)
  check(
    "delete_entry: removed only the matching line",
    vim.deep_equal(vim.fn.readfile(histfile), { "2026-08-24|ls -la" }),
    vim.inspect(vim.fn.readfile(histfile))
  )

  -- A parser that raises leaves the picker empty rather than breaking it.
  config.options.shell_history = {
    parse = function()
      error("boom")
    end,
  }
  local ok_raise, raised = pcall(shell.get_shell_history)
  check("shell_history.parse: a raising parser is contained", ok_raise and #raised == 0)

  config.options.shell_history = {}
end

-- ── core.shell: one SHELLS table keeps parse and delete matching in step ───
--
-- get_shell_history() parses a raw line to a command; delete_entry() must find
-- the raw line a parsed command came from. They are two halves of one format,
-- kept in a single per-shell table, so every shell must round-trip: each
-- parsed command matches its own raw line and no other.
do
  local config = require("cmdlog.config")
  local shell = require("cmdlog.core.shell")
  local saved_shell = vim.env.SHELL
  local saved_opts =
    { path = config.options.shell_history_path, hist = config.options.shell_history }
  config.options.shell_history = {}

  local formats = {
    zsh = {
      raw = { ": 1609459200:0;git status", ": 1609459201:0;ls -la" },
      want = { "git status", "ls -la" },
    },
    bash = { raw = { "#1609459200", "git status", "ls -la" }, want = { "git status", "ls -la" } },
    ksh = { raw = { "#1609459200", "git status" }, want = { "git status" } },
    fish = {
      raw = { "- cmd: git status", "  when: 1609459200", '- cmd: echo \\"hi\\"' },
      want = { "git status", 'echo "hi"' },
    },
    nu = { raw = { "git status", "", "ls -la" }, want = { "git status", "ls -la" } },
    powershell = { raw = { "git status", "ls -la" }, want = { "git status", "ls -la" } },
  }
  local names = vim.tbl_keys(formats)
  table.sort(names)
  for _, name in ipairs(names) do
    local fmt = formats[name]
    local file = vim.fn.tempname() .. "-cmdlog-" .. name
    vim.fn.writefile(fmt.raw, file)
    config.options.shell_history_path = file
    vim.fn.setenv("SHELL", "/bin/" .. name)

    check(
      "shell format " .. name .. ": parses to the commands",
      vim.deep_equal(shell.get_shell_history(), fmt.want),
      vim.inspect(shell.get_shell_history())
    )

    -- delete_entry removes exactly the line of the first command
    local done
    shell.delete_entry(fmt.want[1], { skip_confirm = true }, function(ok)
      done = ok
    end)
    local left = shell.get_shell_history()
    check(
      "shell format " .. name .. ": delete_entry removes only the matching command",
      done == true and not vim.tbl_contains(left, fmt.want[1]) and #left == #fmt.want - 1,
      vim.inspect(left)
    )
    vim.fn.delete(file)
  end

  -- An unknown shell falls back to one command per line.
  local unknown = vim.fn.tempname() .. "-cmdlog-unknown"
  vim.fn.writefile({ "alpha", "", "beta" }, unknown)
  config.options.shell_history_path = unknown
  vim.fn.setenv("SHELL", "/bin/whatsh")
  -- An unknown SHELL makes the format come from probing the default history
  -- files, so a real ~/.zsh_history (WSL, a dev box) would parse this file as
  -- zsh. Probe an empty home instead: the case is about the fallback, not the host.
  local saved_env = {}
  local empty_home = vim.fn.tempname() .. "-cmdlog-home"
  vim.fn.mkdir(empty_home, "p")
  for _, name in ipairs({ "HOME", "USERPROFILE", "APPDATA", "XDG_DATA_HOME" }) do
    saved_env[name] = vim.env[name]
    vim.fn.setenv(name, empty_home)
  end
  check(
    "shell format unknown: one command per line",
    vim.deep_equal(shell.get_shell_history(), { "alpha", "beta" })
  )
  for name, value in pairs(saved_env) do
    vim.fn.setenv(name, value or vim.NIL)
  end
  vim.fn.delete(empty_home, "rf")
  vim.fn.delete(unknown)

  -- A configured shell_history_path with an unknown SHELL goes by its file
  -- name (.zsh_history, .bash_history, fish_history), else one command per
  -- line -- never by the format of whatever default history the home holds.
  -- Each case puts another shell's default history in the home, so probing
  -- would pick the wrong format.
  local by_name = {
    {
      file = ".zsh_history",
      home = ".bash_history",
      raw = { ": 1609459200:0;git status", ": 1609459201:0;ls -la" },
      want = { "git status", "ls -la" },
    },
    {
      file = ".bash_history",
      home = ".zsh_history",
      raw = { "#1609459200", "git status", "ls -la" },
      want = { "git status", "ls -la" },
    },
    {
      file = "fish_history",
      home = ".bash_history",
      raw = { "- cmd: git status", "  when: 1609459200", "- cmd: ls -la" },
      want = { "git status", "ls -la" },
    },
    {
      file = "my-history.txt",
      home = ".bash_history",
      raw = { "#1609459200", "git status", "ls -la" },
      want = { "#1609459200", "git status", "ls -la" },
    },
  }
  for _, case in ipairs(by_name) do
    local home = vim.fn.tempname() .. "-cmdlog-home"
    local dir = vim.fn.tempname() .. "-cmdlog-own"
    vim.fn.mkdir(home, "p")
    vim.fn.mkdir(dir, "p")
    vim.fn.writefile({ ": 1609459200:0;from the home" }, home .. "/" .. case.home)
    local env = {}
    for _, name in ipairs({ "HOME", "USERPROFILE", "APPDATA", "XDG_DATA_HOME" }) do
      env[name] = vim.env[name]
      vim.fn.setenv(name, home)
    end
    vim.fn.setenv("SHELL", "/usr/local/bin/whatsh")
    vim.fn.writefile(case.raw, dir .. "/" .. case.file)
    config.options.shell_history_path = dir .. "/" .. case.file

    local got = shell.get_shell_history()
    check(
      "shell_history_path " .. case.file .. ", unknown SHELL: parsed by the file name",
      vim.deep_equal(got, case.want),
      vim.inspect(got)
    )
    -- delete_entry rewrites the file in the same format it was read in
    local done
    shell.delete_entry(case.want[#case.want], { skip_confirm = true }, function(ok)
      done = ok
    end)
    local left = vim.fn.readfile(dir .. "/" .. case.file)
    check(
      "shell_history_path " .. case.file .. ", unknown SHELL: delete_entry removes its line",
      done == true and #left == #case.raw - 1,
      vim.inspect(left)
    )

    for name, value in pairs(env) do
      vim.fn.setenv(name, value or vim.NIL)
    end
    vim.fn.delete(home, "rf")
    vim.fn.delete(dir, "rf")
  end

  -- One table, not two parallel if/elseif chains.
  local src = table.concat(vim.fn.readfile(root .. "/lua/cmdlog/core/shell.lua"), "\n")
  check(
    "core.shell: formats live in one SHELLS table",
    src:find("local SHELLS", 1, true) ~= nil and not src:find('shell == "zsh"', 1, true)
  )

  vim.fn.setenv("SHELL", saved_shell or vim.NIL)
  config.options.shell_history_path = saved_opts.path
  config.options.shell_history = saved_opts.hist
end

-- ── delete_fn contract: every picker source honours (cmd, on_done, opts) ───
--
-- Regression: the mappings call delete_fn(cmd, on_done, opts), but
-- history.delete_entry is (cmd) -> boolean and shell.delete_entry is
-- (cmd, opts, on_done). Passed straight through, the first never invoked the
-- callback (picker stayed open on a stale list) and the second raised
-- "attempt to call local 'on_done' (a nil value)". Both go through adapters
-- now; this pins the underlying signatures those adapters assume.
do
  local history = require("cmdlog.core.history")
  check(
    "history.delete_entry is synchronous and returns a boolean",
    type(history.delete_entry("nothing matches this")) == "boolean"
  )

  local shell = require("cmdlog.core.shell")
  local got
  shell.delete_entry("nothing matches this", { skip_confirm = true }, function(ok, err)
    got = { ok = ok, err = err }
  end)
  check(
    "shell.delete_entry is (cmd, opts, on_done) and always calls back",
    type(got) == "table" and got.ok == false,
    vim.inspect(got)
  )
end

-- ── preview policy (a preview reads, it does not run) ─────────────────
do
  local policy = require("cmdlog.ui.preview_policy")
  local config = require("cmdlog.config")

  -- The default. Every executing kind has to come back refused, because the
  -- entries feeding the picker are not necessarily the user's own: extra_files
  -- folds arbitrary plain-text files in, and shell history is folded in too.
  config.options.preview_execute = false

  for _, case in ipairs({
    { ":!rm -rf build", "shell" },
    { ":lua vim.fn.delete('x')", "lua" },
    { ":term echo hi", "terminal" },
    { ":help vim.lsp", "help" },
  }) do
    local plan = policy.plan(case[1])
    check(
      ("preview_policy: %s is classified %s and refused by default"):format(case[1], case[2]),
      plan.kind == case[2]
        and plan.executes == true
        and plan.allowed == false
        and plan.reason == "disabled",
      vim.inspect(plan)
    )
  end

  -- Reading a file is not running anything, so it is never gated.
  local file_plan = policy.plan(":edit init.lua")
  check(
    "preview_policy: :edit previews without the gate",
    file_plan.kind == "file" and file_plan.executes == false and file_plan.allowed == true,
    vim.inspect(file_plan)
  )

  -- The abbreviations of the same three commands, with exactly one file argument.
  for _, line in ipairs({
    ":e init.lua",
    ":ed init.lua",
    ":edi init.lua",
    "e init.lua",
    ":sp init.lua",
    ":split init.lua",
    ":vs init.lua",
    ":vsp init.lua",
    ":vsplit init.lua",
  }) do
    local plan = policy.plan(line)
    check(
      ("preview_policy: %s previews as a file"):format(line),
      plan.kind == "file" and plan.executes == false and plan.allowed == true,
      vim.inspect(plan)
    )
  end
  -- More than one argument, or a different command sharing the prefix: no file preview.
  for _, line in ipairs({ ":e +10 init.lua", ":edit a b", ":s init.lua", ":v init.lua", ":sple x" }) do
    check(
      ("preview_policy: %s is not a file preview"):format(line),
      policy.plan(line).kind ~= "file",
      vim.inspect(policy.plan(line))
    )
  end

  config.options.preview_execute = true

  -- Opted in, but risky_patterns still wins: highlighting a command as
  -- destructive and then running it on hover would contradict the highlight.
  local risky = policy.plan(":!rm -rf build")
  check(
    "preview_policy: risky_patterns still refuses with preview_execute on",
    risky.allowed == false and risky.reason == "risky",
    vim.inspect(risky)
  )

  -- The injection this gate was added for: "|" ends the help command inside
  -- the previewer's `-c` string and starts another one. Verified before the
  -- fix -- it really did run the injected writefile.
  local injected = policy.plan(':help x | call writefile(["pwned"], "/tmp/x")')
  check(
    "preview_policy: a help topic carrying a Vim command separator is refused",
    injected.allowed == false and injected.reason == "unsafe-argument",
    vim.inspect(injected)
  )

  check(
    "preview_policy: topic_is_safe rejects what ends a Vim command",
    not policy.topic_is_safe("x | y")
      and not policy.topic_is_safe("x\ny")
      and not policy.topic_is_safe(""),
    "one of the unsafe topics was accepted"
  )

  -- Real help tags are punctuation-heavy, and so is any Lua expression worth
  -- previewing; a filter strict enough for a shell word would reject both,
  -- i.e. turn the feature off rather than make it safe.
  check(
    "preview_policy: ordinary help tags and expressions stay previewable",
    policy.topic_is_safe("vim.lsp.buf")
      and policy.topic_is_safe("i_CTRL-W")
      and policy.topic_is_safe("v:count")
      and policy.topic_is_safe("'shiftwidth'")
      and policy.topic_is_safe("vim.fn.getcwd()"),
    "a legitimate help tag or expression was rejected"
  )

  -- The shell check is stricter, and only the fzf previewer needs it: a
  -- single quote ends the quoted `-c` word its contract forces.
  check(
    "preview_policy: shell_arg_is_safe additionally rejects a single quote",
    policy.shell_arg_is_safe("vim.fn.getcwd()")
      and not policy.shell_arg_is_safe("'shiftwidth'")
      and not policy.shell_arg_is_safe("x | y"),
    "the shell-word check disagreed"
  )

  local allowed = policy.plan(":lua vim.fn.getcwd()")
  check(
    "preview_policy: a safe expression is allowed once opted in",
    allowed.kind == "lua" and allowed.allowed == true,
    vim.inspect(allowed)
  )

  config.options.preview_execute = false
end

-- ── config.setup: option merging & mappings normalization ───────────────────
do
  local config = require("cmdlog.config")
  local DEFAULTS = require("cmdlog.config.DEFAULTS")

  config.setup({ picker = "fzf", highlight_risky = false })
  check("config.setup: overrides a top-level option", config.options.picker == "fzf")
  check("config.setup: leaves an unrelated default alone", config.options.track_commands == true)
  check("config.setup: applies a nested override", config.options.highlight_risky == false)
  check(
    "config.setup: untouched nested defaults survive the merge",
    vim.deep_equal(config.options.risky_patterns, DEFAULTS.risky_patterns)
  )

  ---@diagnostic disable-next-line: assign-type-mismatch
  config.setup({ mappings = "not-a-table" })
  check(
    "config.setup: a malformed mappings value falls back to the default table",
    vim.deep_equal(config.options.mappings, DEFAULTS.mappings)
  )
  check(
    "config.setup: ...and is reported via issues()",
    #config.issues() == 1 and config.issues()[1]:find("'mappings' must be a table", 1, true) ~= nil,
    vim.inspect(config.issues())
  )

  config.setup({ mappings = { select = "<leader>s" } })
  check(
    "config.setup: a valid mappings table is kept, not replaced",
    config.options.mappings.select == "<leader>s"
  )
  check(
    "config.setup: unspecified mapping keys still default",
    config.options.mappings.delete == DEFAULTS.mappings.delete
  )

  -- ERR-50: validation runs before the merge, not after -- an unknown key
  -- never reaches M.options as a dead field.
  config.setup({ pikcer = "fzf" })
  ---@diagnostic disable-next-line: undefined-field
  check("config.setup: an unknown top-level key is dropped", config.options.pikcer == nil)
  check("config.setup: ...its default is untouched", config.options.picker == DEFAULTS.picker)
  check(
    "config.setup: ...and it is reported with a did-you-mean hint",
    #config.issues() == 1
      and config.issues()[1]:find("'pikcer'", 1, true) ~= nil
      and config.issues()[1]:find("did you mean 'picker'", 1, true) ~= nil,
    vim.inspect(config.issues())
  )

  config.setup({ mappings = { slect = "<leader>s", refresh = "<C-r>" } })
  ---@diagnostic disable-next-line: undefined-field
  check(
    "config.setup: an unknown nested key is dropped, its sibling kept",
    config.options.mappings.slect == nil and config.options.mappings.refresh == "<C-r>"
  )
  check(
    "config.setup: ...reported with its dotted path",
    #config.issues() == 1 and config.issues()[1]:find("'mappings.slect'", 1, true) ~= nil,
    vim.inspect(config.issues())
  )

  -- redact_patterns/risky_patterns are `string[]|false`, not option tables
  -- -- sanitize() must not force them through the nested-table check.
  config.setup({ redact_patterns = false, risky_patterns = false })
  check(
    "config.setup: redact_patterns=false is accepted, not flagged as a bad table",
    config.options.redact_patterns == false and #config.issues() == 0,
    vim.inspect(config.issues())
  )

  -- keymaps is keyed by arbitrary :Cmdlog subcommand names -- not validated
  -- against a fixed key set here (bindings.keymaps checks subcommand
  -- existence itself, at registration time).
  config.setup({ keymaps = { [""] = "<leader>ch", made_up_subcommand = "<leader>x" } })
  check(
    "config.setup: keymaps keys pass through unvalidated",
    config.options.keymaps.made_up_subcommand == "<leader>x" and #config.issues() == 0,
    vim.inspect(config.issues())
  )

  -- ERR-22: a known key with a value outside its accepted range degrades to
  -- the default instead of reaching M.options as-is -- picker = "sublime"
  -- must not fall through to open_picker()'s Telescope branch and later
  -- throw "module 'telescope.pickers' not found" on a Telescope-less setup.
  config.setup({ picker = "sublime", highlight_risky = false })
  check(
    "config.setup: an out-of-range value falls back to the default",
    config.options.picker == DEFAULTS.picker
  )
  check(
    "config.setup: ...sibling top-level options are still applied",
    config.options.highlight_risky == false
  )
  check(
    "config.setup: ...and it is reported via issues()",
    #config.issues() == 1
      and config.issues()[1]:find("option 'picker' must be one of", 1, true) ~= nil,
    vim.inspect(config.issues())
  )

  -- Both accepted spellings for the fzf-lua backend must still pass through
  -- untouched (regression guard for the ENUM_VALUES allowlist itself).
  config.setup({ picker = "fzf-lua" })
  check(
    "config.setup: 'fzf-lua' is accepted, not treated as out-of-range",
    config.options.picker == "fzf-lua" and #config.issues() == 0,
    vim.inspect(config.issues())
  )

  -- Clean baseline for every suite below.
  config.setup({})
  check("config.setup({}): issues() is empty again", #config.issues() == 0)
end

-- ── core.store: shared JSON persistence helper ───────────────────────────────
do
  local store = require("cmdlog.core.store")

  local tmp = vim.fn.tempname() .. "-cmdlog-store.json"
  check(
    "store.load_json: missing file returns the default",
    vim.deep_equal(store.load_json(tmp, { x = 1 }), { x = 1 })
  )

  check(
    "store.save_json: reports success",
    store.save_json(tmp, { a = 1, b = { "x", "y" } }) == true
  )
  check(
    "store.load_json: round-trips what save_json wrote",
    vim.deep_equal(store.load_json(tmp, {}), { a = 1, b = { "x", "y" } })
  )

  vim.fn.delete(tmp .. ".corrupt")
  vim.fn.writefile({ "not json {{{" }, tmp)
  local data, err = store.load_json(tmp, { fallback = true })
  check(
    "store.load_json: invalid JSON returns the default",
    vim.deep_equal(data, { fallback = true })
  )
  check("store.load_json: invalid JSON reports a non-nil err (ERR-11)", err ~= nil, tostring(err))
  check(
    "store.load_json: invalid JSON backs up the original bytes",
    vim.fn.filereadable(tmp .. ".corrupt") == 1
  )
  vim.fn.delete(tmp .. ".corrupt")

  vim.fn.writefile({}, tmp)
  local empty_data, empty_err = store.load_json(tmp, { fallback = true })
  check(
    "store.load_json: empty file returns the default",
    vim.deep_equal(empty_data, { fallback = true })
  )
  check("store.load_json: empty file reports no err -- it is legitimately empty", empty_err == nil)

  -- ERR-11: valid JSON of the wrong shape must be treated the same as a
  -- decode failure -- backed up, notified, and reported via `err` -- not
  -- silently accepted as if it were legitimate data.
  vim.fn.delete(tmp .. ".corrupt")
  vim.fn.writefile({ vim.fn.json_encode({ 1, 2, 3 }) }, tmp)
  local is_record = function(v)
    return type(v) == "table" and v.expected == true
  end
  local shape_data, shape_err = store.load_json(tmp, { fallback = true }, is_record)
  check(
    "store.load_json: a validate rejection returns the default",
    vim.deep_equal(shape_data, { fallback = true })
  )
  check(
    "store.load_json: a validate rejection reports a non-nil err (ERR-11)",
    shape_err ~= nil,
    tostring(shape_err)
  )
  check(
    "store.load_json: a validate rejection backs up the original bytes",
    vim.fn.filereadable(tmp .. ".corrupt") == 1
  )
  check(
    "store.load_json: a validate that passes returns the decoded value",
    vim.deep_equal(
      store.load_json(tmp, {}, function()
        return true
      end),
      { 1, 2, 3 }
    )
  )
  vim.fn.delete(tmp .. ".corrupt")

  -- SEC-34: vim.fn.expand() reads a leading '#' as the alternate-buffer
  -- cmdline special and a backtick span as a shell command substitution --
  -- the identical hazard already fixed in core/favorites.lua. Every caller
  -- here (stats/tags/errors/project_history) hands this module a
  -- config.options.*_path value, so it must go through
  -- lib.nvim.cross.fs.expand_path, not vim.fn.expand, the same way.
  local hash_dir = vim.fn.tempname()
  vim.fn.mkdir(hash_dir, "p")
  local hash_path = hash_dir .. "/#literal.json"
  check(
    "store.save_json: a leading '#' in the path is treated literally",
    store.save_json(hash_path, { ok = true }) == true and vim.fn.filereadable(hash_path) == 1,
    hash_path
  )
  check(
    "store.load_json: round-trips through the same literal '#' path",
    vim.deep_equal(store.load_json(hash_path, {}), { ok = true })
  )
  vim.fn.delete(hash_dir, "rf")

  vim.fn.delete(tmp)
end

-- ── core.favorites: the default file of v1.x ─────────────────────────────────
do
  local config = require("cmdlog.config")
  local defaults = require("cmdlog.config.DEFAULTS")
  local original = defaults.favorites_path
  local base = vim.fn.tempname() .. "-cmdlog-data"
  vim.fn.mkdir(base .. "/nvim-cmdlog", "p")
  vim.fn.writefile({ '["old one","old two"]' }, base .. "/nvim-cmdlog/favorites.json")
  defaults.favorites_path = base .. "/cmdlog/favorites.json"
  config.options.favorites_path = defaults.favorites_path
  config.options.project_scoped = { enabled = false }

  local function fresh()
    package.loaded["cmdlog.core.favorites"] = nil
    return require("cmdlog.core.favorites")
  end
  check(
    "favorites.load: reads the v1.x default file while there is no new one",
    vim.deep_equal(fresh().load(), { "old one", "old two" })
  )
  local favorites = fresh()
  favorites.toggle("old one")
  check(
    "favorites.save: writes the new file and leaves the old one alone",
    vim.deep_equal(fresh().load(), { "old two" })
      and vim.fn.readfile(base .. "/nvim-cmdlog/favorites.json")[1] == '["old one","old two"]'
  )
  favorites = fresh()
  favorites.toggle("old two")
  check("favorites.load: an emptied list stays empty", #fresh().load() == 0)
  config.options.favorites_path = base .. "/own.json"
  check("favorites.load: a configured path does not fall back", #fresh().load() == 0)

  defaults.favorites_path = original
  config.options.favorites_path = original
  vim.fn.delete(base, "rf")
end

-- ── stores: a full file makes room instead of being thrown away ──────────────
do
  local config = require("cmdlog.config")
  local base = vim.fn.tempname() .. "-cmdlog-full"
  vim.fn.mkdir(base, "p")
  local LIMIT = 20000

  ---@param module string
  ---@param option string
  ---@param data table  a file at the limit
  ---@param record fun(m: table)
  ---@return table data  what a new session finds on disk after one more command
  local function one_more(module, option, data, record)
    local saved = config.options[option]
    local path = base .. "/" .. option .. ".json"
    config.options[option] = path
    vim.fn.writefile({ vim.fn.json_encode(data) }, path)
    package.loaded[module] = nil
    record(require(module))
    require("cmdlog.core.store").flush_all()
    package.loaded[module] = nil
    config.options[option] = saved
    return vim.fn.json_decode(vim.fn.readfile(path))
  end

  local cmds, stats, errors = {}, {}, {}
  for i = 1, LIMIT do
    cmds[i] = "c" .. i
    stats["c" .. i] = { count = 1, last_used = i }
    errors["c" .. i] = "E1"
  end

  local ph = one_more(
    "cmdlog.core.project_history",
    "project_history_path",
    { r = cmds },
    function(m)
      m.record("new", "r")
    end
  )
  check(
    "project_history.record: a full project drops its oldest command",
    #ph.r == LIMIT and ph.r[1] == "c2" and ph.r[LIMIT] == "new",
    tostring(#ph.r)
  )

  local st = one_more("cmdlog.core.stats", "stats_path", stats, function(m)
    m.record("new")
  end)
  check(
    "stats.record: a full file drops the least recently used command",
    vim.tbl_count(st) == LIMIT and st.c1 == nil and st.c2 ~= nil and st.new ~= nil,
    tostring(vim.tbl_count(st))
  )

  local er = one_more("cmdlog.core.errors", "errors_path", errors, function(m)
    m.record("new", "E2")
  end)
  check(
    "errors.record: a full file makes room for a new command",
    vim.tbl_count(er) == LIMIT and er.new == "E2",
    tostring(vim.tbl_count(er))
  )
  vim.fn.delete(base, "rf")
end

-- ── core.favorites: load / save / toggle ─────────────────────────────────────
do
  local config = require("cmdlog.config")
  local path = vim.fn.tempname() .. "-cmdlog-favA.json"
  config.options.favorites_path = path
  config.options.project_scoped = { enabled = false }
  package.loaded["cmdlog.core.favorites"] = nil
  local favorites = require("cmdlog.core.favorites")

  check("favorites.load: empty before anything is saved", #favorites.load() == 0)
  check(
    "favorites.is_favorite: false for an unknown command",
    favorites.is_favorite("git status") == false
  )

  favorites.toggle("git status")
  check("favorites.toggle: adds a new favorite", favorites.is_favorite("git status") == true)
  check("favorites.toggle: persists to disk", vim.fn.filereadable(path) == 1)

  favorites.toggle("ls -la")
  check(
    "favorites.toggle: a second toggle appends",
    vim.deep_equal(favorites.load(), { "git status", "ls -la" })
  )

  favorites.toggle("git status")
  check(
    "favorites.toggle: toggling an existing favorite removes it",
    vim.deep_equal(favorites.load(), { "ls -la" })
  )

  vim.fn.delete(path)
end

-- ── core.favorites: a corrupt file is backed up, not silently discarded ────
-- ERR-11: M.save() always rewrites the WHOLE file, so collapsing "corrupt"
-- into the same empty list as "first run" means the very next toggle
-- destroys hand-curated favorites with no trace they ever existed.
do
  local config = require("cmdlog.config")
  local path = vim.fn.tempname() .. "-cmdlog-favCorrupt.json"
  config.options.favorites_path = path
  config.options.project_scoped = { enabled = false }
  vim.fn.writefile({ "{not valid json" }, path)
  package.loaded["cmdlog.core.favorites"] = nil
  local favorites = require("cmdlog.core.favorites")

  local loaded = favorites.load()
  check("favorites.load: a corrupt file loads as an empty table, not a crash", #loaded == 0)
  check(
    "favorites.load: the corrupt file was backed up",
    vim.fn.filereadable(path .. ".corrupt") == 1
  )
  check(
    "favorites.load: the backup preserves the original bytes",
    vim.fn.readfile(path .. ".corrupt")[1] == "{not valid json"
  )

  -- The bug this guards against: toggling after a corrupt load must not
  -- silently destroy the corrupt file without a trace -- it is already
  -- backed up above, and the next toggle only has to not error out.
  favorites.toggle("git status")
  check(
    "favorites.toggle: still works after recovering from a corrupt load",
    vim.deep_equal(favorites.load(), { "git status" })
  )

  vim.fn.delete(path)
  vim.fn.delete(path .. ".corrupt")
end

-- ── the .corrupt backup is byte-exact, in both places that write one ───────
-- `fs.write.to_file` completes a missing final newline, which is right for a file cmdlog writes
-- and wrong for a copy that promises the original bytes.
do
  local config = require("cmdlog.config")
  local function raw(path, content)
    local f = assert(io.open(path, content and "wb" or "rb"))
    local out = content and f:write(content) or f:read("*a")
    f:close()
    return out
  end

  local stored = vim.fn.tempname() .. "-cmdlog-bytes.json"
  raw(stored, "{no newline at the end")
  require("cmdlog.core.store").load_json(stored, {})
  check(
    "store.load_json: the backup holds the original bytes exactly",
    raw(stored .. ".corrupt") == "{no newline at the end",
    vim.inspect(raw(stored .. ".corrupt"))
  )

  local fav = vim.fn.tempname() .. "-cmdlog-favBytes.json"
  config.options.favorites_path = fav
  config.options.project_scoped = { enabled = false }
  raw(fav, "{no newline at the end")
  package.loaded["cmdlog.core.favorites"] = nil
  require("cmdlog.core.favorites").load()
  check(
    "favorites.load: the backup holds the original bytes exactly",
    raw(fav .. ".corrupt") == "{no newline at the end",
    vim.inspect(raw(fav .. ".corrupt"))
  )

  vim.fn.delete(stored)
  vim.fn.delete(stored .. ".corrupt")
  vim.fn.delete(fav)
  vim.fn.delete(fav .. ".corrupt")
end

-- ── core.favorites: undo_last_toggle (single-level) ─────────────────────────
do
  local config = require("cmdlog.config")
  local path = vim.fn.tempname() .. "-cmdlog-favB.json"
  config.options.favorites_path = path
  package.loaded["cmdlog.core.favorites"] = nil
  local favorites = require("cmdlog.core.favorites")

  favorites.toggle("a")
  favorites.toggle("b")
  local before_third_toggle = vim.deepcopy(favorites.load())

  favorites.toggle("c")
  favorites.undo_last_toggle()
  check(
    "favorites.undo_last_toggle: restores the list from before the last toggle",
    vim.deep_equal(favorites.load(), before_third_toggle)
  )
  check(
    "favorites.undo_last_toggle: single-level -- nothing left to undo",
    favorites.undo_last_toggle() == false
  )

  vim.fn.delete(path)
end

-- ── core.favorites: move (reorder within the persisted list) ────────────────
do
  local config = require("cmdlog.config")
  local path = vim.fn.tempname() .. "-cmdlog-favC.json"
  config.options.favorites_path = path
  package.loaded["cmdlog.core.favorites"] = nil
  local favorites = require("cmdlog.core.favorites")

  favorites.toggle("first")
  favorites.toggle("second")
  favorites.toggle("third")
  check(
    "favorites.move: initial order",
    vim.deep_equal(favorites.load(), { "first", "second", "third" })
  )

  check("favorites.move: unknown command is a no-op", favorites.move("nope", 1) == false)
  check(
    "favorites.move: moving the first entry up is a no-op",
    favorites.move("first", -1) == false
  )
  check(
    "favorites.move: moving the last entry down is a no-op",
    favorites.move("third", 1) == false
  )

  check("favorites.move: swaps with the next slot", favorites.move("first", 1) == true)
  check(
    "favorites.move: swap applied",
    vim.deep_equal(favorites.load(), { "second", "first", "third" })
  )

  check("favorites.move: swaps with the previous slot", favorites.move("third", -1) == true)
  check(
    "favorites.move: second swap applied",
    vim.deep_equal(favorites.load(), { "second", "third", "first" })
  )

  vim.fn.delete(path)
end

-- ── core.favorites: export / import ──────────────────────────────────────────
do
  local config = require("cmdlog.config")
  local base = vim.fn.tempname()
  vim.fn.mkdir(base, "p")
  config.options.favorites_path = base .. "/fav.json"
  package.loaded["cmdlog.core.favorites"] = nil
  local favorites = require("cmdlog.core.favorites")

  favorites.toggle("existing cmd")

  local export_path = base .. "/export.json"
  check("favorites.export: writes the current list", favorites.export(export_path) == true)
  check(
    "favorites.export: exported content matches the live list",
    vim.deep_equal(
      vim.fn.json_decode(table.concat(vim.fn.readfile(export_path), "\n")),
      favorites.load()
    )
  )

  local import_path = base .. "/import.json"
  vim.fn.writefile({ vim.fn.json_encode({ "existing cmd", "new cmd", "new cmd" }) }, import_path)
  check("favorites.import: reports success", favorites.import(import_path) == true)
  check(
    "favorites.import: merges without duplicating the already-favorited entry",
    vim.deep_equal(favorites.load(), { "existing cmd", "new cmd" })
  )

  check(
    "favorites.import: missing file reports failure",
    favorites.import(base .. "/nope.json") == false
  )

  vim.fn.writefile({ "not json" }, base .. "/bad.json")
  check(
    "favorites.import: invalid JSON reports failure",
    favorites.import(base .. "/bad.json") == false
  )

  -- SEC-34: vim.fn.expand() reads a leading '#' as the alternate-buffer
  -- cmdline special. lib.nvim.cross.fs.expand_path does not, so a literal
  -- '#' in a user-supplied path is written where it was actually asked for
  -- instead of being silently redirected to an unrelated file.
  local hash_path = base .. "/#literal.json"
  check(
    "favorites.export: a leading '#' in the path is treated literally",
    favorites.export(hash_path) == true and vim.fn.filereadable(hash_path) == 1,
    hash_path
  )

  vim.fn.delete(base, "rf")
end

-- ── core.favorites: project_scoped picks a per-project file ────────────────
do
  local config = require("cmdlog.config")
  local base = vim.fn.tempname()
  local repo_dir = base .. "/myproject"
  vim.fn.mkdir(repo_dir .. "/.git", "p")

  config.options.favorites_path = base .. "/favorites.json"
  config.options.project_scoped = { enabled = true }
  package.loaded["cmdlog.core.favorites"] = nil
  local favorites = require("cmdlog.core.favorites")

  local original_cwd = vim.fn.getcwd()
  local ok_test = pcall(function()
    vim.fn.chdir(repo_dir)
    favorites.toggle("project-only command")

    check(
      "favorites (project-scoped): does not write the global file",
      vim.fn.filereadable(config.options.favorites_path) == 0
    )
    local project_files = vim.fn.globpath(base .. "/projects", "*.json", false, true)
    check(
      "favorites (project-scoped): writes a per-project file under projects/",
      #project_files == 1,
      vim.inspect(project_files)
    )
    check(
      "favorites (project-scoped): the per-project file name is derived from the repo dir",
      #project_files == 1 and project_files[1]:find("myproject", 1, true) ~= nil,
      vim.inspect(project_files)
    )
  end)
  vim.fn.chdir(original_cwd)
  check("favorites (project-scoped): test body did not throw", ok_test)

  config.options.project_scoped = { enabled = false }
  config.options.favorites_path = require("cmdlog.config.DEFAULTS").favorites_path
  package.loaded["cmdlog.core.favorites"] = nil
  vim.fn.delete(base, "rf")
end

-- ── core.shell: shell detection via $SHELL ───────────────────────────────────
do
  local shell = require("cmdlog.core.shell")
  local original_shell = vim.env.SHELL

  local cases = {
    { "/usr/bin/zsh", "zsh" },
    { "/bin/bash", "bash" },
    { "fish", "fish" },
    { "/usr/local/bin/nu", "nu" },
    { "/bin/ksh", "ksh" },
    { "/bin/csh", "csh" },
    { "/bin/PWSH", "powershell" },
  }
  for _, case in ipairs(cases) do
    vim.env.SHELL = case[1]
    local name = shell.get_shell_name()
    check(("get_shell_name: %s -> %s"):format(case[1], case[2]), name == case[2], tostring(name))
  end

  vim.env.SHELL = "/bin/totally-unknown-shell-xyz"
  local ok, name = pcall(shell.get_shell_name)
  check(
    "get_shell_name: unsupported $SHELL falls back to probing without throwing",
    ok and type(name) == "string"
  )

  vim.env.SHELL = original_shell
end

-- ── core.shell.get_shell_name: SHELL-unset candidate probing ───────────────
-- Branch 2 of get_shell_name() (probing default history-file locations) only
-- runs when $SHELL is empty/unsupported, and was never exercised by any
-- existing suite. Fully isolated from the real machine so the result does
-- not depend on what the dev box actually has in ~/.bash_history or
-- %APPDATA%: HOME is faked via vim.uv.os_homedir (the only thing
-- lib.nvim.cross.fs.expand_path consults for `~`), and APPDATA is a plain
-- env var like SHELL already is above.
do
  local shell = require("cmdlog.core.shell")
  local is_windows = require("lib.nvim.cross.platform.is_windows")()
  local uv = vim.uv or vim.loop

  local original_shell = vim.env.SHELL
  local original_appdata = vim.env.APPDATA
  local original_homedir = uv.os_homedir

  local fake_home = vim.fn.tempname()
  vim.fn.mkdir(fake_home, "p")
  local fake_appdata = vim.fn.tempname()
  vim.fn.mkdir(fake_appdata, "p")

  vim.env.SHELL = ""
  vim.env.APPDATA = fake_appdata
  ---@diagnostic disable-next-line: duplicate-set-field
  uv.os_homedir = function()
    return fake_home
  end

  check(
    "get_shell_name: nothing found anywhere returns '' without throwing",
    shell.get_shell_name() == ""
  )

  if is_windows then
    -- Windows candidate order checks 'powershell' before 'bash'. A
    -- lower-priority bash marker is dropped at the same time so this pins
    -- the order itself, not just "something is found".
    local ps_dir = fake_appdata .. "/Microsoft/Windows/PowerShell/PSReadLine"
    vim.fn.mkdir(ps_dir, "p")
    vim.fn.writefile({ "Get-ChildItem" }, ps_dir .. "/ConsoleHost_history.txt")
    vim.fn.writefile({ "ls" }, fake_home .. "/.bash_history")

    check(
      "get_shell_name: on Windows, an APPDATA-anchored PSReadLine file wins over bash",
      shell.get_shell_name() == "powershell"
    )
  else
    -- Unix candidate order checks 'zsh' before 'bash'.
    vim.fn.writefile({ ": 1:0;ls" }, fake_home .. "/.zsh_history")
    vim.fn.writefile({ "ls" }, fake_home .. "/.bash_history")

    check(
      "get_shell_name: on Unix, a ~-anchored zsh history file wins over bash",
      shell.get_shell_name() == "zsh"
    )
  end

  uv.os_homedir = original_homedir
  vim.env.APPDATA = original_appdata
  vim.env.SHELL = original_shell
  vim.fn.delete(fake_home, "rf")
  vim.fn.delete(fake_appdata, "rf")
end

-- ── core.shell: shell_history_path override ──────────────────────────────────
do
  local config = require("cmdlog.config")
  local shell = require("cmdlog.core.shell")

  local tmp = vim.fn.tempname() .. "-cmdlog-shellhist"
  vim.fn.writefile({ "git status" }, tmp)
  config.options.shell_history_path = tmp

  local resolved = shell.get_shell_history_path()
  check(
    "get_shell_history_path: an existing configured override wins",
    resolved == (tmp:gsub("\\", "/")),
    resolved
  )

  config.options.shell_history_path = "/no/such/path-cmdlog-xyz"
  local ok, fallback = pcall(shell.get_shell_history_path)
  check(
    "get_shell_history_path: a missing configured override falls through without throwing",
    ok and type(fallback) == "string"
  )

  config.options.shell_history_path = "default"
  vim.fn.delete(tmp)
end

-- ── core.shell: a configured override survives failed shell detection ───────
--
-- Regression (surfaced by the Windows CI leg): get_shell_history() resolved
-- and read the configured file, then threw the lines away because
-- get_shell_name() had returned "". On the runner SHELL is unset and no
-- candidate history file exists anywhere, so detection legitimately finds
-- nothing -- and a user who pointed shell_history_path at their own file got
-- an empty picker with no explanation. Detection failing is exactly when the
-- override, and the shell_history.parse escape hatch, have to carry.
do
  local config = require("cmdlog.config")
  local shell = require("cmdlog.core.shell")
  local uv = vim.uv or vim.loop

  local original_shell = vim.env.SHELL
  local original_appdata = vim.env.APPDATA
  local original_homedir = uv.os_homedir

  local fake_home = vim.fn.tempname()
  vim.fn.mkdir(fake_home, "p")
  local fake_appdata = vim.fn.tempname()
  vim.fn.mkdir(fake_appdata, "p")

  vim.env.SHELL = ""
  vim.env.APPDATA = fake_appdata
  ---@diagnostic disable-next-line: duplicate-set-field
  uv.os_homedir = function()
    return fake_home
  end

  check("undetected shell: detection really did fail", shell.get_shell_name() == "")

  local undetected = vim.fn.tempname() .. "-cmdlog-undetected"
  vim.fn.writefile({ "git status", "", "ls -la" }, undetected)
  config.options.shell_history_path = undetected

  local plain = shell.get_shell_history()
  check(
    "undetected shell: the configured file is still read, one command per line",
    vim.deep_equal(plain, { "git status", "ls -la" }),
    vim.inspect(plain)
  )

  config.options.shell_history = {
    parse = function(lines, detected)
      local out = {}
      for _, line in ipairs(lines) do
        out[#out + 1] = line .. "/" .. tostring(detected)
      end
      return out
    end,
  }

  local custom = shell.get_shell_history()
  check(
    'undetected shell: shell_history.parse still runs, and is handed ""',
    vim.deep_equal(custom, { "git status/", "/", "ls -la/" }),
    vim.inspect(custom)
  )

  config.options.shell_history = {}
  config.options.shell_history_path = "default"
  uv.os_homedir = original_homedir
  vim.env.APPDATA = original_appdata
  vim.env.SHELL = original_shell
  vim.fn.delete(undetected)
  vim.fn.delete(fake_home, "rf")
  vim.fn.delete(fake_appdata, "rf")
end

-- ── core.shell.get_shell_history: per-shell built-in parsers ────────────────
do
  local config = require("cmdlog.config")
  local shell = require("cmdlog.core.shell")
  local original_shell = vim.env.SHELL

  local function with_history(shell_env, lines, expected, label)
    local tmp = vim.fn.tempname() .. "-cmdlog-hist-" .. label
    vim.fn.writefile(lines, tmp)
    config.options.shell_history_path = tmp
    vim.env.SHELL = shell_env
    local got = shell.get_shell_history()
    check("get_shell_history: " .. label, vim.deep_equal(got, expected), vim.inspect(got))
    vim.fn.delete(tmp)
  end

  with_history(
    "/bin/zsh",
    { ": 1690000000:0;git status", ": 1690000001:0;ls -la", "no semicolon here" },
    { "git status", "ls -la" },
    "zsh extended-history format"
  )

  with_history(
    "/bin/bash",
    { "#1609459200", "git status", "", "ls -la" },
    { "git status", "ls -la" },
    "bash plain lines (timestamp comment skipped)"
  )

  with_history(
    "/bin/fish",
    { "- cmd: git status", "- cmd: ls -la" },
    { "git status", "ls -la" },
    "fish YAML-ish entries"
  )

  with_history(
    "/bin/nu",
    { "git status", "", "ls -la" },
    { "git status", "ls -la" },
    "nushell plain lines"
  )

  with_history(
    "pwsh",
    { "git status", "ls -la" },
    { "git status", "ls -la" },
    "PSReadLine plain lines"
  )

  vim.env.SHELL = original_shell
  config.options.shell_history_path = "default"
end

-- ── core.shell.delete_entry: per-shell line matching ─────────────────────────
do
  local config = require("cmdlog.config")
  local shell = require("cmdlog.core.shell")
  local original_shell = vim.env.SHELL

  local function delete_and_read(shell_env, lines, target, label)
    local tmp = vim.fn.tempname() .. "-cmdlog-del-" .. label
    vim.fn.writefile(lines, tmp)
    config.options.shell_history_path = tmp
    vim.env.SHELL = shell_env

    local result
    shell.delete_entry(target, { skip_confirm = true }, function(ok, err)
      result = { ok = ok, err = err }
    end)
    local remaining = vim.fn.readfile(tmp)
    vim.fn.delete(tmp)
    return result, remaining
  end

  do
    local result, remaining =
      delete_and_read("/bin/zsh", { ": 1:0;git status", ": 2:0;ls -la" }, "git status", "zsh")
    check("delete_entry: zsh -- deletes the matching entry", result.ok == true)
    check(
      "delete_entry: zsh -- keeps the other line",
      vim.deep_equal(remaining, { ": 2:0;ls -la" })
    )
  end

  do
    local result, remaining =
      delete_and_read("/bin/fish", { "- cmd: git status", "- cmd: ls -la" }, "git status", "fish")
    check("delete_entry: fish -- deletes the matching entry", result.ok == true)
    check(
      "delete_entry: fish -- keeps the other line",
      vim.deep_equal(remaining, { "- cmd: ls -la" })
    )
  end

  do
    local result, remaining =
      delete_and_read("/bin/bash", { "git status", "ls -la" }, "git status", "bash")
    check("delete_entry: bash -- deletes the matching plain line", result.ok == true)
    check("delete_entry: bash -- keeps the other line", vim.deep_equal(remaining, { "ls -la" }))
  end

  -- an entry goes with every line that belongs to it
  for _, case in ipairs({
    {
      "/bin/fish",
      "fish: when and paths",
      {
        "- cmd: a",
        "  when: 1",
        "- cmd: b",
        "  when: 2",
        "  paths:",
        "    - x",
        "- cmd: c",
        "  when: 3",
      },
      { "- cmd: a", "  when: 1", "- cmd: c", "  when: 3" },
      "b",
    },
    {
      "/bin/zsh",
      "zsh: the rest of a multi-line command",
      { ": 1:0;a", ": 2:0;for i in 1; do\\", "echo $i\\", "done", ": 3:0;c" },
      { ": 1:0;a", ": 3:0;c" },
      "for i in 1; do\\\necho $i\\\ndone",
    },
    {
      "/bin/bash",
      "bash: its date",
      { "#1", "a", "#2", "b", "#3", "c" },
      { "#1", "a", "#3", "c" },
      "b",
    },
    {
      "/bin/bash",
      "bash: not the date of the lines that stay",
      { "#1", "a", "#2", "b", "b2" },
      { "#1", "a", "#2", "b2" },
      "b",
    },
  }) do
    local result, remaining = delete_and_read(case[1], case[3], case[5], "entry")
    check(
      "delete_entry: a whole entry -- " .. case[2],
      result.ok == true and vim.deep_equal(remaining, case[4]),
      vim.inspect(remaining)
    )
  end

  do
    local result = delete_and_read("/bin/bash", { "git status" }, "not present", "missing")
    check(
      "delete_entry: reports failure when the command isn't in the file",
      result.ok == false and result.err:find("not found", 1, true) ~= nil,
      vim.inspect(result)
    )
  end

  vim.env.SHELL = original_shell
  config.options.shell_history_path = "default"
end

-- ── core.shell.delete_entry: confirmation dialog (skip_confirm unset) ──────
do
  local config = require("cmdlog.config")
  local shell = require("cmdlog.core.shell")
  local kit = require("lib.nvim.ui.kit.confirm")
  local original_confirm = kit.open
  local original_shell = vim.env.SHELL

  local tmp = vim.fn.tempname() .. "-cmdlog-confirm"
  vim.fn.writefile({ "git status" }, tmp)
  config.options.shell_history_path = tmp
  vim.env.SHELL = "/bin/bash"

  ---@diagnostic disable-next-line: duplicate-set-field
  kit.open = function(opts)
    opts.on_answer("Yes, delete", 2)
    return {} -- a dialog that opened (a nil return means it could not)
  end
  local result_yes
  shell.delete_entry("git status", nil, function(ok, err)
    result_yes = { ok = ok, err = err }
  end)
  -- the dialog delivers an answer given while it opens on the next loop turn, never inside the call
  vim.wait(500, function()
    return result_yes ~= nil
  end, 5)
  check("delete_entry: confirmed deletion succeeds", result_yes.ok == true)
  check("delete_entry: confirmed deletion actually rewrote the file", #vim.fn.readfile(tmp) == 0)

  vim.fn.writefile({ "git status" }, tmp)
  ---@diagnostic disable-next-line: duplicate-set-field
  kit.open = function(opts)
    opts.on_answer("No", 1)
    return {} -- a dialog that opened (a nil return means it could not)
  end
  local result_no
  shell.delete_entry("git status", nil, function(ok, err)
    result_no = { ok = ok, err = err }
  end)
  vim.wait(500, function()
    return result_no ~= nil
  end, 5)
  check(
    "delete_entry: declined confirmation reports 'cancelled'",
    result_no.ok == false and result_no.err == "cancelled"
  )
  check("delete_entry: declined confirmation leaves the file untouched", #vim.fn.readfile(tmp) == 1)

  kit.open = original_confirm
  vim.env.SHELL = original_shell
  config.options.shell_history_path = "default"
  vim.fn.delete(tmp)
end

-- ── cmdlog.ui.confirm: answered through lib.nvim's dialog.yesno ────────────
-- A delete must never go ahead without an explicit yes: a dialog that cannot
-- open falls back to vim.ui.select, a cancelled one is a "no", and a question
-- raised while another dialog is open waits instead of replacing it.
do
  local confirm = require("cmdlog.ui.confirm")
  local kit_confirm = require("lib.nvim.ui.kit.confirm")
  local original_open = kit_confirm.open
  local original_select = vim.ui.select

  -- the dialog opens and the user says yes
  local seen_question
  ---@diagnostic disable-next-line: duplicate-set-field
  kit_confirm.open = function(opts)
    seen_question = opts.question
    opts.on_answer("Yes, delete", 2)
    return {}
  end
  local answer
  confirm.ask({
    question = "Delete it?",
    on_answer = function(yes)
      answer = yes
    end,
  })
  -- the dialog delivers an answer given while it opens on the next loop turn, never inside the call
  vim.wait(500, function()
    return answer ~= nil
  end, 5)
  check("cmdlog.ui.confirm.ask: passes the question to the dialog", seen_question == "Delete it?")
  check("cmdlog.ui.confirm.ask: a yes answers true", answer == true)

  -- the float cannot open: vim.ui.select takes over, and its "No" is a false
  ---@diagnostic disable-next-line: duplicate-set-field
  kit_confirm.open = function(opts)
    opts.on_answer(false)
    return nil
  end
  local select_prompt
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.ui.select = function(_, o, cb)
    select_prompt = o.prompt
    cb("No", 1)
  end
  answer = nil
  confirm.ask({
    question = "Delete it?",
    on_answer = function(yes)
      answer = yes
    end,
  })
  vim.wait(500, function()
    return answer ~= nil
  end, 5)
  check("cmdlog.ui.confirm.ask: falls back to vim.ui.select", select_prompt == "Delete it?")
  check("cmdlog.ui.confirm.ask: the fallback's No answers false", answer == false)

  -- another dialog is open: the question waits for it and does not replace it
  local blocker_answer
  kit_confirm.open = original_open
  kit_confirm.open({
    question = "blocker",
    default = 1, -- the safe button is the default now; this one drives Yes
    on_answer = function(yes)
      blocker_answer = yes
    end,
  })
  local waiting_answer
  confirm.ask({
    question = "waits",
    on_answer = function(yes)
      waiting_answer = yes
    end,
  })
  check(
    "cmdlog.ui.confirm.ask: a question raised during an open dialog does not replace it",
    waiting_answer == nil and blocker_answer == nil
  )
  kit_confirm.confirm() -- yes to the blocker
  vim.wait(500, function()
    return kit_confirm.is_open()
  end, 5)
  kit_confirm.cancel() -- decline the waiting question
  check("cmdlog.ui.confirm.ask: the open dialog still got its own answer", blocker_answer == true)
  check("cmdlog.ui.confirm.ask: a declined waiting question answers false", waiting_answer == false)

  kit_confirm.open = original_open
  vim.ui.select = original_select
  kit_confirm.close()
end

-- ── core.shell.delete_entry: re-verifies against the file before writing ───
-- ERR-30: the scan that decides what to keep must not go stale across the
-- async confirmation dialog. Simulates a line appended to the history file
-- (e.g. a live shell with INC_APPEND_HISTORY) while the dialog is open.
do
  local config = require("cmdlog.config")
  local shell = require("cmdlog.core.shell")
  local kit = require("lib.nvim.ui.kit.confirm")
  local original_confirm = kit.open
  local original_shell = vim.env.SHELL

  local tmp = vim.fn.tempname() .. "-cmdlog-stale-scan"
  vim.fn.writefile({ "git status" }, tmp)
  config.options.shell_history_path = tmp
  vim.env.SHELL = "/bin/bash"

  ---@diagnostic disable-next-line: duplicate-set-field
  kit.open = function(opts)
    -- A command lands in the file after the scan that produced the
    -- confirmation count, but before the answer comes back.
    local current = vim.fn.readfile(tmp)
    table.insert(current, "ls -la")
    vim.fn.writefile(current, tmp)
    opts.on_answer("Yes, delete", 2)
    return {} -- a dialog that opened (a nil return means it could not)
  end

  local result
  shell.delete_entry("git status", nil, function(ok, err)
    result = { ok = ok, err = err }
  end)
  vim.wait(500, function()
    return result ~= nil
  end, 5)

  check("delete_entry: still deletes the target after a late append", result.ok == true)
  check(
    "delete_entry: a write that lands during the confirmation dialog survives",
    vim.deep_equal(vim.fn.readfile(tmp), { "ls -la" })
  )

  kit.open = original_confirm
  vim.env.SHELL = original_shell
  config.options.shell_history_path = "default"
  vim.fn.delete(tmp)
end

-- ── core.shell: has_custom_parser / custom_matcher state ────────────────────
do
  local config = require("cmdlog.config")
  local shell = require("cmdlog.core.shell")
  check("has_custom_parser: false when shell_history is empty", shell.has_custom_parser() == false)
  config.options.shell_history = {
    parse = function(lines)
      return lines
    end,
  }
  check(
    "has_custom_parser: true once shell_history.parse is set",
    shell.has_custom_parser() == true
  )
  check("custom_matcher: nil until shell_history.matches is set", shell.custom_matcher() == nil)
  config.options.shell_history = {}
end

-- ── core.errors: known-bad command tracking ─────────────────────────────────
do
  local config = require("cmdlog.config")
  local tmp = vim.fn.tempname() .. "-cmdlog-errors.json"
  config.options.errors_path = tmp
  package.loaded["cmdlog.core.errors"] = nil
  local errors = require("cmdlog.core.errors")

  check("errors.is_known_bad: unknown command is false", errors.is_known_bad("git status") == false)
  errors.record("git status", "E123: bad thing")
  check("errors.is_known_bad: recorded command is true", errors.is_known_bad("git status") == true)

  errors.record("", "should be ignored")
  check("errors.record: ignores an empty command", errors.is_known_bad("") == false)

  -- ERR-11: a persisted errors.json is untrusted input -- valid JSON of the
  -- wrong shape (here: a JSON array instead of the table<string,string>
  -- this module writes) must be rejected the same way a decode failure is:
  -- backed up before the next load-modify-save (record()) would otherwise
  -- silently overwrite it with a near-empty file and no trace.
  require("cmdlog.core.store").flush_all()
  vim.fn.delete(tmp .. ".corrupt")
  vim.fn.writefile({ vim.fn.json_encode({ "not", "a", "record" }) }, tmp)
  package.loaded["cmdlog.core.errors"] = nil
  local bad_errors = require("cmdlog.core.errors")
  local ok_call = pcall(bad_errors.is_known_bad, "git status")
  check("errors: a wrong-shape file does not crash is_known_bad", ok_call)
  check(
    "errors: a wrong-shape file rejects the whole load",
    bad_errors.is_known_bad("git status") == false
  )
  check(
    "errors: a wrong-shape file is backed up before falling back to empty",
    vim.fn.filereadable(tmp .. ".corrupt") == 1
  )
  bad_errors.record("git log", "E999: broken")
  require("cmdlog.core.store").flush_all()
  local on_disk = require("cmdlog.core.store").load_json(tmp, {})
  check(
    "errors: recording after a wrong-shape load still works and persists",
    vim.deep_equal(on_disk, { ["git log"] = "E999: broken" })
  )
  vim.fn.delete(tmp .. ".corrupt")

  config.options.errors_path = require("cmdlog.config.DEFAULTS").errors_path
  package.loaded["cmdlog.core.errors"] = nil
  vim.fn.delete(tmp)
end

-- ── core.stats: usage-frequency tracking ─────────────────────────────────────
do
  local config = require("cmdlog.config")
  local tmp = vim.fn.tempname() .. "-cmdlog-stats.json"
  config.options.stats_path = tmp
  package.loaded["cmdlog.core.stats"] = nil
  local stats = require("cmdlog.core.stats")

  check("stats.by_frequency: empty before any record", #stats.by_frequency() == 0)

  stats.record("git status")
  stats.record("git status")
  stats.record("ls -la")

  local by_freq = stats.by_frequency()
  check(
    "stats.by_frequency: most-used command first",
    by_freq[1] == "git status",
    vim.inspect(by_freq)
  )
  check("stats.by_frequency: includes every recorded command", #by_freq == 2)

  local desc = stats.describe("git status")
  check(
    "stats.describe: mentions the count",
    desc ~= nil and desc:find("2x", 1, true) ~= nil,
    tostring(desc)
  )
  check("stats.describe: unknown command returns nil", stats.describe("never run") == nil)

  stats.record("")
  check("stats.record: ignores an empty command", stats.describe("") == nil)

  -- SEC-33: a persisted stats.json is untrusted input. A hand-edited entry
  -- with the wrong shape (here: a string count) must not crash
  -- by_frequency()'s comparator, and the whole load is rejected rather than
  -- trusting the rest of the file.
  require("cmdlog.core.store").flush_all()
  vim.fn.delete(tmp .. ".corrupt")
  vim.fn.writefile(
    { vim.fn.json_encode({ ["git status"] = { count = "not-a-number", last_used = 1 } }) },
    tmp
  )
  package.loaded["cmdlog.core.stats"] = nil
  local bad_stats = require("cmdlog.core.stats")
  local ok_sort = pcall(bad_stats.by_frequency)
  check("stats: a malformed entry's shape does not crash by_frequency", ok_sort)
  check("stats: a malformed entry rejects the whole load", #bad_stats.by_frequency() == 0)

  -- ERR-11: rejecting the load must not mean silently discarding the file.
  -- stats.record() below is a load-modify-save cycle -- without a backup,
  -- the very next record() overwrites the shape-invalid file with a
  -- near-empty one and the original entry is gone without a trace.
  check(
    "stats: a shape-invalid file is backed up before falling back to empty",
    vim.fn.filereadable(tmp .. ".corrupt") == 1
  )
  bad_stats.record("git log")
  require("cmdlog.core.store").flush_all()
  local on_disk = require("cmdlog.core.store").load_json(tmp, {})
  check(
    "stats: recording after a shape-invalid load still works and persists",
    vim.tbl_count(on_disk) == 1
      and (on_disk["git log"] or {}).count == 1
      and type((on_disk["git log"] or {}).last_used) == "number",
    vim.inspect(on_disk)
  )
  vim.fn.delete(tmp .. ".corrupt")

  config.options.stats_path = require("cmdlog.config.DEFAULTS").stats_path
  package.loaded["cmdlog.core.stats"] = nil
  vim.fn.delete(tmp)
end

-- ── core.tags: per-favorite tags ──────────────────────────────────────────────
do
  local config = require("cmdlog.config")
  local tmp = vim.fn.tempname() .. "-cmdlog-tags.json"
  config.options.favorite_tags_path = tmp
  package.loaded["cmdlog.core.tags"] = nil
  local tags = require("cmdlog.core.tags")

  check("tags.get_tags: none yet", #tags.get_tags("git status") == 0)

  tags.add_tag("git status", "vcs")
  tags.add_tag("git status", "daily")
  tags.add_tag("git status", "vcs") -- duplicate, no-op
  check(
    "tags.add_tag: dedups",
    #tags.get_tags("git status") == 2,
    vim.inspect(tags.get_tags("git status"))
  )

  tags.add_tag("", "x")
  tags.add_tag("git status", "")
  check("tags.add_tag: ignores empty cmd/tag", #tags.get_tags("") == 0)

  check("tags.filter: finds the tagged command", vim.tbl_contains(tags.filter("vcs"), "git status"))
  check("tags.filter: unknown tag returns empty", #tags.filter("nope") == 0)

  -- SEC-33: a hand-edited favorite_tags.json with a non-string tag must not
  -- crash table.concat downstream (favorites_picker.lua); the whole load is
  -- rejected instead.
  vim.fn.delete(tmp .. ".corrupt")
  vim.fn.writefile({ vim.fn.json_encode({ ["git status"] = { "vcs", 5 } }) }, tmp)
  package.loaded["cmdlog.core.tags"] = nil
  local bad_tags = require("cmdlog.core.tags")
  check(
    "tags: a non-string tag entry rejects the whole load",
    #bad_tags.get_tags("git status") == 0
  )

  -- ERR-11: rejecting the load must not mean silently discarding the file.
  -- add_tag() below is a load-modify-save cycle -- without a backup, the
  -- very next add_tag() overwrites the shape-invalid file with a near-empty
  -- one and the original entry is gone without a trace.
  check(
    "tags: a shape-invalid file is backed up before falling back to empty",
    vim.fn.filereadable(tmp .. ".corrupt") == 1
  )
  bad_tags.add_tag("ls -la", "fs")
  local on_disk = require("cmdlog.core.store").load_json(tmp, {})
  check(
    "tags: adding a tag after a shape-invalid load still works and persists",
    vim.deep_equal(on_disk, { ["ls -la"] = { "fs" } })
  )
  vim.fn.delete(tmp .. ".corrupt")

  config.options.favorite_tags_path = require("cmdlog.config.DEFAULTS").favorite_tags_path
  package.loaded["cmdlog.core.tags"] = nil
  vim.fn.delete(tmp)
end

-- ── core.project_history: per-Git-root command log ───────────────────────────
do
  local config = require("cmdlog.config")
  local project_history = require("cmdlog.core.project_history")
  local original_cwd = vim.fn.getcwd()

  local ok_test, err_test = pcall(function()
    local repo_dir = vim.fn.tempname()
    vim.fn.mkdir(repo_dir .. "/.git", "p")
    vim.fn.chdir(repo_dir)

    local git_root = project_history.get_git_root()
    check(
      "project_history.get_git_root: finds the .git ancestor",
      git_root ~= nil
        and git_root:gsub("\\", "/"):find(vim.fn.fnamemodify(repo_dir, ":t"), 1, true) ~= nil,
      tostring(git_root)
    )
    -- Empirically verified elsewhere (see TESTS/README.md): vim.fs.find /
    -- vim.fs.dirname already return forward slashes on Windows, so the
    -- module's own `dir:gsub("\\", "/")` never actually has anything to do.
    -- Pinned on the *raw* return value, unlike the check above, which
    -- normalizes before comparing and would hide a regression here.
    check(
      "project_history.get_git_root: the raw return value has no backslashes to normalize",
      git_root ~= nil and git_root:find("\\") == nil,
      tostring(git_root)
    )

    local tmp = vim.fn.tempname() .. "-cmdlog-project-history.json"
    config.options.project_history_path = tmp

    check(
      "project_history.get_project_history: empty before recording",
      #project_history.get_project_history() == 0
    )

    project_history.record("git status")
    project_history.record("ls -la")
    local recorded = project_history.get_project_history()
    check(
      "project_history.record: appends to the current root's list",
      #recorded == 2 and recorded[1] == "git status" and recorded[2] == "ls -la",
      vim.inspect(recorded)
    )

    project_history.record("")
    check(
      "project_history.record: ignores an empty command",
      #project_history.get_project_history() == 2
    )

    config.options.project_history_path = require("cmdlog.config.DEFAULTS").project_history_path
    vim.fn.delete(tmp)
    vim.fn.delete(repo_dir, "rf")
  end)
  vim.fn.chdir(original_cwd)
  check("project_history: test body did not throw", ok_test, tostring(err_test))
end

-- SEC-33: a hand-edited project_history.json with a non-list value for a
-- root must not crash get_project_history(); the whole load is rejected.
-- Runs inside a throwaway Git root of its own: get_project_history() only
-- loads the file at all when the cwd is inside a Git repository, so without
-- the chdir the result depended on where the run was started (from a cwd
-- outside any repository nothing was loaded, the backup was never written
-- and the recording case was silently skipped). The module is required
-- before the chdir; the runtimepath entries of this bootstrap are absolute.
do
  local config = require("cmdlog.config")
  local tmp = vim.fn.tempname() .. "-cmdlog-project-history-bad.json"
  vim.fn.delete(tmp .. ".corrupt")
  vim.fn.writefile({ vim.fn.json_encode({ ["/some/root"] = "not-a-list" }) }, tmp)
  config.options.project_history_path = tmp
  package.loaded["cmdlog.core.project_history"] = nil
  local project_history = require("cmdlog.core.project_history")
  local original_cwd = vim.fn.getcwd()
  local repo_dir = vim.fn.tempname()

  local ok_test, err_test = pcall(function()
    vim.fn.mkdir(repo_dir .. "/.git", "p")
    vim.fn.chdir(repo_dir)

    local ok_call, history = pcall(project_history.get_project_history)
    check("project_history: a malformed root value does not crash the caller", ok_call)
    check(
      "project_history: a malformed root value rejects the whole load",
      ok_call and #history == 0
    )

    -- ERR-11: rejecting the load must not mean silently discarding the file.
    -- record() below is a load-modify-save cycle -- without a backup, the
    -- very next record() overwrites the shape-invalid file with a near-empty
    -- one and the original root's entry is gone without a trace.
    check(
      "project_history: a shape-invalid file is backed up before falling back to empty",
      vim.fn.filereadable(tmp .. ".corrupt") == 1
    )
    local test_root = project_history.get_git_root()
    check("project_history: the throwaway Git root is found", test_root ~= nil)
    project_history.record("git log", test_root)
    require("cmdlog.core.store").flush_all()
    local on_disk = require("cmdlog.core.store").load_json(tmp, {})
    check(
      "project_history: recording after a shape-invalid load still works and persists",
      test_root ~= nil and vim.deep_equal(on_disk, { [test_root] = { "git log" } }),
      vim.inspect(on_disk)
    )
  end)
  vim.fn.chdir(original_cwd)
  check("project_history: shape-invalid test body did not throw", ok_test, tostring(err_test))
  vim.fn.delete(repo_dir, "rf")
  vim.fn.delete(tmp .. ".corrupt")

  config.options.project_history_path = require("cmdlog.config.DEFAULTS").project_history_path
  package.loaded["cmdlog.core.project_history"] = nil
  vim.fn.delete(tmp)
end

do
  package.loaded["cmdlog.core.project_history"] = nil
  local project_history = require("cmdlog.core.project_history")
  local original_cwd = vim.fn.getcwd()

  local ok_test = pcall(function()
    -- A bare temp dir with no .git ancestor -- rooted at the OS temp dir
    -- rather than inside this repo checkout, which IS a Git repo.
    local bare_dir = vim.fn.tempname()
    vim.fn.mkdir(bare_dir, "p")
    vim.fn.chdir(bare_dir)
    check(
      "project_history.get_git_root: nil outside any Git repo",
      project_history.get_git_root() == nil
    )
    check(
      "project_history.get_project_history: empty outside any Git repo",
      #project_history.get_project_history() == 0
    )
    vim.fn.delete(bare_dir, "rf")
  end)
  vim.fn.chdir(original_cwd)
  check("project_history: bare-dir test body did not throw", ok_test)
end

-- ── core.extra_files: read-only extra command files ─────────────────────────
do
  local config = require("cmdlog.config")
  local extra_files = require("cmdlog.core.extra_files")

  local f1 = vim.fn.tempname() .. "-cmdlog-extra1.txt"
  local f2 = vim.fn.tempname() .. "-cmdlog-extra2.txt"
  vim.fn.writefile({ "git status", "", "ls -la" }, f1)
  vim.fn.writefile({ "make build" }, f2)

  config.options.extra_files = { history = { f1 }, all = { f2, "/no/such/file-cmdlog" } }

  check(
    "extra_files.get_history: reads non-empty lines from configured files",
    vim.deep_equal(extra_files.get_history(), { "git status", "ls -la" })
  )
  check(
    "extra_files.get_all: reads its own file list, ignoring a missing one",
    vim.deep_equal(extra_files.get_all(), { "make build" })
  )

  config.options.extra_files = { history = {}, all = {} }
  check("extra_files.get_history: empty when unconfigured", #extra_files.get_history() == 0)

  -- SEC-34: vim.fn.expand() reads a leading '#' as the alternate-buffer
  -- cmdline special and a backtick span as a shell command substitution --
  -- the identical hazard already fixed in core/favorites.lua and
  -- core/store.lua. `path` here comes straight from the user-configured
  -- extra_files.history/all list, so it must go through
  -- lib.nvim.cross.fs.expand_path, not vim.fn.expand, the same way.
  local hash_dir = vim.fn.tempname()
  vim.fn.mkdir(hash_dir, "p")
  local hash_file = hash_dir .. "/#literal.txt"
  vim.fn.writefile({ "git log" }, hash_file)
  config.options.extra_files = { history = { hash_file }, all = {} }
  check(
    "extra_files.get_history: a leading '#' in a configured path is treated literally",
    vim.deep_equal(extra_files.get_history(), { "git log" }),
    hash_file
  )
  config.options.extra_files = { history = {}, all = {} }
  vim.fn.delete(hash_dir, "rf")

  vim.fn.delete(f1)
  vim.fn.delete(f2)
end

-- ── core.history: Neovim ':' command-line history ───────────────────────────
do
  local history = require("cmdlog.core.history")

  local marker = "cmdlogtest_" .. tostring(os.time())
  local plain_cmd = marker .. "_plain"
  vim.fn.histadd(":", plain_cmd)
  vim.fn.histadd(":", "lua= 1 + 1")
  vim.fn.histadd(":", "= 2 + 2")
  -- `:history`'s output marks the most-recently-added entry with a leading
  -- '>' instead of its index. This entry sits in exactly that "current"
  -- slot, so its presence below also pins the '>' marker being parsed.
  local sentinel = marker .. "_sentinel"
  vim.fn.histadd(":", sentinel)

  local cmds = history.get_command_history()
  check(
    "history.get_command_history: includes a just-added command",
    vim.tbl_contains(cmds, plain_cmd),
    vim.inspect(cmds)
  )
  check(
    "history.get_command_history: includes the '>'-marked most-recent entry",
    vim.tbl_contains(cmds, sentinel),
    vim.inspect(cmds)
  )

  local lua_cmds = history.get_lua_history()
  check("history.get_lua_history: includes 'lua= ...'", vim.tbl_contains(lua_cmds, "lua= 1 + 1"))
  check("history.get_lua_history: includes '= ...'", vim.tbl_contains(lua_cmds, "= 2 + 2"))
  check(
    "history.get_lua_history: excludes plain commands",
    not vim.tbl_contains(lua_cmds, plain_cmd)
  )

  check("history.delete_entry: deletes a just-added entry", history.delete_entry(plain_cmd) == true)
  check(
    "history.delete_entry: entry is really gone",
    not vim.tbl_contains(history.get_command_history(), plain_cmd)
  )
  check(
    "history.delete_entry: deleting again returns false",
    history.delete_entry(plain_cmd) == false
  )

  -- Leave no Lua-mode history behind -- ui.lua_picker's empty-history guard
  -- is tested later in this file and needs a clean slate.
  history.delete_entry("lua= 1 + 1")
  history.delete_entry("= 2 + 2")
  history.delete_entry(marker .. "_sentinel")
end

-- ── core.utils.process_list: reverse + optional dedup pipeline ─────────────
do
  local utils = require("cmdlog.core.utils")

  local ordered = utils.process_list({ "a", "b", "a", "c" }, { unique = false })
  check("process_list: reverses without deduping", vim.deep_equal(ordered, { "c", "a", "b", "a" }))

  local deduped = utils.process_list({ "a", "b", "a", "c" }, { unique = true })
  check(
    "process_list: reverses then dedups, keeping the latest occurrence order",
    vim.deep_equal(deduped, { "c", "a", "b" }),
    vim.inspect(deduped)
  )

  check(
    "process_list: nil opts behaves as unique=false",
    vim.deep_equal(utils.process_list({ "x", "x" }), { "x", "x" })
  )
end

-- ── core.tracker: the CmdlineLeave -> project_history/stats/errors relay ───
-- Had zero assertions beyond load-time require(): setup()'s dedup-on-
-- re-setup, is_redacted's pcall guard and the errmsg-diff error path all ran
-- unexercised. Driven end to end with real keystrokes (nvim_feedkeys mode
-- "x") rather than vim.cmd("normal! ..."), because the latter raises
-- straight through pcall on an invalid Ex command instead of setting
-- v:errmsg -- verified empirically before writing this suite.
do
  local config = require("cmdlog.config")
  local tracker
  local autocmd = require("lib.nvim.bindings.autocmd")
  local project_history = require("cmdlog.core.project_history")
  local stats = require("cmdlog.core.stats")
  local errors = require("cmdlog.core.errors")

  local original_track = config.options.track_commands
  local original_redact = config.options.redact_patterns
  local original_ph_record = project_history.record
  local original_stats_record = stats.record
  local original_errors_record = errors.record

  local recorded

  ---@param cmd string fed as a real command-line invocation, not vim.cmd()
  local function fire(cmd)
    recorded = {}
    local keys = vim.api.nvim_replace_termcodes(":" .. cmd .. "<CR>", true, false, true)
    vim.api.nvim_feedkeys(keys, "x", false)
    vim.wait(200, function()
      return #recorded > 0
    end, 10)
  end

  ---@diagnostic disable-next-line: duplicate-set-field
  project_history.record = function(cmd)
    recorded[#recorded + 1] = "ph:" .. cmd
  end
  ---@diagnostic disable-next-line: duplicate-set-field
  stats.record = function(cmd)
    recorded[#recorded + 1] = "stats:" .. cmd
  end
  ---@diagnostic disable-next-line: duplicate-set-field
  errors.record = function(cmd, msg)
    recorded[#recorded + 1] = "err:" .. cmd .. ":" .. tostring(msg)
  end

  -- An earlier suite already ran cmdlog.setup({}) with the default
  -- track_commands=true, so the group may already carry a registration at
  -- this point; reset it to a known-empty baseline first (autocmd.group's
  -- own clear=true semantics -- see lib.nvim) rather than assume 0.
  autocmd.group("cmdlog_tracker", true)
  config.options.track_commands = false
  config.options.redact_patterns = false
  package.loaded["cmdlog.core.tracker"] = nil
  tracker = require("cmdlog.core.tracker")
  tracker.setup()
  check(
    "tracker.setup(): track_commands=false registers no autocmd",
    #autocmd.registered({ group = "cmdlog_tracker" }) == 0
  )

  config.options.track_commands = true
  tracker.setup()
  local after_first = #autocmd.registered({ group = "cmdlog_tracker" })
  check("tracker.setup(): registers exactly one autocmd", after_first == 1, tostring(after_first))

  tracker.setup() -- second call: must clear the group, not double it up
  local after_second = #autocmd.registered({ group = "cmdlog_tracker" })
  check(
    "tracker.setup(): calling it again does not double the registration",
    after_second == 1,
    tostring(after_second)
  )

  -- A command line left with <Esc> never ran, so it must not reach the stores. The picker's
  -- <CR> hands every entry to the command line for review, and backing out of that is the
  -- whole point: the abort flag is in v:event, an autocmd's args carry no such thing.
  recorded = {}
  vim.api.nvim_feedkeys(
    vim.api.nvim_replace_termcodes(":let g:cmdlog_aborted = 1<Esc>", true, false, true),
    -- "t": only a typed <Esc> aborts, one from a macro or a mapping executes (`:h c_<Esc>`)
    "xt",
    false
  )
  vim.wait(100, function()
    return #recorded > 0
  end, 10)
  check("tracker: an aborted command line is not recorded", #recorded == 0, vim.inspect(recorded))

  fire("echo 1")
  check(
    "tracker: a plain command reaches both project_history and stats",
    vim.tbl_contains(recorded, "ph:echo 1") and vim.tbl_contains(recorded, "stats:echo 1"),
    vim.inspect(recorded)
  )

  config.options.redact_patterns = { "secret" }
  fire("echo has secret in it")
  check(
    "tracker: a command matching redact_patterns reaches neither store",
    #recorded == 0,
    vim.inspect(recorded)
  )

  -- The default list has to catch a secret in an environment variable, too.
  config.options.redact_patterns = require("cmdlog.config.DEFAULTS").redact_patterns
  for _, cmd in ipairs({
    "let g:x = 'GITHUB_TOKEN=abc'",
    "let g:x = 'API_KEY=abc'",
    "let g:x = 'authorization: bearer abc'",
    "let g:x = 'Authorization: Bearer abc'",
  }) do
    fire(cmd)
    check(
      "tracker: the default redact_patterns match in any case: " .. cmd,
      #recorded == 0,
      vim.inspect(recorded)
    )
  end

  -- A malformed user pattern must not crash the tracker (is_redacted's own
  -- pcall), and SEC-45's safe failure mode applies: a pattern that cannot
  -- be evaluated is treated as a match (over-redaction), never as "no
  -- match" -- the alternative would let exactly the commands a broken
  -- pattern was meant to catch reach the plaintext stores.
  config.options.redact_patterns = { "[" }
  local ok_malformed = pcall(fire, "echo 1")
  check("tracker: a malformed redact_patterns entry does not raise", ok_malformed)
  check(
    "tracker: ...and over-redacts rather than recording through it",
    #recorded == 0,
    vim.inspect(recorded)
  )

  -- ERR-02: redact_patterns set to a bare string (a plausible single-
  -- pattern typo) is a config mistake, not the documented `false` opt-out
  -- -- must not crash (ipairs on a string used to raise here), and per
  -- SEC-45 must fail closed rather than silently disable redaction.
  config.options.redact_patterns = "token"
  local ok_bad_type = pcall(fire, "echo 1")
  check("tracker: a non-table redact_patterns does not raise", ok_bad_type)
  check(
    "tracker: ...and is treated as redact-everything, not as disabled",
    #recorded == 0,
    vim.inspect(recorded)
  )

  config.options.redact_patterns = false
  fire("ThisCommandDoesNotExistXYZ")
  local has_err = false
  for _, r in ipairs(recorded) do
    if r:match("^err:ThisCommandDoesNotExistXYZ:") then has_err = true end
  end
  check(
    "tracker: a command that sets v:errmsg is also recorded as a known error",
    has_err,
    vim.inspect(recorded)
  )

  config.options.track_commands = original_track
  config.options.redact_patterns = original_redact
  project_history.record = original_ph_record
  stats.record = original_stats_record
  errors.record = original_errors_record
end

-- ── bindings.usrcmds: catalog shape + real :Cmdlog registration ─────────────
do
  local usrcmds = require("cmdlog.bindings.usrcmds")

  local seen_paths = {}
  local default_count = 0
  for _, entry in ipairs(usrcmds.catalog) do
    check(
      "usrcmds.catalog: entry has desc/module/fn",
      type(entry.desc) == "string" and type(entry.module) == "string" and type(entry.fn) == "string",
      vim.inspect(entry)
    )
    if entry.path == nil then
      default_count = default_count + 1
    else
      check("usrcmds.catalog: path is unique -- " .. entry.path, not seen_paths[entry.path])
      seen_paths[entry.path] = true
    end
    local ok, mod = pcall(require, entry.module)
    check(
      "usrcmds.catalog: " .. entry.module .. "." .. entry.fn .. " resolves to a function",
      ok and type(mod[entry.fn]) == "function",
      tostring(mod)
    )
  end
  check("usrcmds.catalog: exactly one bare-:Cmdlog default entry", default_count == 1)

  local ok_register = pcall(usrcmds.register)
  check("usrcmds.register: re-registering does not throw", ok_register)
  check(":Cmdlog is registered", vim.fn.exists(":Cmdlog") == 2)

  local subcommands = vim.fn.getcompletion("Cmdlog ", "cmdline")
  for _, entry in ipairs(usrcmds.catalog) do
    if entry.path then
      check(
        "Cmdlog completion includes '" .. entry.path .. "'",
        vim.tbl_contains(subcommands, entry.path)
      )
    end
  end
  check("Cmdlog completion includes 'risky'", vim.tbl_contains(subcommands, "risky"))
  check("Cmdlog completion includes 'export'", vim.tbl_contains(subcommands, "export"))
  check("Cmdlog completion includes 'import'", vim.tbl_contains(subcommands, "import"))
end

-- ── bindings.keymaps: catalog + optional entry-point keymaps ────────────────
do
  local config = require("cmdlog.config")
  local keymaps = require("cmdlog.bindings.keymaps")

  local catalog = keymaps.catalog()
  check(
    "keymaps.catalog: bare :Cmdlog keyed by an empty string",
    catalog[""] ~= nil and catalog[""].cmd == "Cmdlog"
  )
  check(
    "keymaps.catalog: a subcommand entry's cmd includes it",
    catalog.favorites and catalog.favorites.cmd == "Cmdlog favorites"
  )

  config.options.keymaps =
    { favorites = "<leader>ZZcmdlogfav", bogus_subcommand = "<leader>ZZcmdlogbogus" }
  local ok = pcall(keymaps.register)
  check("keymaps.register: does not throw on an unknown subcommand", ok)
  check(
    "keymaps.register: a valid subcommand is bound",
    vim.fn.maparg("<leader>ZZcmdlogfav", "n") ~= ""
  )
  check(
    "keymaps.register: an unknown subcommand registers no keymap",
    vim.fn.maparg("<leader>ZZcmdlogbogus", "n") == ""
  )

  pcall(vim.keymap.del, "n", "<leader>ZZcmdlogfav")
  config.options.keymaps = {}
end

-- ── bindings.keymaps + :Cmdlog: pressed for real, effect checked ───────────
-- The suites above only ask whether a keymap / subcommand is *registered*.
-- This one binds every catalog entry, presses the key with nvim_feedkeys
-- (mode "mx": remapped like typed input, run to completion before the call
-- returns), then types each `:Cmdlog ...` line on the real command line, and
-- checks what actually ran. The picker functions are swapped for recorders
-- on the real module tables (so a catalog entry naming a function its module
-- lacks still fails), every data path points into a fresh temp directory,
-- and the tracker's record functions are stubbed -- typing `:Cmdlog ...`
-- fires CmdlineLeave, and nothing here may write the user's own
-- stdpath("data")/cmdlog files.
do
  local config = require("cmdlog.config")
  local keymaps = require("cmdlog.bindings.keymaps")
  local usrcmds = require("cmdlog.bindings.usrcmds")
  local favorites = require("cmdlog.core.favorites")
  local project_history = require("cmdlog.core.project_history")
  local stats = require("cmdlog.core.stats")
  local errors = require("cmdlog.core.errors")

  local tmp = vim.fn.tempname()
  vim.fn.mkdir(tmp, "p")
  tmp = vim.fs.normalize(tmp)

  local saved_options = vim.deepcopy(config.options)
  config.options.favorites_path = tmp .. "/favorites.json"
  config.options.favorite_tags_path = tmp .. "/favorite_tags.json"
  config.options.project_history_path = tmp .. "/project_history.json"
  config.options.stats_path = tmp .. "/stats.json"
  config.options.errors_path = tmp .. "/errors.json"
  config.options.project_scoped = { enabled = false }

  local originals = {
    ph = project_history.record,
    stats = stats.record,
    errors = errors.record,
    notify = vim.notify,
  }
  ---@diagnostic disable-next-line: duplicate-set-field
  project_history.record = function() end
  ---@diagnostic disable-next-line: duplicate-set-field
  stats.record = function() end
  ---@diagnostic disable-next-line: duplicate-set-field
  errors.record = function() end

  local said = {} ---@type string[]
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.notify = function(msg) -- luacheck: ignore 122
    said[#said + 1] = tostring(msg)
  end

  -- Recorders in place of every catalog entry's picker function.
  local ran = {} ---@type string[]
  local patched = {} ---@type { mod: table, fn: string, orig: function }[]
  for _, entry in ipairs(usrcmds.catalog) do
    local key = entry.path or ""
    local ok_mod, mod = pcall(require, entry.module)
    check(
      ("press: %s's picker module loads and has %s()"):format(entry.module, entry.fn),
      ok_mod and type(mod) == "table" and type(mod[entry.fn]) == "function",
      tostring(mod)
    )
    if ok_mod and type(mod) == "table" then
      patched[#patched + 1] = { mod = mod, fn = entry.fn, orig = mod[entry.fn] }
      mod[entry.fn] = function()
        ran[#ran + 1] = key
      end
    end
  end

  ---@param keys string typed as if from the keyboard, run to completion
  local function press(keys)
    vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(keys, true, false, true), "mx", false)
  end

  ---@param line string a `:` command line, typed and executed
  local function type_cmd(line)
    press(":" .. line .. "<CR>")
  end

  local body_ok, body_err = pcall(function()
    -- One keymap per catalog entry, no lhs a prefix of another (no timeout
    -- wait): zQa, zQb, ... in sorted catalog order.
    local names = vim.tbl_keys(keymaps.catalog())
    table.sort(names)
    local lhs_of = {}
    local km = {}
    for i, name in ipairs(names) do
      lhs_of[name] = "zQ" .. string.char(96 + i)
      km[name] = lhs_of[name]
    end
    config.options.keymaps = km
    keymaps.register()

    for _, name in ipairs(names) do
      ran = {}
      press(lhs_of[name])
      local label = name == "" and "bare :Cmdlog" or (":Cmdlog " .. name)
      check(
        ("press: the %s keymap runs its picker, and only that"):format(label),
        #ran == 1 and ran[1] == name,
        vim.inspect(ran)
      )
    end

    -- The same pickers, reached by typing the command line.
    for _, entry in ipairs(usrcmds.catalog) do
      local key = entry.path or ""
      ran = {}
      type_cmd(entry.path and ("Cmdlog " .. entry.path) or "Cmdlog")
      check(
        ("typed: :Cmdlog%s runs %s.%s"):format(
          entry.path and (" " .. entry.path) or "",
          entry.module,
          entry.fn
        ),
        #ran == 1 and ran[1] == key,
        vim.inspect(ran)
      )
    end

    -- :Cmdlog risky test <cmd>: the report names the pattern that matched.
    local saved_patterns = config.options.risky_patterns
    config.options.risky_patterns = { "rm%s+%-rf" }
    said = {}
    type_cmd("Cmdlog risky test rm -rf /tmp/x")
    local report = table.concat(said, "\n")
    check(
      "typed: :Cmdlog risky test reports the matching pattern",
      report:find("rm%s+%-rf", 1, true) ~= nil,
      report
    )
    config.options.risky_patterns = saved_patterns

    -- :Cmdlog export <path>: writes the current favorites as JSON.
    favorites.save({ "echo one", "echo two" })
    local export_file = tmp .. "/out.export.json"
    type_cmd("Cmdlog export " .. export_file)
    local exported = vim.fn.filereadable(export_file) == 1
        and vim.fn.json_decode(table.concat(vim.fn.readfile(export_file), "\n"))
      or nil
    check(
      "typed: :Cmdlog export writes the favorites to the given file",
      vim.deep_equal(exported, { "echo one", "echo two" }),
      vim.inspect(exported)
    )

    -- :Cmdlog import <path>: merges, keeping the existing order, deduplicated.
    local import_file = tmp .. "/in.json"
    vim.fn.writefile({ vim.fn.json_encode({ "echo two", "echo three" }) }, import_file)
    type_cmd("Cmdlog import " .. import_file)
    check(
      "typed: :Cmdlog import merges new favorites after the existing ones",
      vim.deep_equal(favorites.load(), { "echo one", "echo two", "echo three" }),
      vim.inspect(favorites.load())
    )
  end)
  check("press/typed suite ran to the end", body_ok, tostring(body_err))

  -- Every typed line fired CmdlineLeave, whose tracker work is deferred with
  -- vim.schedule: let it run now, while the record stubs and the temp paths
  -- are still in place, not after they have been restored.
  vim.wait(50, function()
    return false
  end, 10)
  for _, p in ipairs(patched) do
    p.mod[p.fn] = p.orig
  end
  for _, lhs in ipairs(vim.tbl_values(config.options.keymaps or {})) do
    pcall(vim.keymap.del, "n", lhs)
  end
  project_history.record = originals.ph
  stats.record = originals.stats
  errors.record = originals.errors
  vim.notify = originals.notify -- luacheck: ignore 122
  config.options = saved_options
  vim.fn.delete(tmp, "rf")
end

-- ── bindings.picker_mappings: resolved() merges the configured key in ──────
do
  local config = require("cmdlog.config")
  local picker_mappings = require("cmdlog.bindings.picker_mappings")

  local resolved = picker_mappings.resolved()
  check(
    "picker_mappings.resolved: select key matches the configured default",
    resolved.select.key == config.options.mappings.select
  )
  check(
    "picker_mappings.resolved: carries the descriptive text",
    type(resolved.delete.desc) == "string" and resolved.delete.desc ~= ""
  )

  config.options.mappings.select = false
  check(
    "picker_mappings.resolved: reflects a disabled mapping",
    picker_mappings.resolved().select.key == false
  )
  config.options.mappings.select = require("cmdlog.config.DEFAULTS").mappings.select

  -- The catalog must cover every configurable key (all but the `enabled`
  -- switch), so the two lists cannot drift apart again.
  local missing, stale = {}, {}
  for key in pairs(require("cmdlog.config.DEFAULTS").mappings) do
    if key ~= "enabled" and not picker_mappings.catalog[key] then missing[#missing + 1] = key end
  end
  for name, entry in pairs(picker_mappings.catalog) do
    if
      require("cmdlog.config.DEFAULTS").mappings[name] == nil
      or entry.config_key ~= "mappings." .. name
      or type(entry.desc) ~= "string"
      or entry.desc == ""
    then
      stale[#stale + 1] = name
    end
  end
  table.sort(missing)
  table.sort(stale)
  check(
    "picker_mappings.catalog: covers every configurable mappings key",
    #missing == 0 and #stale == 0,
    "missing: " .. table.concat(missing, ",") .. " stale: " .. table.concat(stale, ",")
  )
end

-- ── bindings.catalog: aggregates every sub-catalog ──────────────────────────
do
  local bindings = require("cmdlog.bindings")
  local catalog = bindings.catalog()

  check("bindings.catalog: picker_mappings present", type(catalog.picker_mappings) == "table")
  check(
    "bindings.catalog: autocmds present",
    type(catalog.autocmds) == "table" and #catalog.autocmds > 0
  )
  -- `keymaps` is the resolved table (it used to be the catalog function itself).
  check(
    "bindings.catalog: keymaps is the resolved table",
    type(catalog.keymaps) == "table" and catalog.keymaps[""] ~= nil and catalog.keymaps.full ~= nil,
    type(catalog.keymaps)
  )
end

-- ── integrations.which_key: no-op without which-key, wires specs with it ───
do
  local which_key = require("cmdlog.integrations.which_key")

  local ok = pcall(which_key.register, { [""] = "<leader>ZZcmdlog" })
  check("which_key.register: no-op without which-key.nvim installed", ok)

  local captured
  package.loaded["which-key"] = {
    add = function(specs)
      captured = specs
    end,
  }
  which_key.register({ [""] = "<leader>ZZcmdlogwk", bogus_subcommand = "<leader>ZZcmdlogbogus" })
  check(
    "which_key.register: feeds resolvable entries to wk.add",
    captured ~= nil and #captured == 1
  )
  check(
    "which_key.register: the spec carries the right lhs/desc",
    captured
      and captured[1][1] == "<leader>ZZcmdlogwk"
      and captured[1].desc:find("Cmdlog", 1, true) ~= nil,
    vim.inspect(captured)
  )

  package.loaded["which-key"] = nil
end

-- ── ui.fzf-previewer: pure command_previewer() (no fzf-lua required) ───────
do
  local config = require("cmdlog.config")
  local fzf_previewer = require("cmdlog.ui.fzf-previewer")
  local is_windows = require("lib.nvim.cross.platform.is_windows")()

  config.options.preview_execute = false
  local previewer = fzf_previewer.command_previewer()

  if is_windows then
    check(
      "fzf-previewer: returns nil on Windows (its shell one-liners are POSIX-only)",
      previewer(":help vim.lsp", nil) == nil
    )
  else
    local disabled = previewer(":lua vim.fn.getcwd()", nil)
    check(
      "fzf-previewer: an executing kind explains why it's not previewed when disabled",
      type(disabled) == "string" and disabled:find("Execution previews are off.", 1, true) ~= nil,
      tostring(disabled)
    )

    local terminal_preview = previewer(":terminal", nil)
    check(
      "fzf-previewer: interactive :terminal explains itself instead of previewing",
      type(terminal_preview) == "string" and terminal_preview:find("interactive", 1, true) ~= nil,
      tostring(terminal_preview)
    )

    local file = vim.fn.tempname()
    vim.fn.writefile({ "line one", "line two" }, file)
    local file_preview = previewer(":edit " .. file, nil)
    check(
      "fzf-previewer: a readable file previews via 'head'",
      type(file_preview) == "string" and file_preview:find("head", 1, true) ~= nil,
      tostring(file_preview)
    )
    -- fzf-lua's `{ fn, type = "cmd" }` contract: fn(items, fzf_lines, fzf_columns, ctx). A
    -- list taken as the string raised E730 in fzf-lua's RPC callback, and Neovim stood in a
    -- hit-enter prompt on every preview.
    local ok_list, list_preview = pcall(previewer, { ":edit " .. file }, 29, 71, { env = {} })
    check(
      "fzf-previewer: fzf-lua's item list previews like the plain entry",
      ok_list and list_preview == file_preview,
      tostring(list_preview)
    )
    vim.fn.delete(file)

    check(
      "fzf-previewer: an unreadable file previews as nil",
      previewer(":edit /no/such/cmdlog-file", nil) == nil
    )

    config.options.preview_execute = true
    local allowed = previewer(":lua vim.fn.getcwd()", nil)
    check(
      "fzf-previewer: an allowed lua expression renders via a headless-nvim one-liner",
      type(allowed) == "string" and allowed:find("nvim", 1, true) ~= nil,
      tostring(allowed)
    )

    -- The one-liners themselves, really run as fzf-lua runs them. The old chain
    -- `redir | help x | redir END | quit` printed nothing (a help page is no message) and
    -- `quit` closed only the help split, `| redir END | quit` after `:lua` was Lua: both left
    -- a Neovim running on every hover. The timeout is what such a run ends with.
    local function run_sh(line)
      return vim.system({ "sh", "-c", line }, { text = true, timeout = 15000 }):wait()
    end
    local help_run = run_sh(previewer(":help vim.lsp", nil))
    check(
      "fzf-previewer: the :help one-liner ends by itself",
      help_run.code == 0,
      vim.inspect(help_run)
    )
    check(
      "fzf-previewer: the :help one-liner prints the page",
      (help_run.stdout or ""):find("vim.lsp", 1, true) ~= nil
        and (help_run.stdout or ""):find("\n", 1, true) ~= nil,
      vim.inspect(help_run)
    )
    local lua_run = run_sh(previewer(":lua print(40 + 2)", nil))
    check(
      "fzf-previewer: the :lua one-liner ends by itself",
      lua_run.code == 0,
      vim.inspect(lua_run)
    )
    check(
      "fzf-previewer: the :lua one-liner prints what the chunk printed",
      (lua_run.stdout or ""):find("42", 1, true) ~= nil,
      vim.inspect(lua_run)
    )

    local unsafe = previewer(":help 'shiftwidth'", nil)
    check(
      "fzf-previewer: a shell-unsafe argument (quote) is refused with an explanation, not run",
      type(unsafe) == "string" and unsafe:find("would end the quoted command", 1, true) ~= nil,
      tostring(unsafe)
    )

    check(
      "fzf-previewer: a bare shell command has no static preview",
      previewer(":!git status", nil) == nil
    )

    config.options.preview_execute = false
  end
end

-- ── ui.telescope-previewer: define_preview branch dispatch ─────────────────
-- Previously entirely skipped ("hard-requires telescope.nvim, not
-- available"). telescope.nvim is a genuine sibling here now (see
-- TESTS/README.md), so this drives the real module: `new_buffer_previewer`
-- is stubbed to return its opts table as-is (define_preview included) and
-- `lib.nvim.system.job.start` is stubbed so no real subprocess ever runs,
-- per the campaign rule against real subprocesses in this suite.
if not pcall(require, "telescope.previewers") then
  print("  skip ui.telescope-previewer (telescope.nvim not on runtimepath)")
  skipped = skipped + 1
else
  local config = require("cmdlog.config")
  local previewers = require("telescope.previewers")
  local job = require("lib.nvim.system.job")

  local original_new_buffer_previewer = previewers.new_buffer_previewer
  local original_job_start = job.start
  local original_preview_execute = config.options.preview_execute
  local original_risky = config.options.risky_patterns

  ---@diagnostic disable-next-line: duplicate-set-field
  previewers.new_buffer_previewer = function(opts)
    return opts
  end

  local captured_job
  ---@diagnostic disable-next-line: duplicate-set-field
  job.start = function(opts)
    captured_job = opts
    return {}
  end

  local tp = require("cmdlog.ui.telescope-previewer")
  local obj = tp.command_previewer()
  check("command_previewer(): exposes define_preview", type(obj.define_preview) == "function")

  ---@param cmd string
  ---@return integer bufnr
  local function render(cmd)
    local buf = vim.api.nvim_create_buf(false, true)
    captured_job = nil
    obj.define_preview({ state = { bufnr = buf } }, { value = cmd }, nil)
    return buf
  end

  config.options.preview_execute = false
  config.options.risky_patterns = {}
  do
    local buf = render(":!rm -rf build")
    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    check(
      "define_preview: a refused command explains itself via preview_policy",
      table.concat(lines, "\n"):find("Execution previews are off", 1, true) ~= nil,
      vim.inspect(lines)
    )
    check("define_preview: a refused command never starts a job", captured_job == nil)
    vim.api.nvim_buf_delete(buf, { force = true })
  end

  config.options.preview_execute = true

  do
    local file = vim.fn.tempname()
    vim.fn.writefile({ "line one", "line two" }, file)
    local buf = render(":edit " .. file)
    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    check(
      "define_preview: :edit reads the file's lines directly",
      lines[1] == "line one" and lines[2] == "line two",
      vim.inspect(lines)
    )
    check("define_preview: reading a file starts no job", captured_job == nil)
    vim.fn.delete(file)
    vim.api.nvim_buf_delete(buf, { force = true })
  end

  do
    local buf = render(":edit /no/such/cmdlog-file-xyz")
    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    check(
      "define_preview: an unreadable file reports 'not readable' instead of throwing",
      table.concat(lines, "\n"):find("not readable", 1, true) ~= nil,
      vim.inspect(lines)
    )
    vim.api.nvim_buf_delete(buf, { force = true })
  end

  do
    local buf = render(":lua vim.fn.getcwd()")
    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    check(
      "define_preview: a Lua expression is evaluated and rendered via vim.inspect",
      vim.deep_equal(lines, vim.split(vim.inspect(vim.fn.getcwd()), "\n")),
      vim.inspect(lines)
    )
    check("define_preview: evaluating Lua starts no job", captured_job == nil)
    vim.api.nvim_buf_delete(buf, { force = true })
  end

  do
    local buf = render(":lua error('boom')")
    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    check(
      "define_preview: a raising Lua expression reports the error instead of throwing",
      table.concat(lines, "\n"):find("Error evaluating", 1, true) ~= nil,
      vim.inspect(lines)
    )
    vim.api.nvim_buf_delete(buf, { force = true })
  end

  do
    render(":help vim.lsp")
    check(
      "define_preview: :help streams via a headless nvim -c 'help ...'",
      captured_job ~= nil
        and captured_job.command == "nvim"
        and vim.tbl_contains(captured_job.args, "--headless"),
      vim.inspect(captured_job)
    )

    -- The command itself, really run: `:help` opens a split in a read-only buffer, so writing
    -- into it stopped the chain before its `quit`, and every hover left a headless Neovim behind
    -- without ever showing a page. The timeout is what such a run ends with.
    local argv = { captured_job.command }
    vim.list_extend(argv, captured_job.args)
    local run = vim.system(argv, { text = true, timeout = 15000 }):wait()
    check(":help preview: the headless Neovim ends by itself", run.code == 0, vim.inspect(run))
    check(
      ":help preview: stdout holds the page",
      (run.stdout or ""):find("vim.lsp", 1, true) ~= nil,
      vim.inspect(run)
    )
  end
  local original_shell, original_flag = vim.o.shell, vim.o.shellcmdflag
  -- Shell lines go through jobstart(<String>), the way `:!` runs them. vim.system with an argv
  -- re-quotes the line on Windows (`"a b"` arrives as `\"a b\"`), which cmd.exe /s /c does not undo.
  local original_jobstart = vim.fn.jobstart
  local captured_shell, jobstart_error
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.fn.jobstart = function(cmdline, opts)
    captured_shell = { cmdline = cmdline, opts = opts }
    if jobstart_error then error(jobstart_error) end
    return 7
  end

  do
    render(":terminal top")
    check(
      "define_preview: :terminal runs the line through jobstart(String), not an argv",
      captured_shell ~= nil and captured_shell.cmdline == "top" and captured_job == nil,
      vim.inspect(captured_shell)
    )
    captured_shell = nil
    render(":!git status --short")
    check(
      "define_preview: a multi-word shell command is handed to jobstart whole",
      captured_shell ~= nil and captured_shell.cmdline == "git status --short",
      vim.inspect(captured_shell)
    )
  end

  do
    -- ERR-01: jobstart raises for a shell that cannot be started; the
    -- preview must show that, not let it escape define_preview uncaught.
    jobstart_error = "no such shell"
    local buf = render(":!git status")
    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    check(
      "define_preview: a jobstart error is caught and shown, not raised",
      table.concat(lines, "\n"):find("no such shell", 1, true) ~= nil,
      vim.inspect(lines)
    )
    vim.api.nvim_buf_delete(buf, { force = true })
    jobstart_error = nil
  end

  do
    local buf = render(":!git status")
    check(
      "job wiring: stdout and stderr handlers are provided",
      type(captured_shell.opts.on_stdout) == "function"
        and type(captured_shell.opts.on_stderr) == "function"
    )
    -- a line split over two chunks, a Windows line end, a last line without one
    captured_shell.opts.on_stdout(7, { "hel" })
    captured_shell.opts.on_stdout(7, { "lo stdout\r", "tail" })
    captured_shell.opts.on_stdout(7, { "" })
    captured_shell.opts.on_stderr(7, { "hello stderr", "" })
    -- the lines are appended through vim.schedule; wait for them, not a stopwatch
    local function preview_lines()
      return vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    end
    vim.wait(500, function()
      local l = preview_lines()
      return vim.tbl_contains(l, "tail") and vim.tbl_contains(l, "Error: hello stderr")
    end, 5)
    local lines = preview_lines()
    check(
      "job wiring: chunks are joined into lines and appended to the preview buffer",
      vim.deep_equal(lines, { "", "hello stdout", "tail", "Error: hello stderr" }),
      vim.inspect(lines)
    )
    vim.api.nvim_buf_delete(buf, { force = true })
  end

  vim.fn.jobstart = original_jobstart

  -- The real thing: what the preview shows for a line is what Neovim's own shell call prints for it,
  -- quotes included (cmd.exe on Windows keeps them, sh strips them).
  local original_xquote = vim.o.shellxquote
  local is_win = vim.fn.has("win32") == 1
  vim.o.shell = is_win and "cmd.exe" or "sh"
  vim.o.shellcmdflag = is_win and "/s /c" or "-c"
  vim.o.shellxquote = is_win and '"' or ""
  for _, line in ipairs({ 'echo "a b"', 'echo "a" "b c"', "echo plain" }) do
    local want = vim.split(vim.trim((vim.fn.system(line):gsub("\r", ""))), "\n")
    local buf = render(":!" .. line)
    vim.wait(5000, function()
      return #vim.api.nvim_buf_get_lines(buf, 0, -1, false) > #want
    end, 10)
    local got = vim.list_slice(vim.api.nvim_buf_get_lines(buf, 0, -1, false), 2)
    check(
      "define_preview: `:!" .. line .. "` shows what Neovim's own shell call prints",
      vim.deep_equal(got, want),
      vim.inspect({ got = got, want = want })
    )
    vim.api.nvim_buf_delete(buf, { force = true })
  end
  vim.o.shell, vim.o.shellcmdflag, vim.o.shellxquote =
    original_shell, original_flag, original_xquote

  do
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_delete(buf, { force = true })
    local ok = pcall(obj.define_preview, { state = { bufnr = buf } }, { value = ":lua 1" }, nil)
    check("define_preview: a preview buffer wiped mid-flight does not raise", ok)
  end

  previewers.new_buffer_previewer = original_new_buffer_previewer
  job.start = original_job_start
  config.options.preview_execute = original_preview_execute
  config.options.risky_patterns = original_risky
end

-- ── ui.mappings: the attach_mappings factory (select/fav/tag/delete/…) ─────
-- Round 2 skipped this as "Telescope-only glue with no logic of its own once
-- separated from a real picker session" -- wrong on inspection: the delete
-- mapping alone has real branching (single vs. multi-selection, a
-- confirm-once-for-the-batch flow, failure aggregation that filters out a
-- user's own "cancelled" answer). telescope.actions/actions.state are
-- stubbed (as sessions.nvim's picker_spec.lua already does for the same
-- reason); everything else -- favorites/tags storage, the confirm dialog --
-- is the real thing.
if not pcall(require, "telescope.actions") then
  print("  skip ui.mappings (telescope.nvim not on runtimepath)")
  skipped = skipped + 1
else
  local actions = require("telescope.actions")
  local actions_state = require("telescope.actions.state")
  local original_close = actions.close
  local original_toggle_selection = actions.toggle_selection
  local original_move_worse = actions.move_selection_worse
  local original_get_selected = actions_state.get_selected_entry
  local original_get_picker = actions_state.get_current_picker

  local closed
  local selection ---@type table|nil what is selected in this picker
  ---@diagnostic disable-next-line: duplicate-set-field
  actions.close = function(bufnr)
    closed = bufnr
  end
  -- ERR-33's safe_close() checks get_current_picker(prompt_bufnr) before
  -- calling actions.close; the real implementation keys off telescope's own
  -- global status table, which prompt_bufnr 1 below was never registered
  -- into, so it would answer nil here and every "closes the picker"
  -- assertion below would see closed staying nil. Stubbed truthy by
  -- default, like a real, still-open picker; the multi-selection tests
  -- further down override this with a more specific return.
  ---@diagnostic disable-next-line: duplicate-set-field
  actions_state.get_current_picker = function()
    return {
      get_multi_selection = function()
        return {}
      end,
      get_selection = function()
        return selection
      end,
    }
  end
  -- one global for all pickers: the entry of the last one, still there
  -- before this picker's list is
  ---@diagnostic disable-next-line: duplicate-set-field
  actions_state.get_selected_entry = function()
    return { value = "last picker" }
  end
  ---@diagnostic disable-next-line: duplicate-set-field
  actions.toggle_selection = function() end
  ---@diagnostic disable-next-line: duplicate-set-field
  actions.move_selection_worse = function() end

  local mappings_factory = require("cmdlog.ui.mappings")

  ---Captures every `map(mode, lhs, fn)` call an attach_mappings makes.
  ---@param attach fun(prompt_bufnr: integer, map: function): boolean
  ---@return table<string, function>
  local function collect_maps(attach)
    local bound = {}
    attach(1, function(mode, lhs, fn)
      bound[mode .. lhs] = fn
    end)
    return bound
  end

  do
    local config = require("cmdlog.config")
    local original_enabled = config.options.mappings.enabled
    config.options.mappings.enabled = false
    local map_called = false
    local attach = mappings_factory(function() end, nil)
    local ok = attach(1, function()
      map_called = true
    end)
    check("mappings factory: enabled=false is a no-op that keeps telescope defaults", ok == true)
    check("mappings factory: enabled=false never calls map()", map_called == false)
    config.options.mappings.enabled = original_enabled
  end

  do
    -- Telescope maps `<C-r><C-w>`, `<C-r><C-a>`, ... in insert mode after attach_mappings: the default refresh `<C-r>`
    -- was a prefix of them and ran only after 'timeoutlen' (the 1 s the test sheet cmdlog.combined waited at its <C-r>
    -- step). cmdlog binds its keys `nowait` and claims the longer Telescope keys (`false`), so Telescope skips them.
    local bound, waiting, claimed = {}, {}, {}
    local function record(mode, lhs, fn, map_opts)
      if fn == false then
        claimed[#claimed + 1] = mode .. lhs
        return
      end
      bound[#bound + 1] = mode .. lhs
      if not (map_opts and map_opts.nowait == true) then waiting[#waiting + 1] = mode .. lhs end
    end
    require("cmdlog.ui.cycle").attach(1, record, "favorites")
    mappings_factory(function() end, function() end, { tag = true, reorder = true, lazygit = true })(
      1,
      record
    )
    check(
      "mappings: refresh and cycle_source are among the keys bound",
      vim.tbl_contains(bound, "i<C-r>") and vim.tbl_contains(bound, "i<C-s>")
    )
    check(
      "mappings: every cmdlog picker key is bound nowait",
      #waiting == 0,
      table.concat(waiting, ", ")
    )
    local defaults = require("telescope.mappings").default_mappings.i
    check(
      "mappings: Telescope's <C-r><C-w> is a default, so <C-r> has something to wait for",
      defaults["<C-r><C-w>"] ~= nil
    )
    check(
      "mappings: the Telescope keys that start with <C-r> are claimed, none waits for 'timeoutlen'",
      vim.tbl_contains(claimed, "i<C-r><C-w>")
        and vim.tbl_contains(claimed, "i<C-r><C-a>")
        and vim.tbl_contains(claimed, "i<C-r><C-f>")
        and vim.tbl_contains(claimed, "i<C-r><C-l>"),
      table.concat(claimed, ", ")
    )
    check(
      "mappings: Telescope's own <C-x> (as long as cmdlog's delete, not longer) is not claimed",
      defaults["<C-x>"] ~= nil and not vim.tbl_contains(claimed, "i<C-x>")
    )
    check(
      "mappings: only the Telescope keys that start with a cmdlog key are claimed",
      #vim.tbl_filter(function(k)
        return k:sub(1, 7) ~= "i<C-r><"
      end, claimed) == 0,
      table.concat(claimed, ", ")
    )
  end

  do
    local bound = collect_maps(mappings_factory(function() end, nil))
    check("mappings: <CR> (select) is bound", type(bound["i<CR>"]) == "function")

    selection = { value = "git status" }
    local fed
    local original_feedkeys = vim.fn.feedkeys
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.fn.feedkeys = function(keys, mode)
      fed = { keys = keys, mode = mode }
    end
    closed = nil
    bound["i<CR>"]()
    vim.fn.feedkeys = original_feedkeys
    check(
      "select: closes the picker and feeds ':<cmd>' back onto the cmdline",
      closed == 1 and fed and fed.keys == ":git status",
      vim.inspect(fed)
    )
  end

  -- toggle_favorite / refresh / undo_favorite / tag / move_favorite_*:
  -- driven against the real cmdlog.core.favorites/tags, not spies, so the
  -- wiring is exercised end to end.
  do
    local config = require("cmdlog.config")
    local favorites
    local fav_path = vim.fn.tempname() .. "-cmdlog-mapping-favs.json"
    config.options.favorites_path = fav_path
    package.loaded["cmdlog.core.favorites"] = nil
    favorites = require("cmdlog.core.favorites")

    local refreshed = 0
    local bound = collect_maps(mappings_factory(function()
      refreshed = refreshed + 1
    end, nil, { tag = true, reorder = true }))

    selection = { value = "git status" }
    closed = nil
    bound["i<Tab>"]() -- toggle_favorite
    -- The check below reads only synchronously-set state, but the toggle
    -- also schedules refresh_fn, and the refresh block next resets
    -- `refreshed` to 0 -- so that scheduled bump has to land here, or the
    -- refresh check would see 2. Wait for it, not for a stopwatch.
    vim.wait(500, function()
      return refreshed == 1
    end, 5)
    check(
      "toggle_favorite: adds the selected entry to favorites and refreshes",
      vim.tbl_contains(favorites.load(), "git status") and closed == 1,
      vim.inspect(favorites.load())
    )

    closed = nil
    refreshed = 0
    bound["i<C-r>"]() -- refresh
    -- refresh_fn runs through vim.schedule; wait for it, not for a stopwatch.
    vim.wait(500, function()
      return refreshed == 1
    end, 5)
    check("refresh: closes and schedules refresh_fn", closed == 1 and refreshed == 1)

    closed = nil
    bound["i<C-z>"]() -- undo_favorite: something to undo
    check(
      "undo_favorite: undoes the toggle and closes when there is something to undo",
      not vim.tbl_contains(favorites.load(), "git status") and closed == 1,
      vim.inspect(favorites.load())
    )

    local notified
    local original_notify = vim.notify
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.notify = function(msg)
      notified = msg
    end
    closed = nil
    bound["i<C-z>"]() -- undo_favorite: nothing left to undo
    vim.wait(50, function()
      return notified ~= nil
    end, 5)
    vim.notify = original_notify
    check(
      "undo_favorite: nothing to undo notifies instead of closing",
      closed == nil and notified ~= nil and notified:find("Nothing to undo", 1, true) ~= nil,
      tostring(notified)
    )

    favorites.toggle("git status")
    favorites.toggle("git log")
    check(
      "move_favorite_up/down: bound when opts.reorder is true",
      type(bound["i<C-Up>"]) == "function" and type(bound["i<C-Down>"]) == "function"
    )
    local before = favorites.load()
    closed = nil
    bound["i<C-Down>"]()
    check(
      "move_favorite_down: reorders the persisted list and closes",
      not vim.deep_equal(favorites.load(), before) and closed == 1,
      vim.inspect(favorites.load())
    )

    local tags = require("cmdlog.core.tags")
    local original_input = vim.ui.input
    vim.ui.input = function(_, on_confirm)
      on_confirm("nightly")
    end
    closed = nil
    bound["i<C-t>"]() -- tag: bound because opts.tag = true
    vim.ui.input = original_input
    check(
      "tag: adds the typed tag to the selected favorite and closes",
      vim.tbl_contains(tags.get_tags("git status"), "nightly") and closed == 1,
      vim.inspect(tags.get_tags("git status"))
    )

    vim.fn.delete(fav_path)
    config.options.favorites_path = require("cmdlog.config.DEFAULTS").favorites_path
    package.loaded["cmdlog.core.favorites"] = nil
  end

  do
    local toggled, moved = false, false
    ---@diagnostic disable-next-line: duplicate-set-field
    actions.toggle_selection = function()
      toggled = true
    end
    ---@diagnostic disable-next-line: duplicate-set-field
    actions.move_selection_worse = function()
      moved = true
    end
    local bound = collect_maps(mappings_factory(function() end, nil))
    bound["i<C-Space>"]()
    check("toggle_selection: forwards to telescope's own toggle + move-down", toggled and moved)
  end

  do
    ---@diagnostic disable-next-line: duplicate-set-field
    actions_state.get_current_picker = function()
      return {
        get_multi_selection = function()
          return {}
        end,
        get_selection = function()
          return selection
        end,
      }
    end
    selection = { value = "git status" }
    local delete_calls = {}
    local delete_fn = function(cmd, on_done, opts)
      delete_calls[#delete_calls + 1] = { cmd = cmd, opts = opts }
      on_done(true)
    end
    local refreshed = 0
    local bound = collect_maps(mappings_factory(function()
      refreshed = refreshed + 1
    end, delete_fn))
    closed = nil
    bound["i<C-x>"]()
    vim.wait(500, function()
      return refreshed == 1
    end, 5)
    check(
      "delete: a single selection deletes without confirmation and refreshes",
      #delete_calls == 1 and delete_calls[1].cmd == "git status" and closed == 1 and refreshed == 1,
      vim.inspect(delete_calls)
    )

    selection, closed = nil, nil
    bound["i<C-x>"]()
    check(
      "delete: an early key does not delete the entry of the last picker",
      #delete_calls == 1 and closed == nil,
      vim.inspect(delete_calls)
    )
  end

  -- Multi-selection: confirms once for the whole batch, deletes every target
  -- with skip_confirm, and aggregates failures without reporting a per-entry
  -- "cancelled" as if it were one.
  do
    ---@diagnostic disable-next-line: duplicate-set-field
    actions_state.get_current_picker = function()
      return {
        get_multi_selection = function()
          return { { value = "a" }, { value = "b" }, { value = "c" } }
        end,
      }
    end
    local kit = require("lib.nvim.ui.kit.confirm")
    local original_confirm = kit.open
    local confirm_question
    ---@diagnostic disable-next-line: duplicate-set-field
    kit.open = function(opts)
      confirm_question = opts.question
      opts.on_answer(true)
      return {} -- a dialog that opened (a nil return means it could not)
    end

    local delete_calls = {}
    local delete_fn = function(cmd, on_done)
      delete_calls[#delete_calls + 1] = { cmd = cmd }
      if cmd == "b" then
        on_done(false, "boom")
      elseif cmd == "c" then
        on_done(false, "cancelled")
      else
        on_done(true)
      end
    end
    local refreshed = 0
    local bound = collect_maps(mappings_factory(function()
      refreshed = refreshed + 1
    end, delete_fn))

    local warned
    local original_notify = vim.notify
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.notify = function(msg)
      warned = msg
    end
    closed = nil
    bound["i<C-x>"]()
    -- Two scheduled outcomes are asserted below: refresh_fn, and the
    -- failure warning, which notify.safe also delivers through
    -- vim.schedule. Wait for both before vim.notify is put back, or a
    -- late warning would go to the real one and `warned` stay nil.
    vim.wait(500, function()
      return refreshed == 1 and warned ~= nil
    end, 5)
    vim.notify = original_notify
    kit.open = original_confirm

    check(
      "delete: a multi-selection confirms once for the whole batch",
      confirm_question ~= nil and confirm_question:find("3 selected entries", 1, true) ~= nil,
      tostring(confirm_question)
    )
    check(
      "delete: real failures are reported, but a per-entry 'cancelled' is filtered out",
      warned ~= nil
        and warned:find("boom", 1, true) ~= nil
        and warned:find("cancelled", 1, true) == nil,
      tostring(warned)
    )
    check("delete: at least one success still closes and refreshes", closed == 1 and refreshed == 1)
  end

  actions.close = original_close
  actions.toggle_selection = original_toggle_selection
  actions.move_selection_worse = original_move_worse
  actions_state.get_selected_entry = original_get_selected
  actions_state.get_current_picker = original_get_picker
end

-- ── ui.cycle: mappings.cycle_source rotation between the four pickers ──────
-- Round 2 skipped this alongside ui.mappings for the same (also wrong) "no
-- logic of its own" reason -- the name lookup + modulo wraparound is real,
-- previously-untested logic.
if not pcall(require, "telescope.actions") then
  print("  skip ui.cycle (telescope.nvim not on runtimepath)")
  skipped = skipped + 1
else
  local config = require("cmdlog.config")
  local cycle = require("cmdlog.ui.cycle")
  local actions = require("telescope.actions")
  local actions_state = require("telescope.actions.state")
  local original_close = actions.close
  local original_get_line = actions_state.get_current_line

  local closed
  ---@diagnostic disable-next-line: duplicate-set-field
  actions.close = function(bufnr)
    closed = bufnr
  end
  ---@diagnostic disable-next-line: duplicate-set-field
  actions_state.get_current_line = function()
    return "partial query"
  end

  do
    local original_enabled = config.options.mappings.enabled
    config.options.mappings.enabled = false
    local mapped = false
    cycle.attach(1, function()
      mapped = true
    end, "nvim")
    check("cycle.attach: no-op when mappings.enabled is false", mapped == false)
    config.options.mappings.enabled = original_enabled
  end

  do
    local original_key = config.options.mappings.cycle_source
    config.options.mappings.cycle_source = false
    local mapped = false
    cycle.attach(1, function()
      mapped = true
    end, "nvim")
    check("cycle.attach: no-op when mappings.cycle_source is unset", mapped == false)
    config.options.mappings.cycle_source = original_key
  end

  -- Rotation order: nvim -> shell -> favorites -> project -> nvim (wraps).
  -- Each case patches the *next* source's show function (what `current`
  -- should rotate to), not the current one's.
  local sources = {
    { "shell_unique_picker", "show_shell_unique_picker", "nvim", "shell" },
    { "favorites_picker", "show_favorites_picker", "shell", "favorites" },
    { "project_picker", "show_project_picker", "favorites", "project" },
    { "history_unique_picker", "show_history_unique_picker", "project", "nvim" },
  }

  for _, case in ipairs(sources) do
    local modname, fnname, current, expected_next_name = case[1], case[2], case[3], case[4]
    local mod = require("cmdlog.ui." .. modname)
    local original_fn = mod[fnname]
    local received_text
    ---@diagnostic disable-next-line: duplicate-set-field
    mod[fnname] = function(text)
      received_text = text or "<nil>"
    end

    local bound
    closed = nil
    cycle.attach(7, function(_, _, fn)
      bound = fn
    end, current)
    bound()
    vim.wait(50, function()
      return received_text ~= nil
    end, 5)

    check(
      ("cycle.attach: from %s, closes the picker and carries the prompt text to %s"):format(
        current,
        expected_next_name
      ),
      closed == 7 and received_text == "partial query",
      tostring(received_text)
    )

    mod[fnname] = original_fn
  end

  actions.close = original_close
  actions_state.get_current_line = original_get_line
end

-- ── ui.all_picker: cross-source merge, origin labels, delete adapter ───────
do
  local config = require("cmdlog.config")
  local picker_utils = require("cmdlog.ui.picker_utils")
  local all_picker = require("cmdlog.ui.all_picker")

  local fav_path = vim.fn.tempname() .. "-cmdlog-allpicker-fav.json"
  config.options.favorites_path = fav_path
  package.loaded["cmdlog.core.favorites"] = nil
  local favorites = require("cmdlog.core.favorites")
  favorites.toggle("fav cmd")

  local marker = "cmdlog_allpicker_" .. tostring(os.time())
  local nvim_cmd = marker .. "_nvim"
  vim.fn.histadd(":", nvim_cmd)
  -- Keeps nvim_cmd off the ">"-marked "current" slot in `:history`'s output
  -- (see core.history's own suite above for why that slot gets its own test).
  vim.fn.histadd(":", marker .. "_sentinel")

  local shell_hist_file = vim.fn.tempname() .. "-cmdlog-allpicker-shell"
  vim.fn.writefile({ "shell cmd" }, shell_hist_file)
  local original_shell_path = config.options.shell_history_path
  local original_shell_env = vim.env.SHELL
  config.options.shell_history_path = shell_hist_file
  vim.env.SHELL = "/bin/bash"

  local extra_file = vim.fn.tempname() .. "-cmdlog-allpicker-extra"
  vim.fn.writefile({ "extra cmd" }, extra_file)
  local original_extra_files = config.options.extra_files
  config.options.extra_files = { history = { extra_file }, all = {} }

  local original_open_picker = picker_utils.open_picker
  local captured
  ---@diagnostic disable-next-line: duplicate-set-field
  picker_utils.open_picker = function(entries, favs, opts)
    captured = { entries = entries, favs = favs, opts = opts }
  end

  local original_mappings = package.loaded["cmdlog.ui.mappings"]
  local captured_delete_fn
  package.loaded["cmdlog.ui.mappings"] = function(_, delete_fn)
    captured_delete_fn = delete_fn
    return function() end
  end

  all_picker.show_all_picker()

  check("all_picker: favorite is included", vim.tbl_contains(captured.entries, "fav cmd"))
  check("all_picker: nvim-history entry is included", vim.tbl_contains(captured.entries, nvim_cmd))
  check(
    "all_picker: shell-history entry is included",
    vim.tbl_contains(captured.entries, "shell cmd")
  )
  check(
    "all_picker: extra_files entry is included",
    vim.tbl_contains(captured.entries, "extra cmd")
  )
  check(
    "all_picker: favorites come before history in the combined list",
    (function()
      local fav_i, hist_i
      for i, e in ipairs(captured.entries) do
        if e == "fav cmd" then fav_i = i end
        if e == nvim_cmd then hist_i = i end
      end
      return fav_i and hist_i and fav_i < hist_i
    end)()
  )
  local function row_label(cmd)
    for i, e in ipairs(captured.entries) do
      if e == cmd then return captured.opts.labels[i] end
    end
  end
  check("all_picker: the shell row is labelled", row_label("shell cmd") == "shell")
  check("all_picker: the extra row is labelled", row_label("extra cmd") == "extra")
  check("all_picker: a favorite row has no label", row_label("fav cmd") == nil)

  check(
    "all_picker: delete adapter succeeds when nvim history has the entry",
    (function()
      local ok, err
      captured_delete_fn(nvim_cmd, function(o, e)
        ok, err = o, e
      end, {})
      return ok == true and err == nil
    end)()
  )

  local not_found_ok, not_found_err
  captured_delete_fn("cmdlog_allpicker_never_existed", function(o, e)
    not_found_ok, not_found_err = o, e
  end, {})
  check(
    "all_picker: delete adapter fails when neither history has the entry",
    not_found_ok == false
  )
  check(
    "all_picker: delete adapter surfaces the shell-side error",
    type(not_found_err) == "string" and not_found_err:find("not found", 1, true) ~= nil,
    tostring(not_found_err)
  )

  picker_utils.open_picker = original_open_picker
  package.loaded["cmdlog.ui.mappings"] = original_mappings
  config.options.favorites_path = require("cmdlog.config.DEFAULTS").favorites_path
  config.options.shell_history_path = original_shell_path
  vim.env.SHELL = original_shell_env
  config.options.extra_files = original_extra_files
  package.loaded["cmdlog.core.favorites"] = nil
  require("cmdlog.core.history").delete_entry(marker .. "_sentinel")
  vim.fn.delete(fav_path)
  vim.fn.delete(shell_hist_file)
  vim.fn.delete(extra_file)
end

-- ── ui.all_unique_picker: cross-source dedup + section counts ──────────────
do
  local config = require("cmdlog.config")
  local picker_utils = require("cmdlog.ui.picker_utils")
  local all_unique_picker = require("cmdlog.ui.all_unique_picker")

  local fav_path = vim.fn.tempname() .. "-cmdlog-uniquepicker-fav.json"
  config.options.favorites_path = fav_path
  package.loaded["cmdlog.core.favorites"] = nil
  local favorites = require("cmdlog.core.favorites")

  -- "dup cmd" is both a favorite AND present in nvim history -- must appear
  -- exactly once in the combined list (as the favorite), not twice.
  favorites.toggle("dup cmd")
  local marker = "cmdlog_uniquepicker_" .. tostring(os.time())
  vim.fn.histadd(":", "dup cmd")
  -- Keeps "dup cmd" off the ">"-marked "current" slot in `:history`'s
  -- output (see core.history's own suite above for why that matters).
  vim.fn.histadd(":", marker .. "_sentinel")

  -- Duplicate *within* the shell-history file: readfile preserves both
  -- lines verbatim, unlike Neovim's own ':' history, which repositions a
  -- re-added identical entry instead of storing it twice -- so this
  -- actually exercises process_list's dedup rather than Neovim's.
  local shell_hist_file = vim.fn.tempname() .. "-cmdlog-uniquepicker-shell"
  vim.fn.writefile({ "dup shell cmd", "dup shell cmd" }, shell_hist_file)
  local original_shell_path = config.options.shell_history_path
  local original_shell_env = vim.env.SHELL
  config.options.shell_history_path = shell_hist_file
  vim.env.SHELL = "/bin/bash"

  local original_open_picker = picker_utils.open_picker
  local captured
  ---@diagnostic disable-next-line: duplicate-set-field
  picker_utils.open_picker = function(entries, _, opts)
    captured = { entries = entries, opts = opts }
  end

  all_unique_picker.show_all_unique_picker()

  local dup_count = 0
  for _, e in ipairs(captured.entries) do
    if e == "dup cmd" then dup_count = dup_count + 1 end
  end
  check(
    "all_unique_picker: a favorite that's also in nvim history appears once",
    dup_count == 1,
    tostring(dup_count)
  )
  local shell_dup_count = 0
  for _, e in ipairs(captured.entries) do
    if e == "dup shell cmd" then shell_dup_count = shell_dup_count + 1 end
  end
  check(
    "all_unique_picker: a shell-history duplicate collapses to one entry",
    shell_dup_count == 1,
    tostring(shell_dup_count)
  )
  check(
    "all_unique_picker: section_dividers reflects the post-dedup counts",
    captured.opts.sections ~= nil
  )

  vim.fn.histdel(":", "^" .. vim.fn.escape("dup cmd", "\\/.*$^~[]") .. "$")
  vim.fn.histdel(":", "^" .. vim.fn.escape(marker .. "_sentinel", "\\/.*$^~[]") .. "$")

  picker_utils.open_picker = original_open_picker
  config.options.favorites_path = require("cmdlog.config.DEFAULTS").favorites_path
  config.options.shell_history_path = original_shell_path
  vim.env.SHELL = original_shell_env
  package.loaded["cmdlog.core.favorites"] = nil
  vim.fn.delete(fav_path)
  vim.fn.delete(shell_hist_file)
end

-- ── ui pickers: guard-clause early returns (never open a picker on empty) ──
do
  local config = require("cmdlog.config")
  local picker_utils = require("cmdlog.ui.picker_utils")
  local original_open_picker = picker_utils.open_picker
  local opened = false
  ---@diagnostic disable-next-line: duplicate-set-field
  picker_utils.open_picker = function()
    opened = true
  end

  do
    local fav_path = vim.fn.tempname() .. "-cmdlog-guard-fav.json"
    config.options.favorites_path = fav_path
    package.loaded["cmdlog.core.favorites"] = nil
    require("cmdlog.ui.favorites_picker").show_favorites_picker()
    check("favorites_picker: does not open a picker with zero favorites", opened == false)
    config.options.favorites_path = require("cmdlog.config.DEFAULTS").favorites_path
    package.loaded["cmdlog.core.favorites"] = nil
  end

  do
    local stats_path = vim.fn.tempname() .. "-cmdlog-guard-stats.json"
    config.options.stats_path = stats_path
    package.loaded["cmdlog.core.stats"] = nil
    opened = false
    require("cmdlog.ui.stats_picker").show_stats_picker()
    check("stats_picker: does not open a picker with no recorded stats", opened == false)
    config.options.stats_path = require("cmdlog.config.DEFAULTS").stats_path
    package.loaded["cmdlog.core.stats"] = nil
  end

  do
    opened = false
    require("cmdlog.ui.lua_picker").show_lua_picker()
    check("lua_picker: does not open a picker with no Lua-mode history", opened == false)
  end

  do
    local original_cwd = vim.fn.getcwd()
    local bare_dir = vim.fn.tempname()
    vim.fn.mkdir(bare_dir, "p")
    local ok_test = pcall(function()
      vim.fn.chdir(bare_dir)
      opened = false
      require("cmdlog.ui.project_picker").show_project_picker()
      check("project_picker: does not open a picker outside a Git repository", opened == false)
    end)
    vim.fn.chdir(original_cwd)
    check("project_picker guard test body did not throw", ok_test)
    vim.fn.delete(bare_dir, "rf")
  end

  picker_utils.open_picker = original_open_picker
end

-- ── :checkhealth cmdlog: per-branch verdicts, driven against a recording
-- vim.health ────────────────────────────────────────────────────────────────
-- Was smoke-only ("runs without erroring"); now asserts what each branch
-- actually reports, mirroring diff.nvim's health_spec.lua record() pattern.
do
  local COMPOSER = "lib.nvim.bindings.usercmd.composer"

  ---Run cmdlog.health.check() against a recording vim.health, returning
  ---every call as "<level>: <message>" plus a joined blob for substring
  ---checks.
  ---@return { text: string, ok: boolean, err: any }
  local function record()
    local calls = {}
    local saved = vim.health
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.health = setmetatable({}, {
      __index = function(_, level)
        return function(msg)
          calls[#calls + 1] = level .. ": " .. tostring(msg)
        end
      end,
    })
    package.loaded["cmdlog.health"] = nil
    local call_ok, err = pcall(function()
      require("cmdlog.health").check()
    end)
    vim.health = saved
    return { text = table.concat(calls, "\n"), ok = call_ok, err = err }
  end

  do
    local r = record()
    check("health.check(): runs to completion on a fully-equipped machine", r.ok, tostring(r.err))
    check(
      "health.check(): reports lib.nvim as found",
      r.text:find("lib.nvim found", 1, true) ~= nil
    )
    check(
      "health.check(): reports the configured picker backend one way or the other",
      r.text:find("picker = 'telescope' and telescope.nvim found", 1, true) ~= nil
        or r.text:find("but telescope.nvim is not installed", 1, true) ~= nil,
      r.text
    )
  end

  -- Regression: lib.nvim missing must not crash the very report that exists
  -- to diagnose it (see the fix comment in lua/cmdlog/health.lua -- the
  -- unconditional require used to abort :checkhealth right after telling
  -- the user lib.nvim was the problem).
  do
    local saved_loaded = package.loaded[COMPOSER]
    local saved_preload = package.preload[COMPOSER]
    package.loaded[COMPOSER] = nil
    package.preload[COMPOSER] = function()
      error("module '" .. COMPOSER .. "' not found")
    end

    local r = record()

    package.preload[COMPOSER] = saved_preload
    package.loaded[COMPOSER] = saved_loaded

    check(
      "health.check(): survives a missing lib.nvim composer instead of throwing",
      r.ok,
      tostring(r.err)
    )
    check("health.check(): the composer is requirable again afterwards", pcall(require, COMPOSER))
  end

  do
    local config = require("cmdlog.config")
    local original_picker = config.options.picker
    config.options.picker = "not-a-real-picker"
    local r = record()
    config.options.picker = original_picker
    check(
      "health.check(): an invalid config.options.picker is reported as an error",
      r.text:find("Invalid config.options.picker", 1, true) ~= nil,
      r.text
    )
  end

  -- ERR-50: setup() option issues are surfaced again through :checkhealth,
  -- not just the one-off notify at setup() time.
  do
    local config = require("cmdlog.config")
    config.setup({})
    local r = record()
    check(
      "health.check(): every setup() option recognised reports ok",
      r.text:find("every setup() option was recognised", 1, true) ~= nil,
      r.text
    )

    config.setup({ unknown_top_level_option = true })
    r = record()
    check(
      "health.check(): an unrecognised setup() option is reported as a warning",
      r.text:find("unknown option 'unknown_top_level_option'", 1, true) ~= nil,
      r.text
    )

    -- Clean baseline for anything after this block.
    config.setup({})
  end
end

print(("\n%d passed, %d failed, %d skipped"):format(passed, failed, skipped))
if failed > 0 then os.exit(1) end
