-- TESTS/multiline_entry_spec.lua — an entry can hold a line break (a decoded fish command, a
-- recorded or imported one). Neither the Telescope result row nor the preview can put that into
-- one buffer line. Telescope itself is stubbed: only what cmdlog hands to it is looked at.

return function(H)
  local config = require("cmdlog.config")
  local picker_utils = require("cmdlog.ui.picker_utils")

  local stubbed = {
    "telescope.pickers",
    "telescope.finders",
    "telescope.config",
    "telescope.previewers",
    "cmdlog.ui.telescope-previewer",
  }
  local saved = { picker = config.options.picker, errors = config.options.errors_path }
  for _, name in ipairs(stubbed) do
    saved[name] = package.loaded[name]
  end
  config.options.picker = "telescope"

  local entry_maker
  package.loaded["telescope.finders"] = {
    new_table = function(spec)
      entry_maker = spec.entry_maker
      return {}
    end,
  }
  package.loaded["telescope.pickers"] = {
    new = function()
      return { find = function() end }
    end,
  }
  package.loaded["telescope.config"] = { values = { generic_sorter = function() end } }
  package.loaded["telescope.previewers"] = {
    new_buffer_previewer = function(spec)
      return spec
    end,
  }
  package.loaded["cmdlog.ui.telescope-previewer"] = nil

  local value = "!for f in *\necho $f\nend"
  picker_utils.open_picker({ value }, {}, {})
  local entry = entry_maker(value)
  local text = entry.display(entry)
  H.ok(not text:find("\n", 1, true), "the result row is one line")
  H.eq(entry.value, value, "the value stays as it is")

  local previewer = require("cmdlog.ui.telescope-previewer").command_previewer()
  local buf = vim.api.nvim_create_buf(false, true)
  local ok, err = pcall(previewer.define_preview, { state = { bufnr = buf } }, entry, {})
  H.ok(ok, "the preview renders: " .. tostring(err))
  H.eq(
    table.concat(vim.api.nvim_buf_get_lines(buf, 0, 3, false), "|"),
    "!for f in *|echo $f|end",
    "line by line"
  )

  vim.api.nvim_buf_delete(buf, { force = true })
  config.options.picker = saved.picker
  for _, name in ipairs(stubbed) do
    package.loaded[name] = saved[name]
  end
end
