-- TESTS/import_not_a_list_spec.lua — `:Cmdlog import` of a JSON object (the tags or stats file,
-- say) holds no favorites: that is a failure, not "Imported".

return function(H)
  local config = require("cmdlog.config")
  local favorites = require("cmdlog.core.favorites")
  local saved = config.options.favorites_path
  local path = vim.fn.tempname() .. "-cmdlog-favorites.json"
  local source = vim.fn.tempname() .. "-cmdlog-import.json"
  vim.fn.writefile({ '["git status"]' }, path)
  config.options.favorites_path = path

  vim.fn.writefile({ '{"git log": ["vcs"]}' }, source)
  H.eq(favorites.import(source), false, "an object is refused")

  vim.fn.writefile({ '["git log"]' }, source)
  H.eq(favorites.import(source), true, "a list is imported")
  H.eq(table.concat(favorites.load(), "|"), "git status|git log", "behind what was there")

  config.options.favorites_path = saved
  vim.fn.delete(path)
  vim.fn.delete(source)
end
