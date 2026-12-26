---@module 'cmdlog.ui.mappings'
--- Factory for a Telescope attach_mappings function.

local notify = require("lib.nvim.notify.safe").create_safe("[cmdlog.nvim.mappings]")

---Telescope binds its default keys (and the `mappings` of the user's Telescope setup) after an attach_mappings, as
---buffer-local mappings like ours. One of them that starts with a cmdlog key (`<C-r><C-w>` for the refresh `<C-r>`)
---made that key wait 'timeoutlen' (1 s by default), and `nowait` does not help against a buffer-local mapping
---defined later. Claiming such a key with `false` keeps Telescope from binding it in a cmdlog picker.
---@param telescope_map function The `map` Telescope hands to attach_mappings
---@param bound string[] The insert-mode keys cmdlog bound in this picker
local function claim_longer(telescope_map, bound)
  local ok_m, tmappings = pcall(require, "telescope.mappings")
  local ok_c, tconfig = pcall(require, "telescope.config")
  local sources = {
    ok_m and type(tmappings.default_mappings) == "table" and tmappings.default_mappings.i or {},
    ok_c and type(tconfig.values.mappings) == "table" and tconfig.values.mappings.i or {},
  }
  local function raw(key)
    return vim.api.nvim_replace_termcodes(key, true, true, true)
  end
  for _, lhs in ipairs(bound) do
    local short = raw(lhs)
    for _, keys in ipairs(sources) do
      for key in pairs(keys) do
        local long = raw(key)
        if #long > #short and long:sub(1, #short) == short then telescope_map("i", key, false) end
      end
    end
  end
end

--- Creates a Telescope attach_mappings function.
--- Every key is read from `config.options.mappings`, so users can remap or
--- disable (set to `false`) any of them; `mappings.enabled = false` turns the
--- whole set off.
--- @param refresh_fn function Function to refresh the picker
--- @param delete_fn? fun(cmd: string, on_done: fun(ok: boolean, err: string|nil), opts?: { skip_confirm?: boolean }) Deletes `cmd`
---        from its underlying history source (async: may show a confirmation dialog first);
---        `on_done` receives `ok` and an optional error message. Pickers that have no sensible
---        delete target (e.g. the favorites picker, where <Tab> already removes) can omit this
---        — the delete mapping is then simply not bound.
--- @param opts? { tag?: boolean, reorder?: boolean } `tag = true` binds
---        `mappings.tag` to prompt for a tag and attach it to the selected command. `reorder =
---        true` binds `mappings.move_favorite_up/down` to swap the selected favorite's position
---        in the persisted order. Both are set only by the favorites picker: tags and ordering
---        are stored per favorite, so applying them to a command that is not one has nothing
---        to attach to.
--- @return function
return function(refresh_fn, delete_fn, opts)
  return function(prompt_bufnr, telescope_map)
    local bound = {}
    ---Every cmdlog key acts at once: `nowait` against a longer global mapping, `claim_longer` (at the end) against
    ---the longer ones Telescope binds after this function.
    ---@param mode string
    ---@param lhs string
    ---@param fn function
    local function map(mode, lhs, fn)
      telescope_map(mode, lhs, fn, { nowait = true })
      bound[#bound + 1] = lhs
    end
    local actions = require("telescope.actions")
    local state = require("telescope.actions.state")
    local favorites = require("cmdlog.core.favorites")
    local mappings = require("cmdlog.config").options.mappings

    --- Closes the picker only if the prompt buffer -- and therefore the
    --- picker -- is still around. A callback deferred past an async
    --- confirmation dialog (core.shell's cmdlog.ui.confirm.ask) or `vim.ui.input`
    --- can land after the user has already closed the picker some other
    --- way in the meantime (ERR-33: re-validate the handle at execution
    --- time, not just at capture time).
    ---@internal
    local function safe_close()
      if vim.api.nvim_buf_is_valid(prompt_bufnr) and state.get_current_picker(prompt_bufnr) then
        actions.close(prompt_bufnr)
      end
    end

    ---@internal
    -- What is selected in THIS picker, nil until its list is there. state.get_selected_entry() is one global
    -- for all pickers and still names the entry of the last one until then.
    local function selected_entry()
      local picker = state.get_current_picker(prompt_bufnr)
      return picker and picker:get_selection()
    end

    if not mappings.enabled then return true end

    if mappings.select then
      map("i", mappings.select, function()
        local selected = selected_entry()
        -- a section divider: nothing to take, the list stays open
        if selected and selected.value == false then return end
        actions.close(prompt_bufnr)
        if selected and selected.value then
          -- Feed the selected command back into the command-line
          require("cmdlog.ui.picker_utils").feed_cmdline(selected.value)
        end
      end)
    end

    if mappings.toggle_favorite then
      map("i", mappings.toggle_favorite, function()
        local selected = selected_entry()
        if selected and selected.value then
          favorites.toggle(selected.value)
          actions.close(prompt_bufnr)
          vim.schedule(refresh_fn) -- Refresh the picker
        end
      end)
    end

    if mappings.refresh then
      map("i", mappings.refresh, function()
        actions.close(prompt_bufnr)
        vim.schedule(refresh_fn) -- Refresh manually
      end)
    end

    if mappings.undo_favorite then
      map("i", mappings.undo_favorite, function()
        if favorites.undo_last_toggle() then
          actions.close(prompt_bufnr)
          vim.schedule(refresh_fn)
        else
          notify.info("Nothing to undo")
        end
      end)
    end

    if mappings.move_favorite_up and opts and opts.reorder then
      map("i", mappings.move_favorite_up, function()
        local selected = selected_entry()
        if selected and selected.value and favorites.move(selected.value, -1) then
          actions.close(prompt_bufnr)
          vim.schedule(refresh_fn)
        end
      end)
    end

    if mappings.move_favorite_down and opts and opts.reorder then
      map("i", mappings.move_favorite_down, function()
        local selected = selected_entry()
        if selected and selected.value and favorites.move(selected.value, 1) then
          actions.close(prompt_bufnr)
          vim.schedule(refresh_fn)
        end
      end)
    end

    -- gitsuite.nvim's lazygit for the project root (GS-27) -- project picker
    -- only (`opts.lazygit`), the same "shared factory, feature-specific opt
    -- flag" shape `tag`/`reorder` already use above. Optional soft
    -- dependency: `pcall(require, ...)` degrades to a notification, never an
    -- error, when gitsuite.nvim is not installed.
    if mappings.lazygit and opts and opts.lazygit then
      map("i", mappings.lazygit, function()
        local git_root = require("cmdlog.core.project_history").get_git_root()
        if not git_root then return end

        local ok, ui = pcall(require, "gitsuite.features.ui")
        if not ok then
          notify.info(
            'gitsuite.nvim is not installed -- install "WKDSteve/gitsuite.nvim" to use this mapping'
          )
          return
        end

        actions.close(prompt_bufnr)
        ui.lazygit(git_root)
      end)
    end

    if mappings.tag and opts and opts.tag then
      map("i", mappings.tag, function()
        local selected = selected_entry()
        if not selected or not selected.value then return end
        vim.ui.input({ prompt = "Add tag: " }, function(tag)
          if tag and tag ~= "" then
            require("cmdlog.core.tags").add_tag(selected.value, tag)
            safe_close()
            vim.schedule(refresh_fn)
          end
        end)
      end)
    end

    -- Multi-select. Telescope's own default for this is <Tab>, which is
    -- already toggle_favorite here, so it needs its own key. Pairing the
    -- toggle with a move is telescope's standard idiom: marking a run of
    -- entries otherwise means alternating between two keys.
    if mappings.toggle_selection then
      map("i", mappings.toggle_selection, function()
        actions.toggle_selection(prompt_bufnr)
        actions.move_selection_worse(prompt_bufnr)
      end)
    end

    if mappings.delete and delete_fn then
      map("i", mappings.delete, function()
        local targets = {}

        -- Multi-selection wins when there is one; otherwise the entry under
        -- the cursor, which is what this key has always done.
        local picker = state.get_current_picker(prompt_bufnr)
        local multi = picker and picker:get_multi_selection() or {}
        if #multi > 0 then
          for _, entry in ipairs(multi) do
            if entry.value then targets[#targets + 1] = entry.value end
          end
        else
          local selected = selected_entry()
          if selected and selected.value then targets[1] = selected.value end
        end

        if #targets == 0 then return end

        ---Delete everything in `targets`, then close and refresh once.
        ---
        ---`skip_confirm` is passed for a batch because the batch has already
        ---been confirmed as a whole -- without it, deleting five entries
        ---would ask five separate questions.
        ---@param skip_confirm boolean
        local function run(skip_confirm)
          local remaining = #targets
          local deleted, failures = 0, {}

          local function finish()
            if deleted > 0 then
              safe_close()
              vim.schedule(refresh_fn)
            end
            -- "cancelled" is the user's own answer to a confirmation, not a
            -- failure worth reporting back at them.
            local real = vim.tbl_filter(function(e)
              return e ~= "cancelled"
            end, failures)
            if #real > 0 then
              notify.warn(
                ("Could not delete %d of %d entr%s: %s"):format(
                  #real,
                  #targets,
                  #targets == 1 and "y" or "ies",
                  table.concat(real, "; ")
                )
              )
            end
          end

          for _, cmd in ipairs(targets) do
            delete_fn(cmd, function(ok, err)
              if ok then
                deleted = deleted + 1
              else
                failures[#failures + 1] = tostring(err or "unknown error")
              end
              remaining = remaining - 1
              if remaining == 0 then finish() end
            end, { skip_confirm = skip_confirm })
          end
        end

        if #targets == 1 then
          run(false)
          return
        end

        -- cmdlog.ui.confirm answers through lib.nvim's shared dialog (`dialog.yesno`): anything
        -- but an explicit yes is a no, and vim.ui.select takes over if the dialog cannot open.
        require("cmdlog.ui.confirm").ask({
          question = ("Delete %d selected entries from their underlying history?"):format(#targets),
          on_answer = function(yes)
            if yes then run(true) end
          end,
        })
      end)
    end

    -- bound by cmdlog.ui.cycle in the same attach_mappings
    if mappings.cycle_source then bound[#bound + 1] = mappings.cycle_source end
    claim_longer(telescope_map, bound)
    return true
  end
end
