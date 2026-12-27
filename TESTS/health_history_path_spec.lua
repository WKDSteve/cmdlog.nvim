-- TESTS/health_history_path_spec.lua — a `shell_history_path` that does not exist falls back to
-- detection, which may read and rewrite another shell's file: :checkhealth has to say so.

return function(H)
  local config = require("cmdlog.config")
  local saved = { path = config.options.shell_history_path, health = vim.health }

  local warnings = {}
  local function ignore() end
  vim.health = {
    start = ignore,
    ok = ignore,
    info = ignore,
    error = ignore,
    warn = function(msg)
      warnings[#warnings + 1] = msg
    end,
  }
  local function warned()
    warnings = {}
    require("cmdlog.health").check()
    return table.concat(warnings, "\n"):find("shell_history_path", 1, true) ~= nil
  end

  config.options.shell_history_path = vim.fn.tempname() .. "-no-such-history"
  H.eq(warned(), true, "a missing configured file is reported")

  local file = vim.fn.tempname() .. "-history"
  vim.fn.writefile({ "ls" }, file)
  config.options.shell_history_path = file
  H.eq(warned(), false, "an existing one is not")

  config.options.shell_history_path = "default"
  H.eq(warned(), false, "nor is the default")

  vim.fn.delete(file)
  config.options.shell_history_path = saved.path
  vim.health = saved.health
end
