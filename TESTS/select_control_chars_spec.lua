-- TESTS/select_control_chars_spec.lua — recalling an entry puts it on the command line and runs
-- nothing, also when the entry holds a control character (a history entry can hold a CR, a
-- decoded fish entry a line break): fed as a key it would press Enter. Both picker backends,
-- with stand-ins for their UI.

return function(H)
  local config = require("cmdlog.config")
  local picker_utils = require("cmdlog.ui.picker_utils")
  local mappings_factory = require("cmdlog.ui.mappings")

  local stubbed = { "fzf-lua", "telescope.actions", "telescope.actions.state" }
  local saved = { picker = config.options.picker }
  for _, name in ipairs(stubbed) do
    saved[name] = package.loaded[name]
  end

  local entry
  local fzf_select, telescope_select
  package.loaded["fzf-lua"] = {
    fzf_exec = function(_, opts)
      fzf_select = function()
        opts.actions.default({ entry })
      end
    end,
  }
  package.loaded["telescope.actions"] = { close = function() end }
  package.loaded["telescope.actions.state"] = {
    get_current_picker = function()
      return {
        get_selection = function()
          return { value = entry }
        end,
      }
    end,
  }
  config.options.picker = "fzf"
  picker_utils.open_picker({ "x" }, {}, {})
  mappings_factory(function() end)(0, function(_, lhs, fn)
    if lhs == config.options.mappings.select then telescope_select = fn end
  end)

  -- what a `:` command line holds when it is left, however it is left
  local seen
  local group = vim.api.nvim_create_augroup("cmdlog_select_spec", { clear = true })
  vim.api.nvim_create_autocmd("CmdlineLeave", {
    group = group,
    callback = function()
      seen = vim.fn.getcmdline()
    end,
  })

  for backend, select in pairs({ fzf = fzf_select, telescope = telescope_select }) do
    for name, break_char in pairs({ CR = "\r", LF = "\n" }) do
      local case = backend .. ", " .. name
      vim.g.cmdlog_select_ran = nil
      seen = nil
      entry = "let g:cmdlog_select_ran = 1" .. break_char .. "echo 2"

      select()
      -- leave the command line with CTRL-C, which never runs it
      vim.api.nvim_feedkeys("\3", "xt", false)

      H.eq(vim.g.cmdlog_select_ran, nil, case .. ": nothing ran")
      H.ok(
        seen ~= nil and seen:find("echo 2", 1, true) ~= nil,
        case .. ": the whole entry is there"
      )
    end
  end

  vim.g.cmdlog_select_ran = nil
  vim.api.nvim_del_augroup_by_id(group)
  config.options.picker = saved.picker
  for _, name in ipairs(stubbed) do
    package.loaded[name] = saved[name]
  end
end
