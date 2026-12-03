-- colemak_dh.nvim
--
-- Keeps vim's hjkl block on the physical hjkl keys under Colemak-DH.
--
-- Colemak-DH (ANSI) puts these letters on the home row:
--
--     a r s t g   m n e i o
--
-- The physical h/j/k/l keys therefore type m/n/e/i. Vim binds motions by
-- character, so without help those keys run mark/next-match/end-of-word/insert
-- instead of moving the cursor. This plugin remaps nine letters as one
-- permutation: the cursor keys go back to the physical hjkl block, and each
-- displaced command moves to a free spot:
--
--     typed  does                 typed  does
--     m      left   (h)           h      set mark       (m)
--     n      down   (j)           k      next match     (n)
--     e      up     (k)           j      end of word    (e)
--     i      right  (l)           u      insert         (i)
--                                 l      undo           (u)
--
-- Uppercase follows (M = H, I = L, K = N, U = I, ...), and so do the second
-- keys of the `g` and `<C-w>` prefixes (gn = gj, <C-w>m = <C-w>h, ...).
--
-- Each target key is cloned from whatever the config already has on the action
-- key, so LazyVim's wrapped-line j/k, its H/L buffer switching, and its n/N
-- search keys keep working at their new positions.

local M = {}

--- Typed key -> vim action, as ordered pairs. Single lowercase letters only.
--- Contract: the typed letters and the action letters are the same set, each
--- used once, so every default command stays reachable (see `M.validate`).
M.default_keys = {
  { "m", "h" },
  { "n", "j" },
  { "e", "k" },
  { "i", "l" },
  { "h", "m" },
  { "k", "n" },
  { "j", "e" },
  { "u", "i" },
  { "l", "u" },
}

local defaults = {
  enabled = true,
  modes = { "n", "x", "o" },
  keys = M.default_keys,
  uppercase = true,
  -- Prefixes whose second key is remapped the same way.
  prefixes = { "g", "<C-w>" },
  disable_filetypes = { "TelescopePrompt" },
}

local descriptions = {
  h = "cursor left",
  j = "cursor down",
  k = "cursor up",
  l = "cursor right",
  m = "set mark",
  n = "next search match",
  e = "end of word",
  i = "insert",
  u = "undo",
}

-- `saved` holds what each typed key did before apply(), so unapply() can put it
-- back exactly; `applied` says whether the maps are live.
local state = { opts = nil, applied = false, saved = {} }

--- Assert that `keys` is a permutation of single lowercase letters.
--- Precondition: `keys` is a list of `{ typed, action }` string pairs.
--- Postcondition: returns nothing. Throws if a pair is malformed or a letter is
--- typed twice, performed twice, or typed but never performed (or the reverse),
--- since any of those would make a vim command unreachable.
function M.validate(keys)
  local typed, action = {}, {}
  for i, pair in ipairs(keys) do
    local t, a = pair[1], pair[2]
    assert(
      type(t) == "string" and t:match("^%l$") and type(a) == "string" and a:match("^%l$"),
      ("colemak_dh: keys[%d] must be a pair of lowercase letters"):format(i)
    )
    assert(not typed[t], ("colemak_dh: '%s' is typed twice"):format(t))
    assert(not action[a], ("colemak_dh: '%s' is the action of two keys"):format(a))
    typed[t], action[a] = true, true
  end
  for t in pairs(typed) do
    assert(action[t], ("colemak_dh: '%s' is typed but its command is unreachable"):format(t))
  end
end

--- Flatten the key table into `{ lhs, action }` rows: plain letters, their
--- uppercase forms, and the same under each prefix.
local function plan_rows(opts)
  local rows = {}
  local function add(prefix, t, a)
    table.insert(rows, { prefix .. t, prefix .. a })
    if opts.uppercase then
      table.insert(rows, { prefix .. t:upper(), prefix .. a:upper() })
    end
  end
  for _, pair in ipairs(opts.keys) do
    add("", pair[1], pair[2])
    for _, prefix in ipairs(opts.prefixes) do
      add(prefix, pair[1], pair[2])
    end
  end
  return rows
end

--- The global mapping of `lhs` in `mode`, or nil. Buffer-local maps are not
--- global behaviour, so they are ignored.
local function global_map(mode, lhs)
  local map = vim.fn.maparg(lhs, mode, false, true)
  if next(map) == nil or map.buffer == 1 then
    return nil
  end
  return map
end

local function set_clone(mode, lhs, map)
  vim.keymap.set(mode, lhs, map.callback or map.rhs, {
    expr = map.expr == 1,
    silent = map.silent == 1,
    nowait = map.nowait == 1,
    remap = map.noremap == 0,
    desc = map.desc,
  })
end

local function apply(opts)
  local rows = plan_rows(opts)

  -- Read everything before writing anything: a target key's mapping may sit on
  -- a key that is itself about to be overwritten.
  local plan = {}
  for _, mode in ipairs(opts.modes) do
    for _, row in ipairs(rows) do
      table.insert(plan, {
        mode = mode,
        lhs = row[1],
        action = row[2],
        target = global_map(mode, row[2]),
        previous = global_map(mode, row[1]),
      })
    end
  end

  state.saved = {}
  for _, p in ipairs(plan) do
    table.insert(state.saved, { mode = p.mode, lhs = p.lhs, previous = p.previous })
    if p.target then
      set_clone(p.mode, p.lhs, p.target)
    else
      vim.keymap.set(p.mode, p.lhs, p.action, { noremap = true, silent = true })
    end
  end

  if #opts.disable_filetypes > 0 then
    vim.api.nvim_create_autocmd("FileType", {
      pattern = opts.disable_filetypes,
      group = vim.api.nvim_create_augroup("ColemakDHDisable", { clear = true }),
      callback = function(ev)
        -- A buffer-local self-mapping shadows the global remap, so these
        -- buffers keep every key's literal behaviour.
        for _, pair in ipairs(opts.keys) do
          local t = pair[1]
          vim.keymap.set(opts.modes, t, t, { buffer = ev.buf, noremap = true })
          if opts.uppercase then
            vim.keymap.set(opts.modes, t:upper(), t:upper(), { buffer = ev.buf, noremap = true })
          end
        end
      end,
    })
  end
end

local function unapply()
  for i = #state.saved, 1, -1 do
    local s = state.saved[i]
    pcall(vim.keymap.del, s.mode, s.lhs)
    if s.previous then
      vim.fn.mapset(s.mode, false, s.previous)
    end
  end
  state.saved = {}
  pcall(vim.api.nvim_del_augroup_by_name, "ColemakDHDisable")
end

function M.help()
  local opts = state.opts or defaults
  local lines = { "Colemak-DH navigation remap", "" }
  for _, pair in ipairs(opts.keys) do
    local t, a = pair[1], pair[2]
    table.insert(lines, string.format("%s  ->  %-18s (vim default: %s)", t, descriptions[a] or a, a))
  end
  if opts.uppercase then
    table.insert(lines, "")
    table.insert(lines, "Uppercase follows: M = H, I = L, K = N, U = I, ...")
  end
  if #opts.prefixes > 0 then
    table.insert(lines, string.format("Also after: %s  (e.g. gn = gj, <C-w>m = <C-w>h)", table.concat(opts.prefixes, " ")))
  end
  table.insert(lines, "")
  table.insert(lines, string.format("Remap currently: %s", state.applied and "ENABLED" or "DISABLED"))
  table.insert(lines, ":ColemakDHToggle to flip")

  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  local width = 0
  for _, l in ipairs(lines) do
    width = math.max(width, #l)
  end
  vim.api.nvim_open_win(buf, true, {
    relative = "editor",
    width = width + 2,
    height = #lines,
    row = math.floor((vim.o.lines - #lines) / 2),
    col = math.floor((vim.o.columns - width) / 2),
    style = "minimal",
    border = "rounded",
    title = " colemak-dh ",
  })
  vim.keymap.set("n", "q", "<cmd>close<cr>", { buffer = buf, silent = true })
  vim.keymap.set("n", "<esc>", "<cmd>close<cr>", { buffer = buf, silent = true })
end

--- @param opts table|nil overrides for `defaults`; `keys` is checked by `M.validate`.
function M.setup(opts)
  local merged = vim.tbl_deep_extend("force", {}, defaults, opts or {})
  -- tbl_deep_extend would merge list-valued `keys` element-wise; take the caller's whole.
  if opts and opts.keys then
    merged.keys = opts.keys
  end
  M.validate(merged.keys)

  if state.applied then
    unapply()
    state.applied = false
  end
  state.opts = merged
  if merged.enabled then
    apply(merged)
    state.applied = true
  end

  vim.api.nvim_create_user_command("ColemakDHToggle", function()
    M.toggle()
  end, { desc = "Toggle Colemak-DH hjkl navigation remap" })

  vim.api.nvim_create_user_command("ColemakDHHelp", function()
    M.help()
  end, { desc = "Show Colemak-DH remap cheat sheet" })
end

function M.toggle()
  if not state.opts then
    return
  end
  if state.applied then
    unapply()
    state.applied = false
    vim.notify("colemak-dh: navigation remap disabled", vim.log.levels.INFO)
  else
    apply(state.opts)
    state.applied = true
    vim.notify("colemak-dh: navigation remap enabled", vim.log.levels.INFO)
  end
end

return M
