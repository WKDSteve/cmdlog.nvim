-- Live check: `<C-g>` in the project picker with the real gitsuite.nvim and the real lazygit (task
-- cmdlog.nvim/manual-checklist-run; section 10 of ALL/manual-test-checklists/cmdlog.md). Runs beside sibling checkouts
-- of gitsuite.nvim, diff.nvim and ui.nvim and with `lazygit` on PATH; elsewhere it is a reported skip
-- (cmdlog-lazygit checks the call through a recording stand-in on every machine). lazygit's config and state
-- directories point into the sandbox (CONFIG_DIR, XDG_*, LOCALAPPDATA of the child), so the real lazygit state of
-- this machine is never touched; the repository is a throwaway `git init`.
-- Under load the child answers slowly: a `wait`, `lua` or `settle` step gets at least LOAD_MS (see cmdlog-lazygit).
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
  id = "cmdlog.lazygit-live",
  feature = "cmdlog.lazygit",
  title = "cmdlog.nvim: <C-g> with the real gitsuite.nvim opens the lazygit float for the repo root; q leaves Neovim sane",
  task = "cmdlog.nvim/manual-checklist-run",
  sizes = { { rows = 40, cols = 160 } },
  requires = {
    { lua = [[pcall(require, "telescope")]], reason = "telescope.nvim is not on the runtimepath" },
    { lua = [[vim.fn.executable("lazygit") == 1]], reason = "the lazygit program is not on PATH" },
    { lua = [[vim.fn.executable("git") == 1]], reason = "git is not on PATH" },
    {
      lua = [[(function()
        dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
        return _G.add_deps("lib.nvim", "diff.nvim", "ui.nvim", "gitsuite.nvim")
      end)()]],
      reason = "gitsuite.nvim, diff.nvim or ui.nvim is not beside this repository",
    },
  },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
      _G.add_deps("lib.nvim", "diff.nvim", "ui.nvim", "gitsuite.nvim")
      _G.boot()
      vim.fn.mkdir(_G.p("repo/sub"), "p")
      local out = vim.fn.system({ "git", "-C", _G.p("repo"), "init", "-q" })
      assert(vim.v.shell_error == 0, out)
      for _, name in ipairs({ "CONFIG_DIR", "XDG_CONFIG_HOME", "XDG_STATE_HOME", "XDG_DATA_HOME", "LOCALAPPDATA" }) do
        vim.env[name] = _G.p("lg/" .. name)
        vim.fn.mkdir(vim.env[name], "p")
      end
      _G.put("lg/CONFIG_DIR/config.yml", { "disableStartupPopups: true", "update:", "  method: never" })
      require("gitsuite").setup({ launchers = { lazygit = true } })]],
      note = "a throwaway repository with a subdirectory; lazygit's directories in the sandbox",
    },
    {
      expect = [[type(require("gitsuite.features.ui").lazygit) == "function"]],
      note = "the real gitsuite.nvim, no stand-in",
    },
    { keys = ":cd repo/sub<CR>" },
    { keys = ":let g:here = 1<CR>" },
    { settle = 300 },
    { input = ":Cmdlog project<CR>" },
    { wait = "_G.ready()" },
    { input = "<C-g>" },
    {
      wait = [[(function()
        for _, win in ipairs(vim.api.nvim_list_wins()) do
          local buf = vim.api.nvim_win_get_buf(win)
          if vim.api.nvim_win_get_config(win).relative ~= "" and vim.bo[buf].buftype == "terminal" then
            _G.lg = { win = win, buf = buf }
            return true
          end
        end
        return false
      end)()]],
      note = "a floating terminal opens",
    },
    {
      expect = [[vim.fs.normalize(vim.b[_G.lg.buf].gitsuite_lazygit_root or ""):lower()
        == vim.fs.normalize(_G.p("repo")):lower()]],
      note = "rooted at the repository root, not the cwd repo/sub",
    },
    {
      wait = [[(function()
        local text = table.concat(vim.api.nvim_buf_get_lines(_G.lg.buf, 0, -1, false), "\n")
        return text:find("Commits", 1, true) ~= nil and text:find("Files", 1, true) ~= nil
      end)()]],
      timeout = 30000,
      note = "lazygit draws its panels: the real program runs",
    },
    { expect = "not _G.P()", note = "the picker is gone" },
    { input = "q" },
    {
      wait = [[not vim.api.nvim_win_is_valid(_G.lg.win)]],
      timeout = 30000,
      note = "q quits lazygit and the float closes",
    },
    {
      expect = [[(function()
        for _, win in ipairs(vim.api.nvim_list_wins()) do
          if vim.api.nvim_win_get_config(win).relative ~= "" then return false end
        end
        return true
      end)()]],
      note = "no float left behind",
    },
    { wait = [[vim.fn.mode() == "n"]], note = "Normal mode" },
    { expect = [[vim.bo.buftype ~= "terminal"]], note = "not stuck in a terminal buffer" },
    { expect = [[vim.v.errmsg == ""]], note = "no error" },
    { keys = ":let g:after = 2<CR>" },
    { expect = "vim.g.after == 2", note = "the editor takes commands again" },
  },
})
