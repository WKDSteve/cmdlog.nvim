-- TESTS/combined_rows_spec.lua — the combined pickers: with duplicates kept, each row names the source it comes
-- from, and Enter on a section divider leaves the picker open.

return function(H)
  local favorites = require("cmdlog.core.favorites")
  local history = require("cmdlog.core.history")
  local shell = require("cmdlog.core.shell")
  local extra_files = require("cmdlog.core.extra_files")
  local picker_utils = require("cmdlog.ui.picker_utils")
  local sources = require("cmdlog.ui.history_sources")
  local config = require("cmdlog.config")

  local real = {
    load = favorites.load,
    raw = history.get_command_history,
    shell = shell.get_shell_history,
    extras = extra_files.get_history,
    all_extras = extra_files.get_all,
    open = picker_utils.open_picker,
  }
  favorites.load = function()
    return { "both" }
  end
  history.get_command_history = function()
    return { "both" }
  end
  shell.get_shell_history = function()
    return { "both" }
  end
  extra_files.get_history = function()
    return {}
  end
  extra_files.get_all = function()
    return {}
  end
  local rows
  picker_utils.open_picker = function(entries, _, opts)
    rows = {}
    for i, entry in ipairs(entries) do
      local label = opts.labels and opts.labels[i] or (opts.label and opts.label(entry))
      rows[#rows + 1] = entry .. ":" .. (label or "-")
    end
    rows = table.concat(rows, ",")
  end

  sources.all({ unique = false, title = "full" })()
  H.eq(
    rows,
    "both:-,both:nvim,both:shell",
    "full: each row names its own source, the favorite none"
  )

  favorites.load = real.load
  history.get_command_history = real.raw
  shell.get_shell_history = real.shell
  extra_files.get_history = real.extras
  extra_files.get_all = real.all_extras
  picker_utils.open_picker = real.open

  local saved = {}
  for _, name in ipairs({ "telescope.actions", "telescope.actions.state" }) do
    saved[name] = package.loaded[name]
  end
  local closed = 0
  package.loaded["telescope.actions"] = {
    close = function()
      closed = closed + 1
    end,
  }
  package.loaded["telescope.actions.state"] = {
    get_current_picker = function()
      return {
        get_selection = function()
          -- what the entry maker gives a section divider
          return { value = false }
        end,
      }
    end,
  }
  local select
  require("cmdlog.ui.mappings")(function() end)(0, function(_, lhs, fn)
    if lhs == config.options.mappings.select then select = fn end
  end)
  select()
  H.eq(closed, 0, "Enter on a section divider keeps the picker open")

  for name, module in pairs(saved) do
    package.loaded[name] = module
  end
  package.loaded["telescope.actions"] = saved["telescope.actions"]
  package.loaded["telescope.actions.state"] = saved["telescope.actions.state"]
end
