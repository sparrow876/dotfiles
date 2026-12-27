-- Your own shortcuts (plugin shortcuts live in their lua/plugins/*.lua file).
-- <leader> = Space. Press Space and wait: which-key lists everything.
local map = function(mode, keys, action, desc)
  vim.keymap.set(mode, keys, action, { desc = desc, silent = true })
end

-- Files
map("n", "<leader>w", "<cmd>write<cr>", "Save file")
map("n", "<leader>q", "<cmd>quit<cr>", "Quit window")
map("n", "<Esc>", "<cmd>nohlsearch<cr>", "Clear search highlight")

-- Splits: Space v / Space s / Space x
map("n", "<leader>v", "<cmd>vsplit<cr>", "Split vertically")
map("n", "<leader>s", "<cmd>split<cr>", "Split horizontally")
map("n", "<leader>x", "<cmd>close<cr>", "Close this split")

-- Move between splits with Ctrl + h/j/k/l
map("n", "<C-h>", "<C-w>h", "Go to left split")
map("n", "<C-j>", "<C-w>j", "Go to lower split")
map("n", "<C-k>", "<C-w>k", "Go to upper split")
map("n", "<C-l>", "<C-w>l", "Go to right split")

-- Resize splits with Ctrl + arrows
map("n", "<C-Up>", "<cmd>resize +2<cr>", "Taller split")
map("n", "<C-Down>", "<cmd>resize -2<cr>", "Shorter split")
map("n", "<C-Left>", "<cmd>vertical resize -4<cr>", "Narrower split")
map("n", "<C-Right>", "<cmd>vertical resize +4<cr>", "Wider split")

-- Buffers (open files, shown as tabs at the top): Shift + h / l
map("n", "<S-h>", "<cmd>bprevious<cr>", "Previous buffer")
map("n", "<S-l>", "<cmd>bnext<cr>", "Next buffer")
-- (snacks' version keeps the split: plain :bdelete closes it, and with only the
-- file tree left Neovim would quit)
map("n", "<leader>bd", function() require("snacks.bufdelete").delete() end, "Close buffer")

-- Keep the selection when indenting in visual mode
map("v", "<", "<gv", "Indent left")
map("v", ">", ">gv", "Indent right")

-- Diagnostics (errors/warnings)
map("n", "<leader>d", vim.diagnostic.open_float, "Show the error under the cursor")

-- Suggestions popup while typing on/off, for all files until Neovim closes.
-- Ctrl + Space still opens it by hand. lua/plugins/lsp.lua reads this flag.
map("n", "<leader>cs", function()
  vim.g.suggestions_off = not vim.g.suggestions_off
  local cp = package.loaded["cp"]
  vim.notify("Suggestions while typing: " .. (vim.g.suggestions_off and "off (Ctrl + Space opens them)"
    or (cp and cp.on) and "on (after CP mode is off)" or "on"))
end, "Suggestions while typing on/off")

-- Space ? : the cheat sheet (~/dotfiles/nvim/CHEATSHEET.md) in a floating
-- window, read-only. q or Esc closes it; / searches as usual.
map("n", "<leader>?", function()
  -- ~/.config/nvim is a link into the repo; the cheat sheet sits two folders up
  local path = vim.fs.dirname(vim.fs.dirname(vim.fn.resolve(vim.fn.stdpath("config")))) .. "/CHEATSHEET.md"
  if not vim.uv.fs_stat(path) then path = vim.fn.expand("~/dotfiles/nvim/CHEATSHEET.md") end
  local buf = vim.fn.bufadd(path)
  vim.fn.bufload(buf)
  vim.bo[buf].buflisted, vim.bo[buf].bufhidden = false, "wipe" -- reread fresh every time
  vim.bo[buf].modifiable, vim.bo[buf].readonly = false, true
  local w, h = math.min(110, vim.o.columns - 4), vim.o.lines - 6
  local win = vim.api.nvim_open_win(buf, true, {
    relative = "editor", width = w, height = h, border = "rounded",
    row = math.floor((vim.o.lines - h) / 2) - 1, col = math.floor((vim.o.columns - w) / 2),
    title = " Neovim cheat sheet · q closes ", title_pos = "center",
  })
  vim.wo[win].wrap, vim.wo[win].linebreak = true, true
  vim.wo[win].number, vim.wo[win].relativenumber, vim.wo[win].signcolumn = false, false, "no"
  for _, key in ipairs({ "q", "<Esc>" }) do
    vim.keymap.set("n", key, function() vim.api.nvim_win_close(0, true) end, { buffer = buf, nowait = true })
  end
end, "Cheat sheet (this help)")

-- Competitive programming mode (C++, CP Editor style): lua/cp/, CHEATSHEET.md.
-- Its own keys (Space r, Space p …, ]t / [t) exist only while it's on.
map("n", "<leader>cp", function() require("cp").toggle() end, "CP mode on/off (competitive programming)")
vim.api.nvim_create_user_command("CP", function(o) require("cp").command(o.fargs) end, {
  nargs = "*",
  desc = "Competitive programming mode",
  complete = function(arg, line) return require("cp").complete(arg, line) end,
})
