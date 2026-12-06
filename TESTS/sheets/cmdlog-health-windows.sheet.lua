-- Live check: `:checkhealth cmdlog` on Windows with SHELL unset (task cmdlog.nvim/manual-checklist-run; section 6 of
-- ALL/manual-test-checklists/cmdlog.md). No `shell_history_path`: cmdlog finds PowerShell by probing the PSReadLine
-- file below %APPDATA%. APPDATA points into a throwaway directory of the child, so the real history of this machine
-- is never read; what is checked is how cmdlog resolves %APPDATA% and that it does not fall back onto a POSIX shell.
-- Under load the child answers slowly: a `wait`, `lua` or `settle` step gets at least LOAD_MS (see cmdlog-health).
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
  id = "cmdlog.health-windows",
  feature = "cmdlog.health",
  title = "cmdlog.nvim: with SHELL unset on Windows, :checkhealth reports the PSReadLine file below %APPDATA%",
  task = "cmdlog.nvim/manual-checklist-run",
  sizes = { { rows = 40, cols = 160 } },
  requires = {
    { lua = [[vim.fn.has("win32") == 1]], reason = "the %APPDATA% probe exists on Windows only" },
    { lua = [[pcall(require, "telescope")]], reason = "telescope.nvim is not on the runtimepath" },
  },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
      _G.boot({ shell_history_path = "default" })
      vim.env.SHELL = nil
      vim.env.APPDATA = _G.p("appdata")
      _G.hist = _G.p("appdata/Microsoft/Windows/PowerShell/PSReadLine/ConsoleHost_history.txt")
      vim.fn.mkdir(vim.fs.dirname(_G.hist), "p")
      local f = assert(io.open(_G.hist, "wb"))
      f:write("Get-ChildItem\r\ngit status\r\n")
      f:close()]],
      note = "SHELL unset, APPDATA in the sandbox with a PSReadLine file (CRLF), shell_history_path = 'default'",
    },
    {
      expect = [[vim.env.SHELL == nil and os.getenv("SHELL") == nil]],
      note = "SHELL is really unset",
    },
    { lua = [[vim.cmd("checkhealth cmdlog")]], timeout = 60000 },
    {
      wait = [[_G.buftext():find("Detected shell: powershell", 1, true)]],
      note = "PowerShell, not a POSIX shell",
    },
    {
      expect = [[_G.buftext():find("PSReadLine", 1, true) and _G.buftext():find("ConsoleHost_history.txt", 1, true)
        and _G.buftext():find("Shell history file found: ", 1, true)]],
      note = "the history file is found",
    },
    {
      expect = [[(function()
        local line = _G.buftext():match("Shell history file found: ([^\n]*)") or ""
        local want = vim.fs.normalize(_G.hist):lower()
        return vim.fs.normalize(vim.trim(line)):lower() == want
      end)()]],
      note = "and it is the one below %APPDATA%",
    },
    {
      expect = [[not _G.buftext():find("Could not detect a supported shell", 1, true)]],
      note = "no fallback warning",
    },
  },
})
