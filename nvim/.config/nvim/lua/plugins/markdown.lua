-- Markdown "live preview" like Obsidian: the file is drawn in place
-- (headings with coloured bars, tables with real borders, boxed code blocks,
-- check boxes, bullets, LaTeX formulas as real images) in every mode, and
-- only the line the cursor is on shows its raw text for editing.
--   Space m   drawn / raw, for all Markdown files (also the Space ? sheet)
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
      { "<leader>m", "<cmd>RenderMarkdown toggle<cr>", desc = "Markdown: drawn / raw" },
    },
    opts = {
      -- drawn in Normal, Insert, Visual, ... (default: Normal/command only);
      -- anti_conceal (on by default) keeps the cursor line raw
      render_modes = true,
      -- formulas: snacks.nvim below draws them as images (this plugin's own
      -- LaTeX mode only turns them into Unicode text)
      latex = { enabled = false },
    },
  },

  -- LaTeX formulas ($...$, $$...$$, ```math blocks) as real images:
  -- snacks.nvim's image module, nothing else of snacks is turned on. pdflatex
  -- + ImageMagick make the images (cached in ~/.cache/nvim/snacks/image),
  -- kitty shows them in the text (kitty graphics protocol); the cursor line
  -- shows the formula's source. Also shows images in Markdown (![](a.png))
  -- and image files opened in Neovim. Needs the latex Treesitter parser.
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
        math = { enabled = true },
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
