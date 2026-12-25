-- TESTS/legend_bindings_spec.lua — the legend in the Telescope prompt title names the delete, tag and
-- cycle keys exactly in the pickers that bind them.

return function(H)
  if not pcall(require, "telescope.pickers") then
    print("n/a  telescope.nvim is not on the runtimepath")
    return
  end

  local config = require("cmdlog.config")
  local pickers = require("telescope.pickers")
  local favorites = require("cmdlog.core.favorites")
  local history = require("cmdlog.core.history")
  local shell = require("cmdlog.core.shell")
  local project = require("cmdlog.core.project_history")
  local stats = require("cmdlog.core.stats")

  local function list()
    return { "echo 1" }
  end
  local restore = {}
  local function stub(tbl, key, value)
    local old = tbl[key]
    restore[#restore + 1] = function()
      tbl[key] = old
    end
    tbl[key] = value
  end
  stub(config.options, "picker", "telescope")
  stub(favorites, "load", list)
  stub(history, "get_command_history", list)
  stub(history, "get_lua_history", list)
  stub(shell, "get_shell_history", list)
  stub(project, "get_git_root", function()
    return "/repo"
  end)
  stub(project, "get_project_history", list)
  stub(stats, "by_frequency", list)

  local captured
  stub(pickers, "new", function(_, opts)
    captured = opts
    return { find = function() end }
  end)

  local mappings = config.options.mappings
  local LABELS = { delete = "del", tag = "tag", cycle_source = "cycle" }

  local ok, err = pcall(function()
    for _, entry in ipairs(require("cmdlog.bindings.usrcmds").catalog) do
      captured = nil
      require(entry.module)[entry.fn]()
      local name = "Cmdlog " .. (entry.path or "")
      H.eq(captured ~= nil, true, name .. ": opened a picker")

      local bound = {}
      captured.attach_mappings(1, function(_, lhs, fn)
        if fn then bound[lhs] = true end
      end)
      for key, label in pairs(LABELS) do
        local shown = captured.prompt_title:find(mappings[key] .. " " .. label, 1, true) ~= nil
        H.eq(shown, bound[mappings[key]] == true, name .. ": legend and binding of " .. key)
      end
    end
  end)

  for i = #restore, 1, -1 do
    restore[i]()
  end
  if not ok then error(err, 0) end
end
