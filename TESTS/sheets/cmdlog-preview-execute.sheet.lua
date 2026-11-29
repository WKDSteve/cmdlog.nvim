-- Live check: `preview_execute = true` renders help, Lua, `:!` and `:terminal` (both run through 'shell'), and still
-- refuses a risky entry and an argument with a `|` (task cmdlog.nvim/testblatt-bindings-checkliste; section 7 of
-- ALL/manual-test-checklists/cmdlog.md). The risky entry would delete a real directory of the sandbox.
local function at(value)
  return {
    { input = "<C-p>" },
    { wait = ([[_G.sel() == %q]]):format(value) },
  }
end

local steps = {
  {
    lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
    _G.boot({ preview_execute = true })
    -- The same shell on every machine, in the form Windows gives it: a quoted path and a two-word flag
    if vim.fn.has("win32") == 1 then
      vim.o.shell = '"' .. vim.fn.exepath("cmd.exe") .. '"'
      vim.o.shellcmdflag = "/s /c"
    else
      vim.o.shell = "sh"
      vim.o.shellcmdflag = "-c"
    end
    vim.fn.mkdir(_G.p("build"), "p")
    _G.seed(
      "help nvim_buf_get_lines",
      "lua 40 + 2",
      "!rm -rf build",
      "help x | let g:injected = 1",
      "terminal echo cmdlog-terminal-preview",
      "!echo cmdlog-shell-preview"
    )]],
    note = "newest first: a shell command, a terminal command, an argument with a bar, a risky entry, Lua, help",
  },
  { input = ":Cmdlog nvim<CR>" },
  { wait = "_G.ready()" },
}
local list = {
  at("!echo cmdlog-shell-preview"),
  {
    {
      wait = [[_G.preview():find("cmdlog-shell-preview", 1, true) ~= nil
        and not _G.preview():find("!echo", 1, true)]],
      timeout = 5000,
      note = ":! streams what the command prints, run through 'shell'",
    },
  },
  at("terminal echo cmdlog-terminal-preview"),
  {
    {
      wait = [[_G.preview():find("cmdlog-terminal-preview", 1, true) ~= nil
        and not _G.preview():find("terminal echo", 1, true)]],
      timeout = 5000,
      note = ":terminal <cmd> streams the same way",
    },
  },
  at("help x | let g:injected = 1"),
  {
    {
      wait = [[_G.preview():find("Not previewed: the argument contains", 1, true) ~= nil]],
      note = "a bar in a help argument is refused",
    },
  },
  at("!rm -rf build"),
  {
    {
      wait = [[_G.preview():find("Not previewed: matches risky_patterns.", 1, true) ~= nil]],
      note = "a risky entry is refused",
    },
    { expect = [[vim.fn.isdirectory(_G.p("build")) == 1]], note = "and did not run" },
  },
  at("lua 40 + 2"),
  { { wait = [[_G.preview() == "42"]], note = ":lua shows its result" } },
  at("help nvim_buf_get_lines"),
  {
    {
      wait = [[_G.preview():find("*nvim_buf_get_lines()*", 1, true) ~= nil]],
      timeout = 5000,
      note = ":help renders the real page, in a headless Neovim",
    },
    { expect = [[vim.g.injected == nil]], note = "nothing was injected" },
    { input = "<C-c>" },
    { wait = "not _G.P()" },
  },
}
for l = 1, #list do
  for i = 1, #list[l] do
    steps[#steps + 1] = list[l][i]
  end
end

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
  id = "cmdlog.preview-execute",
  feature = "cmdlog.preview",
  title = "cmdlog.nvim: preview_execute renders help, Lua, :! and :terminal, a risky entry and a bar stay refused",
  task = "cmdlog.nvim/manual-checklist-run",
  sizes = { { rows = 40, cols = 160 } },
  requires = {
    { lua = [[pcall(require, "telescope")]], reason = "telescope.nvim is not on the runtimepath" },
  },
  steps = steps,
})
