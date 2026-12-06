-- Live check: `picker = "fzf"` with the real fzf-lua and the real fzf program (task cmdlog.nvim/manual-checklist-run;
-- section 7 of ALL/manual-test-checklists/cmdlog.md). fzf-lua is no dependency of the suite: the sheet runs where
-- fzf-lua is beside this repository or in the lazy directory and `fzf` is on PATH, elsewhere it is a reported skip.
-- A name fragment typed into fzf finds the entry, <CR> puts it onto the command line and runs nothing; on Windows
-- cmdlog hands fzf-lua no preview command (`command_previewer()` is nil there), so fzf shows no broken preview.
-- `fzf-lua` is accepted as an alias of the option value.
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

---The fzf terminal buffer of fzf-lua, nil while there is none.
local FZF_BUF = [[(function()
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    local buf = vim.api.nvim_win_get_buf(win)
    if vim.bo[buf].buftype == "terminal" and vim.bo[buf].filetype == "fzf" then return buf end
  end
end)()]]

---The text fzf draws.
local FZF_TEXT = [[table.concat(vim.api.nvim_buf_get_lines(]]
  .. FZF_BUF
  .. [[, 0, -1, false), "\n")]]

---One round: open :Cmdlog nvim with fzf, find the entry, <CR>, check the command line.
---@param steps table[]
local function round(steps)
  local add = function(step)
    steps[#steps + 1] = step
  end
  add({ input = ":Cmdlog nvim<CR>" })
  add({ wait = FZF_BUF .. " ~= nil", note = "fzf opens in a terminal" })
  add({
    wait = FZF_TEXT .. [[:find("let g:fzfpick = 7", 1, true) ~= nil]],
    timeout = 30000,
    note = "the entries",
  })
  add({ input = "fzfpick" })
  add({
    wait = FZF_TEXT .. [[:find("%f[%d]1/%d+") ~= nil]],
    timeout = 30000,
    note = "the name fragment leaves one match",
  })
  add({
    expect = "not ("
      .. FZF_TEXT
      .. [[):find("is not recognized", 1, true) and not (]]
      .. FZF_TEXT
      .. [[):lower():find("error", 1, true)]],
    note = "no broken preview, no error in fzf",
  })
  add({ input = "<CR>" })
  add({
    wait = [[vim.fn.mode() == "c" and vim.fn.getcmdline() == "let g:fzfpick = 7"]],
    note = "<CR> inserts",
  })
  add({ expect = "vim.g.fzfpick == nil", note = "and runs nothing" })
  add({ input = "<Esc>" })
  add({ wait = [[vim.fn.mode() == "n"]] })
  add({ expect = FZF_BUF .. " == nil", note = "fzf is gone" })
  add({ expect = "vim.g.fzfpick == nil" })
end

local steps = {
  {
    lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
    _G.add_deps("fzf-lua")
    _G.boot({ picker = "fzf" })
    _G.seed("echo 'one'", "let g:fzfpick = 7", "echo 'three'")]],
    note = "picker = 'fzf'; three entries in the : history",
  },
  {
    expect = [[vim.fn.has("win32") == 0 or require("cmdlog.ui.fzf-previewer").command_previewer()("edit README.md") == nil]],
    note = "on Windows cmdlog hands fzf-lua no preview command",
  },
}
round(steps)
steps[#steps + 1] = {
  lua = [[_G.boot({ picker = "fzf-lua" })]],
  note = "the alias fzf-lua",
}
round(steps)

return patient({
  id = "cmdlog.fzf",
  feature = "cmdlog.preview",
  title = "cmdlog.nvim: picker = 'fzf' with the real fzf: a fragment finds the entry, <CR> inserts, runs nothing",
  task = "cmdlog.nvim/manual-checklist-run",
  sizes = { { rows = 40, cols = 160 } },
  requires = {
    -- Linux and macOS run cmdlog's preview command in fzf, and there the child stands in a hit-enter prompt with no
    -- message once the preview runs (task cmdlog.nvim/fzf-vorschau-unter-linux-haelt-neovim-im-hit-enter-prompt).
    {
      lua = [[vim.fn.has("win32") == 1]],
      reason = "on Linux and macOS the fzf preview ends in a hit-enter prompt",
    },
    { lua = [[vim.fn.executable("fzf") == 1]], reason = "the fzf program is not on PATH" },
    {
      lua = [[(function()
        dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
        return _G.add_deps("fzf-lua")
      end)()]],
      reason = "fzf-lua is neither beside this repository nor in the lazy directory",
    },
  },
  steps = steps,
})
