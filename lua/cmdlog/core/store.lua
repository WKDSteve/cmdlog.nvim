---@module 'cmdlog.core.store'
--- Small shared JSON persistence helper for cmdlog's tracking modules
--- (project history, stats, error log).
---
--- All filesystem I/O goes through lib.nvim (fs.quarantine, fs.read,
--- fs.write.to_file), so this module carries no plenary.nvim dependency.
--- `fs.write.to_file` also creates missing parent directories, covering the
--- Windows/Unix mkdir edge cases itself.

local read_file = require("lib.nvim.fs.read")
local write_atomic = require("lib.nvim.fs.write.atomic")
local with_lock = require("lib.nvim.fs.with_lock")
local autocmd = require("lib.nvim.bindings.autocmd")
local expand_path = require("lib.nvim.cross.fs.expand_path")
local notify = require("lib.nvim.notify.safe").create_safe("[cmdlog.nvim.store]")

local M = {}

local uv = vim.uv or vim.loop

--- How long a change of a journal (see `M.journal`) waits before it is written. All changes
--- made in that time go out in one write; leaving Neovim or losing focus writes at once.
M.flush_delay_ms = 30000

-- How often a journal looks at its file again for what another Neovim wrote. A picker asks
-- once per entry, so not on every call.
local RECHECK_NS = 200 * 1000000

--- Whether there is no file at `target`. One that exists and cannot be read (no permission, held by
--- another program) is not missing: a caller that starts empty would overwrite it.
---@param target string  the expanded path
---@return boolean
function M.is_missing(target)
  local _, _, code = uv.fs_lstat(target)
  return code == "ENOENT"
end

--- Keep the bytes of a file that failed to load beside it: `<target>.corrupt`, then `.corrupt.2`,
--- `.3`, ... No backup is overwritten, and bytes that are kept already get no second copy.
---@param target string  the expanded path of the corrupt file
---@param content string
---@return string|nil backup_path  `nil` when there is no copy: `target` must not be replaced then
---@return string|nil err
function M.backup_corrupt(target, content)
  local found, quarantine = pcall(require, "lib.nvim.fs.quarantine")
  if not found then return nil, "lib.nvim.fs.quarantine is missing, update lib.nvim" end
  local backup_path, ok, err = quarantine(target, content)
  if not ok then return nil, tostring(err) end
  return backup_path, nil
end

-- Why a file could not be written, as last reported: a journal tries again with every flush.
---@type table<string, string>
local reported = {}

--- Load a JSON file from disk.
---
--- `err` distinguishes "nothing to load" (file missing or empty -- `default`
--- is the right, unsurprising answer) from "load failed" (file exists but
--- isn't valid JSON, or decodes fine but fails `validate`). Every consumer
--- of this module is a load-modify-save cycle: it calls this, mutates the
--- result, and hands the WHOLE table to `save_json`, which rewrites the
--- whole file -- collapsing all these cases to the same empty `default`
--- means the very next write silently replaces a corrupt file with a
--- near-empty one. On a decode failure, or a `validate` rejection, the
--- original bytes are backed up (`M.backup_corrupt`), so that loss stays
--- recoverable even though the caller still gets `default` back this
--- session. `must_stay` says that the file may not be rewritten: it cannot be
--- read, or it is corrupt and there is no backup.
---
--- `validate` covers corruption `json_decode` can't see by itself: valid
--- JSON of the wrong shape (e.g. a JSON `null`/number where a caller
--- expected a list or a record) decodes cleanly and would otherwise pass
--- through as if it were legitimate data, still losing the original bytes
--- on the next save with no backup and no trace (ERR-11) -- exactly the
--- decode-failure case above, just one layer up.
---
--- Named instead of an inline `(fun(decoded: any): boolean)|nil` (LLS-13):
--- that form is read as `fun(decoded: any): boolean|nil`, the union landing
--- on the return value instead of on `validate` itself being optional.
---@alias Cmdlog.Store.Validate fun(decoded: any): boolean
---@param path string
---@param default any Value returned when the file is missing/empty/invalid
---@param validate Cmdlog.Store.Validate|nil Optional shape check run on a
---  successfully decoded value; a `false` result is treated the same as a
---  decode failure.
---@return any data
---@return string|nil err `nil` when the file is missing or empty; set when
---  it exists but could not be decoded or decoded to the wrong shape.
---@return boolean|nil must_stay
function M.load_json(path, default, validate)
  -- expand_path, not vim.fn.expand (SEC-34): every caller passes a
  -- config.options.*_path value (stats_path, tags_path, errors_path,
  -- project_history_path, favorite_tags_path, ...) -- the identical hazard
  -- class already fixed in core/favorites.lua: vim.fn.expand() runs
  -- backtick spans through &shell and treats a leading '#'/'%' as a Vim
  -- cmdline special, neither of which belongs on a config value.
  local target = expand_path(path)

  if M.is_missing(target) then return default, nil end

  local content = read_file(target)
  -- Not "nothing to load": a file that is there but cannot be read must not be rewritten.
  if content == nil then return default, "unreadable: " .. target, true end
  if content == "" then return default, nil end

  local ok_json, decoded = pcall(vim.fn.json_decode, content)
  local reason = nil
  if not ok_json or decoded == nil then
    reason = "invalid JSON"
  elseif validate and not validate(decoded) then
    reason = "unexpected shape"
  end

  if reason then
    local backup_path, backup_err = M.backup_corrupt(target, content)
    if not backup_path then
      if reported[target] ~= backup_err then
        reported[target] = backup_err
        notify.error(
          ("'%s' is %s and could not be backed up, changes are not saved: %s"):format(
            target,
            reason,
            backup_err
          )
        )
      end
      return default, reason .. ": not backed up", true
    end
    reported[target] = nil
    notify.error(("'%s' is %s; original kept at '%s'"):format(target, reason, backup_path))
    return default, reason .. ": original kept at " .. backup_path
  end

  return decoded, nil
end

--- Save a value as JSON to disk, creating parent directories as needed. Atomic: another
--- Neovim reading the file sees the old or the new content, never a half-written one.
---@param path string
---@param data any
---@return boolean success
function M.save_json(path, data)
  local encoded = vim.fn.json_encode(data)
  -- expand_path, not vim.fn.expand (SEC-34) -- see M.load_json above; the
  -- cache key/write target for the same config path must resolve the same
  -- way in both functions.
  local target = expand_path(path)

  local ok, err = write_atomic(target, encoded, { mkdirp = true })
  if not ok then
    notify.error(("Failed to write '%s': %s"):format(tostring(path), tostring(err)))
    return false
  end

  return true
end

--- What tells one version of a file from the next; "" while there is none.
---@param target string  the expanded path
---@return string
function M.stamp(target)
  local st = uv.fs_stat(target)
  if not st then return "" end
  return ("%.0f:%d:%d.%d"):format(st.ino, st.size, st.mtime.sec, st.mtime.nsec)
end

---@alias Cmdlog.Store.Op fun(data: table) One change, applied to the decoded content of a file.

---@class Cmdlog.Store.Journal
---@field view fun(): table  The file's content plus the changes not written yet.
---@field change fun(op: Cmdlog.Store.Op) Apply `op` to the view now, write it later.
---@field flush fun(wait_ms?: integer): boolean Write the pending changes now.

---@type table<Cmdlog.Store.Journal, true> Journals with changes that are not on disk.
local dirty = {}
local timer_pending = false
local hooks_installed = false

local function schedule_flush()
  if timer_pending then return end
  timer_pending = true
  vim.defer_fn(function()
    timer_pending = false
    M.flush_all()
  end, M.flush_delay_ms)
end

--- Write the pending changes of every journal.
---@param wait_ms? integer  how long to wait for another Neovim that is writing
---@return boolean ok  false if some changes are still pending
function M.flush_all(wait_ms)
  local ok = true
  for journal in pairs(dirty) do
    if journal.flush(wait_ms) then
      dirty[journal] = nil
    else
      ok = false
    end
  end
  if not ok then schedule_flush() end
  return ok
end

local function install_hooks()
  if hooks_installed then return end
  hooks_installed = true
  local group = autocmd.group("cmdlog_store", true)
  autocmd.create("VimLeavePre", function()
    M.flush_all(2000)
  end, { group = group, desc = "Write cmdlog's pending tracking data before exit" })
  -- Another Neovim gets the focus: let it find what was run here.
  autocmd.create({ "FocusLost", "VimSuspend" }, function()
    M.flush_all()
  end, { group = group, desc = "Write cmdlog's pending tracking data" })
end

--- A JSON file that several Neovim instances change. A change is kept as an operation and,
--- when it is written, applied to what is on disk THEN, under a lock: nobody overwrites what
--- another instance added since this one read the file. Changes are collected for
--- `flush_delay_ms` instead of rewriting the whole file for every one.
---@param path_of fun(): string  the configured path, asked on every use
---@param validate Cmdlog.Store.Validate|nil  see `M.load_json`
---@return Cmdlog.Store.Journal
function M.journal(path_of, validate)
  ---@type table<string, string>
  local expanded = {}
  ---@type table<string, { data: table?, stamp: string?, checked: number, pending: Cmdlog.Store.Op[] }>
  local states = {}

  local function replay(data, pending)
    for _, op in ipairs(pending) do
      op(data)
    end
  end

  local function current()
    local raw = path_of()
    local target = expanded[raw]
    if not target then
      target = expand_path(raw)
      expanded[raw] = target
    end

    local state = states[target]
    if not state then
      state = { checked = 0, pending = {} }
      states[target] = state
    end

    local now = uv.hrtime()
    if state.data and now - state.checked < RECHECK_NS then return state end
    local stamp = M.stamp(target)
    if not state.data or state.stamp ~= stamp then
      local data, err = M.load_json(target, {}, validate)
      replay(data, state.pending)
      state.data = data
      -- an unreadable file is tried again, even if it does not change
      state.stamp = not (err and err:find("^unreadable")) and stamp or nil
    end
    state.checked = now
    return state
  end

  local journal = {}

  function journal.view()
    return current().data
  end

  function journal.flush(wait_ms)
    local all = true
    for target, state in pairs(states) do
      if #state.pending > 0 then
        local done, err, info = with_lock(target, function()
          local data, load_err, must_stay = M.load_json(target, {}, validate)
          if must_stay then
            -- a missing backup was reported by `load_json`
            return nil, load_err and load_err:find("^unreadable") and load_err or nil
          end
          local written = #state.pending
          replay(data, state.pending)
          if not M.save_json(target, data) then return nil end
          -- A write can run the event loop (a rename is retried): what was changed
          -- meanwhile is not in the file and stays pending.
          local later = vim.list_slice(state.pending, written + 1)
          replay(data, later)
          state.data, state.stamp, state.pending = data, M.stamp(target), later
          if #later > 0 then all = false end
          return true
        end, { wait_ms = wait_ms or 500 })
        if not done then
          all = false
          -- someone else is writing right now: the next attempt will do
          if err and not (info and info.retryable) and reported[target] ~= err then
            reported[target] = err
            notify.error(("Changes to '%s' are not saved: %s"):format(target, err))
          end
        else
          reported[target] = nil
        end
      end
    end
    return all
  end

  function journal.change(op)
    local state = current()
    op(state.data)
    state.pending[#state.pending + 1] = op
    dirty[journal] = true
    install_hooks()
    -- while Neovim exits there is no later
    if vim.v.exiting ~= vim.NIL then
      M.flush_all(2000)
    else
      schedule_flush()
    end
  end

  return journal
end

return M
