-- TESTS/export_unreadable_spec.lua — `:Cmdlog export` while the favorites file cannot be read
-- (or is broken) must leave an earlier export alone instead of writing an empty list over it.

return function(H)
  local config = require("cmdlog.config")
  local favorites = require("cmdlog.core.favorites")
  local saved = config.options.favorites_path

  local backup = vim.fn.tempname() .. "-cmdlog-export.json"
  local function export_from(path)
    vim.fn.writefile({ '["git status"]' }, backup)
    config.options.favorites_path = path
    return favorites.export(backup), vim.fn.readfile(backup)[1]
  end

  -- a directory where the file should be: there, but not readable
  local unreadable = vim.fn.tempname() .. "-cmdlog-unreadable.json"
  vim.fn.mkdir(unreadable, "p")
  local ok, kept = export_from(unreadable)
  H.eq(ok, false, "unreadable: reported as failed")
  H.eq(kept, '["git status"]', "unreadable: the earlier export stays")

  local broken = vim.fn.tempname() .. "-cmdlog-broken.json"
  vim.fn.writefile({ '["git stat' }, broken)
  ok, kept = export_from(broken)
  H.eq(ok, false, "broken: reported as failed")
  H.eq(kept, '["git status"]', "broken: the earlier export stays")

  local empty = vim.fn.tempname() .. "-cmdlog-empty.json"
  vim.fn.writefile({ "[]" }, empty)
  ok = export_from(empty)
  H.eq(ok, true, "an empty list is a valid export")

  config.options.favorites_path = saved
  for _, path in ipairs({ backup, unreadable, broken, broken .. ".corrupt", empty }) do
    vim.fn.delete(path, "rf")
  end
end
