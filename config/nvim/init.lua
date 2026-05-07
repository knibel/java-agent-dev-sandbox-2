-- =============================================================================
-- Neovim configuration — Java LSP + GitHub Copilot integration
-- =============================================================================

-- ---------------------------------------------------------------------------
-- Bootstrap lazy.nvim (pre-cloned in Dockerfile, no network required)
-- ---------------------------------------------------------------------------
local lazypath = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"
if not vim.loop.fs_stat(lazypath) then
    vim.fn.system({
        "git", "clone", "--filter=blob:none", "--branch=stable",
        "https://github.com/folke/lazy.nvim.git", lazypath,
    })
end
vim.opt.rtp:prepend(lazypath)

-- ---------------------------------------------------------------------------
-- General editor settings
-- ---------------------------------------------------------------------------
local opt = vim.opt
opt.number         = true
opt.relativenumber = true
opt.tabstop        = 4
opt.shiftwidth     = 4
opt.expandtab      = true
opt.termguicolors  = true
opt.signcolumn     = "yes"
opt.updatetime     = 300
opt.completeopt    = { "menuone", "noinsert", "noselect" }

-- Leader key
vim.g.mapleader = " "

-- ---------------------------------------------------------------------------
-- Plugin declarations
-- lazy.nvim reads these; plugins were pre-cloned so dir= paths are used.
-- ---------------------------------------------------------------------------
require("lazy").setup({

    -- -----------------------------------------------------------------------
    -- GitHub Copilot
    -- Docs: https://github.com/github/copilot.vim
    -- -----------------------------------------------------------------------
    {
        "github/copilot.vim",
        dir = vim.fn.stdpath("data") .. "/lazy/copilot.vim",
        lazy = false,
        config = function()
            -- Allow Copilot to use all file types including Java
            vim.g.copilot_filetypes = {
                ["*"] = true,
                java  = true,
            }
    -- Accept suggestion with <Tab> (fallback uses <Tab> termcode so Vim
    -- honours the buffer's 'expandtab' setting rather than inserting a literal tab)
            vim.keymap.set("i", "<Tab>", function()
                local copilot_keys = vim.fn["copilot#Accept"]("")
                if copilot_keys ~= "" then
                    return vim.api.nvim_replace_termcodes(copilot_keys, true, true, true)
                else
                    return vim.api.nvim_replace_termcodes("<Tab>", true, true, true)
                end
            end, { expr = true, replace_keycodes = false })
            -- Cycle through suggestions
            vim.keymap.set("i", "<M-]>", "<Plug>(copilot-next)")
            vim.keymap.set("i", "<M-[>", "<Plug>(copilot-previous)")
            vim.keymap.set("i", "<M-e>", "<Plug>(copilot-dismiss)")
        end,
    },

    -- -----------------------------------------------------------------------
    -- nvim-lspconfig — base LSP client configuration
    -- -----------------------------------------------------------------------
    {
        "neovim/nvim-lspconfig",
        dir = vim.fn.stdpath("data") .. "/lazy/nvim-lspconfig",
        lazy = false,
    },

    -- -----------------------------------------------------------------------
    -- nvim-jdtls — enhanced Java LSP support (build-system awareness,
    -- code actions, test running, etc.)
    -- Docs: https://github.com/mfussenegger/nvim-jdtls
    -- -----------------------------------------------------------------------
    {
        "mfussenegger/nvim-jdtls",
        dir = vim.fn.stdpath("data") .. "/lazy/nvim-jdtls",
        ft  = "java",
    },

}, {
    -- Use pre-cloned plugins; disable automatic update checks
    defaults = { lazy = false },
    checker  = { enabled = false },
    change_detection = { enabled = false },
})

-- ---------------------------------------------------------------------------
-- Java LSP configuration (nvim-jdtls)
-- ---------------------------------------------------------------------------
local function setup_jdtls()
    local jdtls = require("jdtls")

    -- Unique workspace data-dir per project (avoids conflicts when opening
    -- multiple Java projects simultaneously)
    local project_name = vim.fn.fnamemodify(vim.fn.getcwd(), ":p:h:t")
    local workspace_dir = vim.fn.expand("~/.local/share/jdtls-workspaces/") .. project_name

    -- Locate the launcher JAR installed in the Dockerfile
    local launcher_jar = vim.fn.glob("/opt/jdtls/plugins/org.eclipse.equinox.launcher_*.jar")

    local config = {
        -- How to start the language server
        cmd = {
            "java",
            "-Declipse.application=org.eclipse.jdt.ls.core.id1",
            "-Dosgi.bundles.defaultStartLevel=4",
            "-Declipse.product=org.eclipse.jdt.ls.core.product",
            "-Dlog.protocol=true",
            "-Dlog.level=ALL",
            "-Xmx1g",
            "--add-modules=ALL-SYSTEM",
            "--add-opens", "java.base/java.util=ALL-UNNAMED",
            "--add-opens", "java.base/java.lang=ALL-UNNAMED",
            "-jar", launcher_jar,
            "-configuration", "/opt/jdtls/config_linux",
            "-data", workspace_dir,
        },

        -- Project root detection
        root_dir = jdtls.setup.find_root({ ".git", "pom.xml", "build.gradle", "settings.gradle" }),

        -- LSP settings (mirrors VS Code Java extension defaults)
        settings = {
            java = {
                eclipse   = { downloadSources = true },
                maven     = { downloadSources = true },
                references = { includeDecompiledSources = true },
                format    = { settings = { url = "" } },
                signatureHelp = { enabled = true },
                contentProvider = { preferred = "fernflower" },
                completion = {
                    favoriteStaticMembers = {
                        "org.junit.Assert.*",
                        "org.junit.Assume.*",
                        "org.junit.jupiter.api.Assertions.*",
                        "org.mockito.Mockito.*",
                    },
                },
                sources = {
                    organizeImports = {
                        starThreshold         = 9999,
                        staticStarThreshold   = 9999,
                    },
                },
                codeGeneration = {
                    toString    = { template = "${object.className}{${member.name()}=${member.value}, ${otherMembers}}" },
                    hashCodeEquals = { useJava7Objects = true },
                    useBlocks   = true,
                },
            },
        },

        -- Capabilities extended with everything the built-in client supports
        capabilities = require("lspconfig").util.default_config.capabilities,

        -- Key mappings active only in Java buffers
        on_attach = function(_, bufnr)
            local map = function(mode, lhs, rhs, desc)
                vim.keymap.set(mode, lhs, rhs, { buffer = bufnr, desc = desc })
            end
            map("n", "gd",        vim.lsp.buf.definition,       "Go to definition")
            map("n", "gD",        vim.lsp.buf.declaration,      "Go to declaration")
            map("n", "gi",        vim.lsp.buf.implementation,   "Go to implementation")
            map("n", "gr",        vim.lsp.buf.references,       "References")
            map("n", "K",         vim.lsp.buf.hover,            "Hover docs")
            map("n", "<leader>rn",vim.lsp.buf.rename,           "Rename symbol")
            map("n", "<leader>ca",vim.lsp.buf.code_action,      "Code action")
            map("n", "<leader>f", vim.lsp.buf.format,           "Format file")
            -- jdtls-specific extras
            map("n", "<leader>oi",jdtls.organize_imports,       "Organize imports")
            map("n", "<leader>tc",jdtls.test_class,             "Test class")
            map("n", "<leader>tm",jdtls.test_nearest_method,    "Test nearest method")
        end,
    }

    jdtls.start_or_attach(config)
end

-- Attach jdtls every time a Java file is opened
vim.api.nvim_create_autocmd("FileType", {
    pattern  = "java",
    callback = setup_jdtls,
})
