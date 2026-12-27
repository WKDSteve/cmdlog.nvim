---@module 'cmdlog.health'
--- :checkhealth cmdlog — verifies dependencies and configuration.

local M = {}

---@internal
---@param modname string
---@return boolean
local function has_module(modname)
  return (pcall(require, modname))
end

--- Runs `:checkhealth cmdlog`: verifies dependencies (lib.nvim, the
--- configured picker backend), the `setup()` options themselves (unknown or
--- mistyped keys the merge had to ignore), and shell-history detection.
---@return nil
function M.check()
  local health = vim.health or require("health")
  local start = health.start or health.report_start
  local ok = health.ok or health.report_ok
  local warn = health.warn or health.report_warn
  local info = health.info or health.report_info
  local error_ = health.error or health.report_error

  start("cmdlog.nvim")

  if vim.fn.has("nvim-0.11") == 1 then
    ok("Neovim version >= 0.11")
  else
    warn("Neovim < 0.11 detected — cmdlog.nvim targets 0.11+", { "Upgrade Neovim to 0.11+" })
  end

  if has_module("lib.nvim.fs.is_dir") then
    ok("lib.nvim found (required for cross-platform fs/notify helpers)")
  else
    error_("lib.nvim not found", { 'Install "WKDSteve/lib.nvim"' })
  end

  local config_ok, config = pcall(require, "cmdlog.config")
  if not config_ok then
    error_("cmdlog.config could not be loaded: " .. tostring(config))
    return
  end

  local config_issues = config.issues()
  if #config_issues == 0 then
    ok("every setup() option was recognised")
  else
    for _, issue in ipairs(config_issues) do
      warn(issue, { "Fix the key in require('cmdlog').setup({ ... })" })
    end
  end

  local picker = config.options.picker
  if picker == "telescope" then
    if has_module("telescope") then
      ok("picker = 'telescope' and telescope.nvim found")
    else
      error_(
        "picker = 'telescope' but telescope.nvim is not installed",
        { "Install telescope.nvim, or switch config.options.picker" }
      )
    end
  elseif picker == "fzf" or picker == "fzf-lua" then
    if has_module("fzf-lua") then
      ok("picker = '" .. picker .. "' and fzf-lua found")
    else
      error_(
        "picker = '" .. picker .. "' but fzf-lua is not installed",
        { "Install fzf-lua, or switch config.options.picker" }
      )
    end
  else
    error_(
      "Invalid config.options.picker: '"
        .. tostring(picker)
        .. "' (expected 'telescope', 'fzf' or 'fzf-lua')",
      { "Set picker to 'telescope', 'fzf' or 'fzf-lua' in setup()" }
    )
  end

  -- gitsuite.nvim is optional: the project picker's lazygit mapping needs it.
  if has_module("gitsuite") then
    ok("gitsuite.nvim found: the project picker's lazygit mapping is available")
  else
    info("gitsuite.nvim not installed: the project picker's lazygit mapping is unavailable")
  end

  -- which-key is optional: it only lists the :Cmdlog keymaps in its own tree view.
  if has_module("which-key") then
    ok("which-key found: the :Cmdlog keymaps are registered with it")
  else
    info("which-key not installed: the :Cmdlog keymaps keep their own descriptions")
  end

  local shell = require("cmdlog.core.shell")
  local configured = config.options.shell_history_path
  if type(configured) == "string" and configured ~= "default" and configured ~= "" then
    local expanded = require("lib.nvim.cross.fs.expand_path")(configured)
    if vim.fn.filereadable(expanded) ~= 1 then
      warn(
        ("shell_history_path '%s' is not a readable file, the detected history is used instead"):format(
          expanded
        ),
        { "Fix the path, or set shell_history_path = 'default'" }
      )
    end
  end
  local shell_name = shell.get_shell_name()
  if shell_name ~= "" then
    ok("Detected shell: " .. shell_name)
    local hist_path = shell.get_shell_history_path()
    if hist_path ~= "" then
      ok("Shell history file found: " .. hist_path)
    else
      warn("Shell '" .. shell_name .. "' detected, but no history file found")
    end
  else
    warn("Could not detect a supported shell (SHELL unset and no known history file found)")
  end

  -- Guarded like the lib.nvim check above: without lib.nvim this require
  -- throws, and `:checkhealth cmdlog` would abort right here -- on exactly
  -- the machine whose report says lib.nvim is missing, so the user would
  -- never get to read the diagnosis they came for.
  local ok_composer, composer = pcall(require, "lib.nvim.bindings.usercmd.composer")
  if ok_composer then composer.checkhealth("Cmdlog") end
end

return M
