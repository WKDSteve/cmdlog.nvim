-- TESTS/shared_stores_spec.lua — the JSON stores: tracked commands are collected and written
-- in one go, and two Neovim instances over the same files keep each other's entries. An
-- "instance" here is its own set of the store modules, with their own caches.

local MODULES = { "store", "stats", "errors", "project_history", "tags", "favorites" }

local function instance()
  for _, name in ipairs(MODULES) do
    package.loaded["cmdlog.core." .. name] = nil
  end
  local it = {}
  for _, name in ipairs(MODULES) do
    it[name] = require("cmdlog.core." .. name)
  end
  return it
end

return function(H)
  local function same(got, want, message)
    H.eq(vim.inspect(got), vim.inspect(want), message)
  end
  local config = require("cmdlog.config")
  local saved = vim.deepcopy(config.options)
  local dir = vim.fn.tempname() .. "-cmdlog-shared"
  vim.fn.mkdir(dir, "p")

  local function fresh(case)
    for _, key in ipairs({ "stats", "errors", "project_history", "favorite_tags", "favorites" }) do
      config.options[key .. "_path"] = ("%s/%s-%s.json"):format(dir, case, key)
    end
    config.options.project_scoped = { enabled = false }
  end
  local function read(key)
    local path = config.options[key .. "_path"]
    if vim.fn.filereadable(path) == 0 then return nil end
    return vim.json.decode(table.concat(vim.fn.readfile(path), "\n"))
  end

  -- several commands, no write until the flush
  fresh("batch")
  local a = instance()
  for _ = 1, 5 do
    a.stats.record("git status")
  end
  a.errors.record("nope", "E492")
  a.project_history.record("git status", "r")
  same(read("stats"), nil, "stats are not written per command")
  same(read("errors"), nil, "errors are not written per command")
  same(read("project_history"), nil, "project history is not written per command")
  same(a.stats.describe("git status"):match("used 5x") ~= nil, true, "pending counts show")
  same(a.errors.is_known_bad("nope"), true, "a pending error shows")
  same(a.store.flush_all(), true, "flush")
  same(read("stats")["git status"].count, 5, "one write holds all of them")
  same(read("errors"), { nope = "E492" }, "errors written")
  same(read("project_history"), { r = { "git status" } }, "project history written")

  -- two instances that both read before either wrote
  fresh("two")
  a = instance()
  local b = instance()
  for _, it in ipairs({ a, b }) do
    it.stats.by_frequency()
    it.errors.is_known_bad("x")
    it.project_history.record("shared", "r")
    it.tags.get_tags("cmd")
    it.favorites.load()
  end
  a.stats.record("shared")
  a.stats.record("only a")
  a.errors.record("only a", "E1")
  b.stats.record("shared")
  b.errors.record("only b", "E2")
  a.project_history.record("only a", "r")
  b.project_history.record("only b", "r")
  a.tags.add_tag("cmd", "from-a")
  b.tags.add_tag("cmd", "from-b")
  b.favorites.toggle("fav b")
  a.favorites.toggle("fav a")
  a.store.flush_all()
  b.store.flush_all()

  same(read("stats").shared.count, 2, "both runs are counted")
  same(read("stats")["only a"].count, 1, "the other instance's command stays")
  same(read("errors"), { ["only a"] = "E1", ["only b"] = "E2" }, "both errors")
  same(
    read("project_history").r,
    { "shared", "only a", "shared", "only b" },
    "both project histories"
  )
  same(read("favorite_tags").cmd, { "from-a", "from-b" }, "both tags")
  same(read("favorites"), { "fav b", "fav a" }, "both favorites")

  -- what another instance wrote shows up
  vim.wait(250)
  same(a.errors.is_known_bad("only b"), true, "the other instance's error is seen")
  same(a.favorites.load(), { "fav b", "fav a" }, "favorites are read again")

  -- "add" stays "add" when the other instance added the same command unseen
  fresh("toggle")
  a = instance()
  b = instance()
  a.favorites.load()
  b.favorites.toggle("same")
  a.favorites.toggle("same")
  same(read("favorites"), { "same" }, "the toggle does not remove what it never showed")

  -- undo and move work on what is on disk
  b.favorites.toggle("from b")
  same(a.favorites.move("same", 1), true, "move sees the other instance's entry")
  same(read("favorites"), { "from b", "same" }, "moved past it")

  -- another process holds the lock: nothing is lost, the next flush writes
  fresh("locked")
  a = instance()
  local lock = dir .. "/.locked-stats.json.lock"
  vim.fn.writefile({ "1" }, lock)
  a.stats.record("held")
  same(a.store.flush_all(20), false, "the flush reports the lock")
  same(read("stats"), nil, "and writes nothing")
  vim.fn.delete(lock)
  same(a.store.flush_all(), true, "the next flush")
  same(read("stats").held.count, 1, "writes the kept change")

  -- a command tracked while a write is under way is written by the next one
  fresh("during")
  a = instance()
  a.stats.record("first")
  local save = a.store.save_json
  a.store.save_json = function(...)
    a.store.save_json = save
    local ok = save(...)
    a.stats.record("meanwhile")
    return ok
  end
  a.store.flush_all()
  a.store.flush_all()
  same((read("stats") or {}).meanwhile ~= nil, true, "the change made during the write is kept")

  -- leaving Neovim, losing focus and the timer each write
  for _, event in ipairs({ "VimLeavePre", "FocusLost" }) do
    fresh(event)
    a = instance()
    a.stats.record("cmd")
    vim.api.nvim_exec_autocmds(event, { group = "cmdlog_store" })
    same((read("stats") or {}).cmd ~= nil, true, event .. " writes")
  end
  -- (a timer of the cases above may still be waiting with the long delay, so this instance
  -- is a new one and sets the delay before its first change)
  fresh("timer")
  a = instance()
  a.store.flush_delay_ms = 20
  a.stats.record("cmd")
  vim.wait(2000, function()
    return read("stats") ~= nil
  end, 10)
  same((read("stats") or {}).cmd ~= nil, true, "the timer writes")

  config.options = saved
  pcall(vim.api.nvim_del_augroup_by_name, "cmdlog_store")
  vim.fn.delete(dir, "rf")
  instance()
end
