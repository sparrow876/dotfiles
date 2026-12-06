-- Markdown drawn in place (render-markdown.nvim): headings with coloured bars,
-- tables with real borders, boxed code blocks, check boxes and bullets.
-- The line the cursor is on (and Insert mode) shows the raw text, so editing
-- works as usual. Colours come from nord.nvim (it has a render-markdown theme).
--   Space m   rendered / raw, for all Markdown files (also the Space ? sheet)
-- Pure Lua, works through Treesitter (markdown + markdown_inline parsers);
-- no external programs, no network.
return {
  "MeanderingProgrammer/render-markdown.nvim",
  version = "8.14.*",
  ft = { "markdown" },
  dependencies = { "nvim-treesitter/nvim-treesitter", "nvim-tree/nvim-web-devicons" },
  keys = {
    { "<leader>m", "<cmd>RenderMarkdown toggle<cr>", desc = "Markdown: rendered / raw" },
  },
  opts = {
    -- LaTeX formulas would need the latex parser and pylatexenc: left off
    latex = { enabled = false },
  },
}
