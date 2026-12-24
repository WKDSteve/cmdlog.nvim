-- TESTS/favorites_undo_spec.lua — undo takes back the last toggle only: what was changed since
-- (an import, a move) stays.

return function(H)
  local config = require("cmdlog.config")
  local favorites = require("cmdlog.core.favorites")
  local saved = config.options.favorites_path

  local path = vim.fn.tempname() .. "-cmdlog-undo.json"
  local other = vim.fn.tempname() .. "-cmdlog-undo-import.json"
  config.options.favorites_path = path
  local function list()
    return table.concat(favorites.load(), "|")
  end

  favorites.save({ "a", "b" })
  favorites.toggle("c")
  vim.fn.writefile({ '["imported"]' }, other)
  favorites.import(other)
  H.eq(favorites.undo_last_toggle(), true)
  H.eq(list(), "a|b|imported", "an added favorite is removed again, the import stays")

  favorites.toggle("a")
  favorites.move("imported", -1)
  H.eq(favorites.undo_last_toggle(), true)
  H.eq(list(), "a|imported|b", "a removed favorite returns to its place, the move stays")

  H.eq(favorites.undo_last_toggle(), false, "one level only")

  config.options.favorites_path = saved
  vim.fn.delete(path)
  vim.fn.delete(other)
end
