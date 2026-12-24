-- Live check: `:checkhealth cmdlog` with the defaults (task cmdlog.nvim/testblatt-bindings-checkliste; the setup
-- section of ALL/manual-test-checklists/cmdlog.md). Here the file is the sandbox's, named through
-- `shell_history_path`; the probe below %APPDATA% with SHELL unset is cmdlog-health-windows.
return {
  id = "cmdlog.health",
  -- under load (a busy machine) the child answers 15 to 30 times slower (`_G.ready()` took up to 3.3 s under 24 busy
  -- loops): every wait, lua, settle and expect gets 15 s instead of 2 s, 10 s and a few hundred ms
  limits = { wait = 15000, lua = 15000, settle = 15000, expect = 15000 },
  title = "cmdlog.nvim: :checkhealth names Neovim, lib.nvim, the picker, the options and the shell history",
  task = "cmdlog.nvim/manual-checklist-run",
  sizes = { { rows = 40, cols = 160 } },
  requires = {
    { lua = [[pcall(require, "telescope")]], reason = "telescope.nvim is not on the runtimepath" },
  },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
      _G.boot({}, { "git status" })]],
    },
    -- checkhealth computes before it returns (several seconds, past the 10 s RPC limit under load): a step with a
    -- timeout of its own, not keys
    { lua = [[vim.cmd("checkhealth cmdlog")]], timeout = 60000 },
    {
      wait = [[_G.buftext():find("Neovim version >= 0.11", 1, true)]],
      note = "the Neovim version",
    },
    { expect = [[_G.buftext():find("lib.nvim found", 1, true)]], note = "lib.nvim" },
    {
      expect = [[_G.buftext():find("picker = 'telescope' and telescope.nvim found", 1, true)]],
      note = "the configured picker",
    },
    {
      expect = [[_G.buftext():find("every setup() option was recognised", 1, true)]],
      note = "the options",
    },
    { expect = [[_G.buftext():find("Detected shell: powershell", 1, true)]], note = "the shell" },
    {
      expect = [[_G.buftext():find("Shell history file found: ", 1, true)
        and _G.buftext():find("shell_history.txt", 1, true)]],
      note = "its history file",
    },
    { expect = [[_G.buftext():find("gitsuite.nvim", 1, true)]], note = "and gitsuite.nvim" },
  },
}
