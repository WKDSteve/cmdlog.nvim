-- Live check: the deduplicated pickers against their `full` variants (task
-- cmdlog.nvim/testblatt-bindings-checkliste; section 4 of ALL/manual-test-checklists/cmdlog.md).
local function view(cmd, text, n, note)
  return {
    { input = ":" .. cmd .. "<CR>" },
    { wait = "_G.ready()" },
    { expect = ("_G.count(%q) == %d"):format(text, n), note = ":" .. cmd .. ": " .. note },
    { input = "<C-c>" },
    { wait = "not _G.P()" },
  }
end

local steps = {
  {
    lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
    _G.boot({}, { "echo shell", "echo shell", "echo shell" })]],
    note = "one shell command three times in the history file",
  },
  { keys = ":let g:typed = 1<CR>" },
  { keys = ":let g:typed = 1<CR>" },
  { keys = ":let g:typed = 1<CR>" },
  {
    expect = [[#vim.tbl_filter(function(c) return c == "let g:typed = 1" end, _G.history()) == 1]],
    note = "Neovim's own `:` history keeps a command typed three times once, so nvim-full has nothing more to show",
  },
}
local views = {
  view("Cmdlog nvim", "let g:typed = 1", 1, "once"),
  view("Cmdlog nvim-full", "let g:typed = 1", 1, "once as well, see above"),
  view("Cmdlog shell", "echo shell", 1, "once"),
  view("Cmdlog shell-full", "echo shell", 3, "three times"),
  view("Cmdlog", "echo shell", 1, "once"),
  view("Cmdlog full", "echo shell", 3, "three times"),
}
for v = 1, #views do
  for i = 1, #views[v] do
    steps[#steps + 1] = views[v][i]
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
  id = "cmdlog.full",
  feature = "cmdlog.full",
  title = "cmdlog.nvim: nvim, shell and bare :Cmdlog dedup, their full variants keep duplicates",
  task = "cmdlog.nvim/manual-checklist-run",
  sizes = { { rows = 40, cols = 160 } },
  requires = {
    { lua = [[pcall(require, "telescope")]], reason = "telescope.nvim is not on the runtimepath" },
  },
  steps = steps,
})
