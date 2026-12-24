-- TESTS/history_long_entry_spec.lua — `:history` shortens an entry that is wider than the
-- screen ("abc...xyz"); the pickers must get the command as it was typed.

return function(H)
  local history = require("cmdlog.core.history")
  local columns = vim.o.columns
  vim.o.columns = 40

  local long = "let g:cmdlog_long = '" .. string.rep("0123456789", 12) .. "'"
  local last = "let g:cmdlog_last = 1"
  vim.fn.histadd(":", long)
  vim.fn.histadd(":", last)

  local got = history.get_command_history()

  vim.o.columns = columns
  vim.fn.histdel(":", "^let g:cmdlog_")

  H.eq(got[#got - 1], long, "a long command comes back whole")
  H.eq(got[#got], last, "newest last")
end
