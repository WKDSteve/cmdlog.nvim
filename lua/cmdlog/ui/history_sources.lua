---@module 'cmdlog.ui.history_sources'
--- Builders for the history pickers. The six pickers (`history`, `shell`, `all`,
--- each plain and `_unique`) differ only in their sources, the title, whether
--- duplicates are dropped and whether the prompt cycles on to the next source;
--- everything else (favorites first, delete adapter, open) is shared here.

local favorites = require("cmdlog.core.favorites")
local history_mod = require("cmdlog.core.history")
local shell_mod = require("cmdlog.core.shell")
local extra_files = require("cmdlog.core.extra_files")
local utils = require("cmdlog.core.utils")
local process_list = utils.process_list
local picker_utils = require("cmdlog.ui.picker_utils")
local cycle = require("cmdlog.ui.cycle")
local notify = require("lib.nvim.notify.safe").create_safe("[cmdlog.nvim]")

local M = {}

--- Adapts synchronous `history.delete_entry` (returns a boolean) to the async
--- `(cmd, on_done, opts)` contract the picker mappings call. Nothing to
--- confirm (`:history` is in-memory, no file rewritten), so `opts` is ignored.
---@param cmd string
---@param on_done fun(ok: boolean, err: string|nil)
---@return nil
local function delete_from_nvim_history(cmd, on_done)
  on_done(history_mod.delete_entry(cmd) == true, nil)
end

--- Swaps argument order: `shell.delete_entry` takes `(cmd, opts, on_done)`,
--- the picker mappings call `(cmd, on_done, opts)`. A success can come with a
--- note on what stayed in the file; the mappings drop it, so it is shown here.
---@param cmd string
---@param on_done fun(ok: boolean, err: string|nil)
---@param opts? { skip_confirm?: boolean }
---@return nil
local function delete_from_shell_history(cmd, on_done, opts)
  shell_mod.delete_entry(cmd, opts, function(ok, err)
    if ok and err then notify.warn(err) end
    on_done(ok, err)
  end)
end

---@internal
--- Whether `err` of `shell.delete_entry` only says that the shell history does not hold the entry.
---@param err string|nil
---@return boolean
local function nothing_to_delete(err)
  return err ~= nil
    and (err:find("^not found in ") ~= nil or err == "no shell history file detected")
end

---@internal
--- Best-effort delete across both underlying history sources: a combined-view
--- entry might originate from Neovim's `:` history, the shell history file, or
--- both. Neither call prompts/errors when `cmd` isn't found in that source.
---
--- The shell half goes first: it is the one that asks, and a "No" there leaves
--- Neovim's history alone too.
---@param cmd string
---@param on_done fun(ok: boolean, err: string|nil)
---@param opts? { skip_confirm?: boolean }  forwarded to the shell half, which
---       is the only one that rewrites a file and therefore confirms
local function delete_from_any_history(cmd, on_done, opts)
  shell_mod.delete_entry(cmd, opts, function(shell_ok, shell_err)
    if not shell_ok and shell_err == "cancelled" then
      on_done(false, shell_err)
      return
    end
    local nvim_ok = history_mod.delete_entry(cmd)
    -- deleted from the shell file, but not every line that reads the same
    if shell_ok and shell_err then notify.warn(shell_err) end
    if nvim_ok or shell_ok then
      -- deleted from Neovim's history only: the entry is still in the shell file, say so
      if not shell_ok and not nothing_to_delete(shell_err) then
        notify.warn(
          ("Removed from Neovim's history only, the shell history is unchanged: %s"):format(
            tostring(shell_err)
          )
        )
      end
      on_done(true)
    else
      on_done(false, shell_err)
    end
  end)
end

---@class Cmdlog.HistorySource
---@field raw fun(): string[]            # the unprocessed entries
---@field extras? fun(): string[]        # file-based entries appended after them
---@field delete fun(cmd: string, on_done: fun(ok: boolean, err: string|nil), opts?: table)

---@type table<string, Cmdlog.HistorySource>
local SOURCES = {
  nvim = {
    -- looked up per call, so a replaced module function is picked up
    raw = function()
      return history_mod.get_command_history()
    end,
    extras = function()
      return extra_files.get_history()
    end,
    delete = delete_from_nvim_history,
  },
  shell = {
    raw = function()
      return shell_mod.get_shell_history()
    end,
    delete = delete_from_shell_history,
  },
}

---@class Cmdlog.HistoryPickerSpec
---@field source "nvim"|"shell"
---@field unique boolean
---@field title string
---@field cycle_name? string   # attach `mappings.cycle_source` under this name (unique pickers)

--- A picker over one history source, favorites first. Returns the `show` function.
---@param spec Cmdlog.HistoryPickerSpec
---@return fun(initial_text?: string)
function M.single(spec)
  local source = SOURCES[spec.source]
  local show
  show = function(initial_text)
    local favs = favorites.load()
    local entries = process_list(source.raw(), { unique = spec.unique })

    local combined = vim.list_extend(vim.deepcopy(favs), entries)
    if source.extras then combined = vim.list_extend(combined, source.extras()) end
    -- A favorite sits in its own block on top: `unique` means it does not come
    -- back further down, and neither does an extra-file entry the history holds.
    if spec.unique then combined = utils.deduplicate_list(combined) end

    local mappings = require("cmdlog.ui.mappings")(show, source.delete)
    picker_utils.open_picker(combined, favs, {
      prompt_title = spec.title,
      fzf_prompt = spec.title .. "> ",
      default_text = spec.cycle_name and initial_text or nil,
      binds = { delete = true, cycle = spec.cycle_name ~= nil },
      attach_mappings = spec.cycle_name and function(prompt_bufnr, map)
        cycle.attach(prompt_bufnr, map, spec.cycle_name)
        return mappings(prompt_bufnr, map)
      end or mappings,
    })
  end
  return show
end

--- A picker over every source: favorites, Neovim history, shell history, extra
--- files, each block labelled with its origin. With `unique`, an entry that an
--- earlier block already holds is dropped from the later ones.
---@param spec { unique: boolean, title: string }
---@return fun()
function M.all(spec)
  local show
  show = function()
    local favs = favorites.load()
    local blocks = {
      {
        origin = "nvim",
        label = "nvim history",
        entries = process_list(history_mod.get_command_history(), { unique = spec.unique }),
      },
      {
        origin = "shell",
        label = "shell history",
        entries = process_list(shell_mod.get_shell_history(), { unique = spec.unique }),
      },
      {
        origin = "extra",
        label = "extra files",
        -- a fresh list: `list_extend` would otherwise grow a table the module may cache
        entries = vim.list_extend(
          vim.list_extend({}, extra_files.get_history()),
          extra_files.get_all()
        ),
      },
    }

    local combined = {}
    local set = {}
    -- The origin label of each row, by its position in `combined`: with duplicates the same command stands in more
    -- than one block. Favorite rows have none.
    local origins = {}
    local sections = { { label = "favorites", count = #favs } }

    for _, f in ipairs(favs) do
      table.insert(combined, f)
      set[f] = true
    end
    for _, block in ipairs(blocks) do
      -- Actual per-block insertion count (after cross-source dedup), for the
      -- section dividers: dedup may drop entries an earlier block already holds.
      local count = 0
      for _, entry in ipairs(block.entries) do
        if not (spec.unique and set[entry]) then
          table.insert(combined, entry)
          set[entry] = true
          origins[#combined] = block.origin
          count = count + 1
        end
      end
      sections[#sections + 1] = { label = block.label, count = count }
    end

    picker_utils.open_picker(combined, favs, {
      prompt_title = spec.title,
      fzf_prompt = spec.title .. "> ",
      -- Distinguishes nvim/shell/extra-file origin for entries that aren't
      -- favorites (favorites already carry the ★ marker).
      labels = origins,
      -- "── nvim history ──" / "── shell history ──" divider rows at each
      -- block boundary (Telescope only, and only while the prompt is empty —
      -- see picker_utils' module doc), on top of the per-entry origin label.
      sections = picker_utils.section_dividers(sections),
      binds = { delete = true },
      attach_mappings = require("cmdlog.ui.mappings")(show, delete_from_any_history),
    })
  end
  return show
end

return M
