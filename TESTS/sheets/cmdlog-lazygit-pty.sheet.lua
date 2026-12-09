-- Live check through a real terminal (engine "pty" of testing.nvim): `<C-g>` in the project picker opens the real
-- lazygit through the real gitsuite.nvim for the root of a throwaway repository; lazygit runs in a terminal of the
-- editor, its panels and the repository's name are on the screen, `q` closes it again. cmdlog-lazygit-live checks the
-- same through the child's RPC; this one types the keys as a terminal's bytes and reads lazygit's screen.
-- Needs the lazygit program, git, telescope.nvim and checkouts of gitsuite.nvim, diff.nvim and ui.nvim: without them
-- a skip, so no `feature` (a machine without lazygit must not count against the catalog). lazygit's config and state
-- directories point into the sandbox, so the real lazygit state of this machine is never touched.
-- Under load the child answers slowly: a `wait`, `lua` or `settle` step gets at least LOAD_MS (see cmdlog-lazygit).
local LOAD_MS = 15000
local function patient(sheet)
  for i = 1, #sheet.steps do
    local step = sheet.steps[i]
    if (step.wait or step.lua or step.see or step.keys) and (step.timeout or 0) < LOAD_MS then
      step.timeout = LOAD_MS
    end
    if step.settle and step.settle < LOAD_MS then step.settle = LOAD_MS end
  end
  return sheet
end

return patient({
  id = "cmdlog.lazygit-pty",
  title = "cmdlog.nvim: <C-g> in the project picker opens the real lazygit in a terminal for the repo root; q closes it",
  task = "cmdlog.nvim/pty-blatt-lazygit-aus-dem-projekt-picker-im-echten-terminal",
  engine = "pty",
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
      vim.fn.mkdir(_G.p("ptyrepo_x7/sub"), "p")
      local out = vim.fn.system({ "git", "-C", _G.p("ptyrepo_x7"), "init", "-q" })
      assert(vim.v.shell_error == 0, out)
      for _, name in ipairs({ "CONFIG_DIR", "XDG_CONFIG_HOME", "XDG_STATE_HOME", "XDG_DATA_HOME", "LOCALAPPDATA" }) do
        vim.env[name] = _G.p("lg/" .. name)
        vim.fn.mkdir(vim.env[name], "p")
      end
      _G.put("lg/CONFIG_DIR/config.yml", { "disableStartupPopups: true", "update:", "  method: never" })
      require("gitsuite").setup({ launchers = { lazygit = true } })]],
      note = "a throwaway repository with a subdirectory; lazygit's directories in the sandbox",
    },
    { keys = ":cd ptyrepo_x7/sub<CR>" },
    { keys = ":let g:here = 1<CR>" },
    { keys = ":Cmdlog project<CR>" },
    { wait = "_G.ready()", note = "the project picker is open" },
    { keys = "<C-g>" },
    { see = "Commits", timeout = 30000, note = "lazygit draws its panels in the terminal" },
    { see = "Files", timeout = 30000 },
    {
      see = "ptyrepo_x7",
      timeout = 30000,
      note = "lazygit shows the repository root, not the cwd repo/sub",
    },
    { expect = "not _G.P()", note = "the picker is gone" },
    { keys = "q" },
    {
      wait = [[(function()
        for _, win in ipairs(vim.api.nvim_list_wins()) do
          if vim.bo[vim.api.nvim_win_get_buf(win)].buftype == "terminal" then return false end
        end
        return true
      end)()]],
      timeout = 30000,
      note = "q quits lazygit and its terminal is gone",
    },
    { wait = [[vim.fn.mode() == "n"]], note = "Normal mode" },
    { expect = [[vim.v.errmsg == ""]], note = "no error" },
    { keys = ":let g:after = 2<CR>" },
    { expect = "vim.g.after == 2", note = "the editor takes commands again" },
  },
})
