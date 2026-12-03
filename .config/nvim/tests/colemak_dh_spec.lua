-- Run: nvim -l ~/.config/nvim/tests/colemak_dh_spec.lua   (exit 0 = pass)
vim.opt.rtp:prepend(vim.fn.stdpath("config"))
local M = require("colemak_dh")

local failures = 0
local function check(name, ok, detail)
  if not ok then
    failures = failures + 1
    print("FAIL: " .. name .. (detail and (" -> " .. tostring(detail)) or ""))
  end
end

local function fresh(lines)
  vim.cmd("enew!")
  vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
  vim.cmd("let &undolevels = &undolevels")
  vim.api.nvim_win_set_cursor(0, { 1, 0 })
end

local function keys(s)
  vim.cmd.normal({ vim.api.nvim_replace_termcodes(s, true, false, true) })
end

local pos = function() return vim.api.nvim_win_get_cursor(0) end

-- Stand-ins for the LazyVim defaults the plugin must carry over.
vim.keymap.set({ "n", "x" }, "j", "v:count == 0 ? 'gj' : 'j'", { expr = true, silent = true })
vim.keymap.set("n", "<S-h>", function() vim.g.prev_buffer_hit = true end)
vim.keymap.set({ "n", "x", "o" }, "n", "'Nn'[v:searchforward]", { expr = true })
local original_n = vim.fn.maparg("n", "n", false, true)
local original_j = vim.fn.maparg("j", "n", false, true)

-- If this fails: a duplicate/missing letter would make a vim command unreachable.
for name, bad in pairs({
  duplicate_typed = { { "m", "h" }, { "m", "j" } },
  duplicate_action = { { "m", "h" }, { "n", "h" } },
  not_a_permutation = { { "m", "h" } },
  not_a_letter = { { "m", "<C-h>" } },
  uppercase = { { "M", "h" } },
}) do
  check("validate rejects " .. name, not pcall(M.validate, bad))
end
check("validate accepts defaults", pcall(M.validate, M.default_keys))

M.setup()

-- If this fails: the physical hjkl block no longer moves the cursor.
fresh({ "one two", "three four", "five six" })
keys("n"); check("n moves down", pos()[1] == 2)
keys("e"); check("e moves up", pos()[1] == 1)
keys("i"); check("i moves right", pos()[2] == 1)
keys("m"); check("m moves left", pos()[2] == 0)

-- If this fails: a displaced command (end of word, next match, mark, insert, undo) is unreachable.
fresh({ "one two" })
keys("j"); check("j = end of word", pos()[2] == 2)
fresh({ "xo xo xo" })
vim.fn.setreg("/", "xo"); keys("k"); check("k = next match", pos()[2] == 3, pos()[2])
fresh({ "one" }); keys("hq"); check("h = set mark", vim.api.nvim_buf_get_mark(0, "q")[1] == 1)
fresh({ "one" }); keys("uX<Esc>"); check("u = insert", vim.api.nvim_get_current_line() == "Xone", vim.api.nvim_get_current_line())
keys("l"); check("l = undo", vim.api.nvim_get_current_line() == "one", vim.api.nvim_get_current_line())

-- If this fails: operators lose motions or text objects (d + down, d + inner word).
fresh({ "a", "b", "c" }); keys("dn"); check("dn deletes two lines", #vim.api.nvim_buf_get_lines(0, 0, -1, false) == 1)
fresh({ "one two" }); keys("duw"); check("duw = diw", vim.api.nvim_get_current_line() == " two", vim.api.nvim_get_current_line())

-- If this fails: LazyVim's wrapped-line down motion is bypassed (cursor skips the whole long line).
fresh({ string.rep("word ", 80), "tail" })
vim.o.wrap = true
keys("n"); check("n keeps gj wrapping", pos()[1] == 1 and pos()[2] > 0, vim.inspect(pos()))
fresh({ string.rep("word ", 80), "tail" })
keys("gn"); check("gn = gj", pos()[1] == 1 and pos()[2] > 0, vim.inspect(pos()))

-- If this fails: LazyVim's H buffer switch is lost, or the old H still shadows it.
vim.g.prev_buffer_hit = false
fresh({ "x" }); keys("M"); check("M = prev buffer (LazyVim H)", vim.g.prev_buffer_hit == true)
vim.g.prev_buffer_hit = false
keys("H"); check("H no longer prev buffer", vim.g.prev_buffer_hit == false)

-- If this fails: window motion prefix is not remapped.
vim.cmd("silent! only | rightbelow vsplit"); local right = vim.api.nvim_get_current_win()
keys("<C-w>m"); check("<C-w>m = <C-w>h", vim.api.nvim_get_current_win() ~= right)
keys("<C-w>i"); check("<C-w>i = <C-w>l", vim.api.nvim_get_current_win() == right)

-- If this fails: toggling off leaves the user's pre-existing maps clobbered.
M.toggle()
check("toggle restores j", vim.fn.maparg("j", "n", false, true).rhs == original_j.rhs)
check("toggle restores n", vim.fn.maparg("n", "n", false, true).rhs == original_n.rhs)
check("toggle clears m", vim.fn.maparg("m", "n") == "")
M.toggle()
fresh({ "a", "b" }); keys("n"); check("toggle on again", pos()[1] == 2)

print(failures == 0 and "ALL PASS" or (failures .. " FAILED"))
vim.cmd(failures == 0 and "qa!" or "cq!")
