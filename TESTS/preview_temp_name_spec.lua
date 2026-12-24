-- TESTS/preview_temp_name_spec.lua — the fzf-lua preview of a `:lua` entry shows its output whatever the temp folder
-- is called: `:redir` knows no escape for a blank or a `$` in the name of its file.

return function(H)
  if vim.fn.has("win32") == 1 then
    print("n/a  no fzf-lua preview on Windows")
    return
  end
  local NAME = "CMDLOG_NVIM_TEMP_SPEC"
  local mark = "let g:cmdlog_temp_spec = 1"
  local options = require("cmdlog.config").options
  local execute, tempname = options.preview_execute, vim.fn.tempname
  local base = tempname()
  local names =
    { "a b", "$" .. NAME, "+" .. mark, "50%", "a#b", "a'b", "a\n" .. mark, "a|" .. mark }
  options.preview_execute = true
  vim.env[NAME] = "val"

  local bad = {}
  local ok, err = pcall(function()
    local preview = require("cmdlog.ui.fzf-previewer").command_previewer()
    for _, name in ipairs(names) do
      local dir = base .. "/" .. name
      vim.fn.mkdir(dir, "p")
      ---@diagnostic disable-next-line: duplicate-set-field
      vim.fn.tempname = function()
        return dir .. "/0"
      end
      local line = preview("lua print(6 * 7)")
      vim.fn.tempname = tempname
      local out = vim.system({ "sh", "-c", line }, { cwd = base, text = true }):wait(20000).stdout
        or ""
      if not out:find("\n42", 1, true) or vim.uv.fs_stat(dir .. "/0") then
        bad[#bad + 1] = vim.inspect(name) .. ": " .. vim.inspect(out)
      end
    end
  end)

  vim.fn.tempname, options.preview_execute = tempname, execute
  vim.env[NAME] = nil
  vim.fn.delete(base, "rf")
  if not ok then error(err, 0) end
  H.eq(table.concat(bad, "\n"), "", "the output is shown, and the file is gone")
end
