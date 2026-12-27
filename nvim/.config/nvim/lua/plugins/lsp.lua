-- Language servers (errors, go-to-definition, rename, ...) + completion.
-- mason installs the servers; mason-lspconfig enables them automatically.
-- Add a language later: :Mason, press i on a server, restart Neovim.
local servers = { "lua_ls", "texlab", "pyright", "bashls", "marksman" }

return {
  {
    "mason-org/mason-lspconfig.nvim",
    event = { "BufReadPre", "BufNewFile" },
    dependencies = {
      { "mason-org/mason.nvim", opts = { ui = { border = "rounded" } } },
      "neovim/nvim-lspconfig",
      "saghen/blink.cmp",
    },
    config = function()
      -- Every server gets the completion engine's capabilities
      vim.lsp.config("*", { capabilities = require("blink.cmp").get_lsp_capabilities() })
      -- Lua: know about the `vim` global (for editing this config)
      vim.lsp.config("lua_ls", {
        settings = { Lua = { diagnostics = { globals = { "vim" } }, workspace = { checkThirdParty = false } } },
      })
      require("mason-lspconfig").setup({ ensure_installed = servers, automatic_enable = true })

      -- Rust: rust-analyzer comes from rustup (matches the installed compiler),
      -- not from mason. Checks the code with clippy (more hints than plain
      -- `cargo check`) every time the file is saved.
      -- Arch's rustup keeps its rust-analyzer launcher in /usr/lib/rustup/bin
      -- (off PATH, so it can't clash with the separate rust-analyzer package).
      local ra = "/usr/lib/rustup/bin/rust-analyzer"
      vim.lsp.config("rust_analyzer", {
        cmd = { vim.fn.executable(ra) == 1 and ra or "rust-analyzer" },
        settings = { ["rust-analyzer"] = { check = { command = "clippy" } } },
      })
      vim.lsp.enable("rust_analyzer")

      -- C/C++: clangd from the clang package (not mason). Files without a
      -- compile_commands.json (single files, competitive programming) are
      -- checked as GNU C++20, like CP mode compiles them (lua/cp/judge.lua);
      -- ~/.config/clangd/config.yaml drops that flag again for C files.
      -- No automatic #include lines when completing (<bits/stdc++.h> has all).
      vim.lsp.config("clangd", {
        -- (errors only: Neovim writes all it prints to ~/.local/state/nvim/lsp.log)
        cmd = { "clangd", "--header-insertion=never", "--log=error" },
        init_options = { fallbackFlags = { "-std=gnu++20" } },
      })
      vim.lsp.enable("clangd")
      -- Formatting (Space c f, Rust on save): lua/plugins/format.lua

      vim.diagnostic.config({ virtual_text = true, severity_sort = true, float = { border = "rounded" } })

      -- Shortcuts that only exist when a language server is attached
      vim.api.nvim_create_autocmd("LspAttach", {
        group = vim.api.nvim_create_augroup("rice-lsp", { clear = true }),
        callback = function(args)
          -- nowait: Neovim 0.12 also has gra/grn/grr/gri, which would make "gr" wait
          local map = function(keys, fn, desc) vim.keymap.set("n", keys, fn, { buffer = args.buf, desc = desc, nowait = true }) end
          map("gd", vim.lsp.buf.definition, "Go to definition")
          map("gr", vim.lsp.buf.references, "Show references")
          map("K", vim.lsp.buf.hover, "Show documentation")
          map("<leader>ca", vim.lsp.buf.code_action, "Code action (quick fix)")
          map("<leader>cr", vim.lsp.buf.rename, "Rename symbol")
        end,
      })
    end,
  },

  -- Completion popup while typing. Enter accepts, Tab / Shift+Tab move.
  -- After Space c s (lua/keymaps.lua) or while CP mode is on (Space c p) it
  -- doesn't pop up by itself, so Enter is always a new line; Ctrl+Space still
  -- opens it (Enter accepts only while it's shown).
  -- Pure-Lua matcher: no prebuilt binary is downloaded.
  {
    "saghen/blink.cmp",
    version = "1.*",
    event = "InsertEnter",
    opts = {
      keymap = {
        preset = "enter",
        ["<Tab>"] = { "select_next", "fallback" },
        ["<S-Tab>"] = { "select_prev", "fallback" },
      },
      completion = {
        documentation = { auto_show = true },
        menu = {
          border = "rounded",
          -- package.loaded: don't load CP mode just to ask
          auto_show = function()
            if vim.g.suggestions_off then return false end
            local cp = package.loaded["cp"]
            return not (cp and cp.on)
          end,
        },
      },
      signature = { enabled = true },
      fuzzy = { implementation = "lua" },
      sources = { default = { "lsp", "path", "snippets", "buffer" } },
    },
  },
}
