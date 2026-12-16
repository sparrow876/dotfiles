-- Markdown "live preview": the file is drawn in place (headings with
-- coloured bars, tables with real borders, boxed code blocks, check boxes,
-- bullets, pictures) in every mode. In Normal mode the cursor line stays drawn
-- too, so scrolling with j/k reads like a page; in Insert and Visual mode the
-- line(s) being edited show their raw text. LaTeX formulas stay plain text:
-- Obsidian (the default app for .md files) draws those.
--   Space m   drawn / raw, for all Markdown files (also the Space ? sheet)

-- Space m: render-markdown on/off, and the pictures with it.
-- snacks has no switch for that, but it re-scans a buffer on every redraw and
-- removes images it no longer finds, so while raw its scan finds nothing
-- (snacks.image.doc.find, internal: re-check after updating snacks).
local function drawn() return require("render-markdown").get() end
local function toggle_drawn()
  require("render-markdown").set(not drawn())
  local doc = require("snacks.image.doc")
  if not doc._rice_find then
    doc._rice_find = doc.find
    doc.find = function(buf, cb, opts)
      if not drawn() then return cb({}) end
      return doc._rice_find(buf, cb, opts)
    end
  end
  -- redraw the images now (snacks re-scans on BufWinEnter)
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    pcall(vim.api.nvim_exec_autocmds, "BufWinEnter", { group = "snacks.image.inline." .. buf, buffer = buf })
  end
end

return {
  -- The drawing: render-markdown.nvim. Pure Lua via Treesitter (markdown +
  -- markdown_inline parsers); no external programs, no network. Colours come
  -- from nord.nvim (it has a render-markdown theme).
  {
    "MeanderingProgrammer/render-markdown.nvim",
    version = "8.14.*",
    ft = { "markdown" },
    dependencies = { "nvim-treesitter/nvim-treesitter", "nvim-tree/nvim-web-devicons" },
    keys = {
      { "<leader>m", toggle_drawn, desc = "Markdown: drawn / raw" },
    },
    opts = {
      -- drawn in Normal, Insert, Visual, ... (default: Normal/command only)
      render_modes = true,
      -- anti_conceal shows the cursor line raw; not in Normal mode ("n"),
      -- so moving through a file never flips lines back to code
      anti_conceal = { disabled_modes = { "n" } },
      -- Neovim's own hiding (link targets, ** and ` marks) must also stay on
      -- the cursor line in Normal mode; snacks' pictures follow this too
      win_options = { concealcursor = { rendered = "n" } },
      -- formulas stay as typed ($x^2$); this plugin's LaTeX mode would turn
      -- them into Unicode look-alikes
      latex = { enabled = false },
    },
  },

  -- Pictures in Markdown (![](a.png)) and image files opened in Neovim:
  -- snacks.nvim's image module, nothing else of snacks is turned on.
  -- ImageMagick converts what kitty can't show directly (cached in
  -- ~/.cache/nvim/snacks/image), kitty draws them (kitty graphics protocol).
  -- Formulas off (math.enabled = false): Obsidian handles those.
  -- Not in .tex files: vimtex + zathura handle those.
  {
    "folke/snacks.nvim",
    version = "2.31.*",
    lazy = false, -- its hooks must exist before the first file opens
    priority = 900,
    opts = {
      image = {
        enabled = true,
        doc = { inline = true, float = false }, -- in the text, never as pop-ups
        math = { enabled = false },
      },
    },
    init = function()
      -- .tex files: mark them as already handled so snacks skips them
      vim.api.nvim_create_autocmd("FileType", {
        group = vim.api.nvim_create_augroup("rice-snacks-tex", { clear = true }),
        pattern = { "tex", "plaintex" },
        callback = function(ev) vim.b[ev.buf].snacks_image_attached = true end,
      })
    end,
  },
}
