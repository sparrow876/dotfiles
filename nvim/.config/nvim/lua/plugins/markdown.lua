-- Markdown "live preview" like Obsidian: the file is drawn in place
-- (headings with coloured bars, tables with real borders, boxed code blocks,
-- check boxes, bullets, LaTeX formulas as real images) in every mode, and
-- only the line the cursor is on shows its raw text for editing.
--   Space m   drawn / raw, for all Markdown files (also the Space ? sheet)

-- Space m: render-markdown on/off, and the formula/picture images with it.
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

-- snacks bug (2.31.x, still in 2.32.0): on every cursor move it shows the
-- source of the formulas on the cursor line, but the line range it asks for
-- ends one line too far, so the formulas on the line BELOW the cursor went raw
-- too. For that step only, drop the images that don't touch the cursor
-- line(s). Harmless once snacks fixes it (snacks.image.inline, internal:
-- re-check after updating snacks).
local function fix_cursor_line_range()
  local Inline = require("snacks.image.inline")
  if Inline._rice_conceal then return end
  Inline._rice_conceal = Inline.conceal
  local get = Inline.get
  function Inline:conceal()
    local ns = Snacks.image.placement.ns
    self.get = function(s, from, to) -- from/to: 1-based lines
      local ret = get(s, from, to)
      for id, p in pairs(ret) do
        local touches = false
        for _, eid in ipairs(p.eids or {}) do
          local m = vim.api.nvim_buf_get_extmark_by_id(s.buf, ns, eid, { details = true })
          if m[1] and m[1] <= to - 1 and (m[3].end_row or m[1]) >= from - 1 then touches = true end
        end
        if not touches then ret[id] = nil end
      end
      return ret
    end
    local ok, err = pcall(Inline._rice_conceal, self)
    self.get = nil
    if not ok then error(err, 0) end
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
        math = {
          enabled = true,
          -- \small (11 pt) at the screen's resolution ≈ 1.1× the 13 pt kitty
          -- text, so a formula in a sentence fits one text row unscaled
          -- (snacks' default "Large" was ~2 rows, squeezed into one)
          latex = { font_size = "small" },
        },
        convert = {
          magick = {
            -- Formula images, made so kitty shows them pixel for pixel:
            -- kitty scales an image to fill its box of text cells with fast
            -- GPU filtering, which looked jagged when shrinking (snacks'
            -- default 192 dpi) and blurred when enlarging (an image a few
            -- pixels short of a whole cell). So: draw at 4× the screen's
            -- resolution (snacks' 96 dpi × its cell-size scale), shrink by
            -- averaging each 4×4 block (-scale: exact for 25%, and unlike
            -- Lanczos or -unsharp it can't ring, which showed as a light halo
            -- around the strokes), pad to whole cells (centred), and tag it
            -- with the screen resolution so snacks sizes it 1:1.
            -- The tag is 3% higher than the real resolution: snacks' size
            -- maths (px ÷ dpi × 96 × scale, rounded up to cells) gave a formula
            -- exactly one 23 px row tall 23.000000000000004 px = two rows
            -- (floating point), and its one-row rule for formulas in a
            -- sentence then squeezed it to 0.7×. The margin keeps its cell
            -- count right (also if it reads a cell as a fraction of a pixel
            -- smaller); kitty still gets whole cells, shown 1:1.
            math = function()
              local t = Snacks.image.terminal.size()
              local dpi = math.floor(96 * t.scale + 0.5)
              local cw, ch = math.floor(t.cell_width + 0.5), math.floor(t.cell_height + 0.5)
              return {
                "-density", 4 * dpi, "{src}[{page}]", "-trim",
                "-scale", "25%",
                "-background", "none", "-gravity", "center",
                "-extent", ("%%[fx:ceil(w/%d)*%d]x%%[fx:ceil(h/%d)*%d]"):format(cw, cw, ch, ch),
                "-units", "PixelsPerInch", "-density", dpi * 1.03,
              }
            end,
          },
        },
      },
    },
    config = function(_, opts)
      require("snacks").setup(opts)
      fix_cursor_line_range()
    end,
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
