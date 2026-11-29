-- Live check: `:checkhealth cmdlog` with the defaults (task cmdlog.nvim/testblatt-bindings-checkliste; the setup
-- section of ALL/manual-test-checklists/cmdlog.md). Which real history file a Windows machine reports stays for a
-- person: here the file is the sandbox's, named through `shell_history_path`.
-- Under load (a busy machine, a suite with a low CPU priority) the child answers slowly: a `wait`, `lua` or `settle`
-- step gets at least LOAD_MS instead of testing.sheet's 2 s, 10 s and the few hundred ms of a settle (a step that is
-- met still returns at once). Measured under 24 busy loops: `_G.ready()` took up to 3.3 s, a `settle = 200` did not
-- fit two probes.
local LOAD_MS = 15000
local function patient(sheet)
  for i = 1, #sheet.steps do
    local step = sheet.steps[i]
    if (step.wait or step.lua) and (step.timeout or 0) < LOAD_MS then step.timeout = LOAD_MS end
    if step.settle and step.settle < LOAD_MS then step.settle = LOAD_MS end
  end
  return sheet
end

return patient({
  id = "cmdlog.health",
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
    { wait = [[_G.buftext():find("Neovim version >= 0.9", 1, true)]], note = "the Neovim version" },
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
  manual = {
    "On a Windows machine with SHELL unset: :checkhealth cmdlog reports the real PSReadLine file below %APPDATA%, not a POSIX shell",
  },
})
