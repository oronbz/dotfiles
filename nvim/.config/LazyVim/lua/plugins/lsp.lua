return {
    {
        "neovim/nvim-lspconfig",
        opts = {
            servers = {
                sourcekit = {
                    mason = false,
                    cmd = { vim.trim(vim.fn.system("xcrun -f sourcekit-lsp")) },
                    capabilities = require("config.sourcekit").capabilities,
                    root_dir = function(bufnr, on_dir)
                        require("config.sourcekit").root_dir(bufnr, on_dir)
                    end,
                    before_init = function(params, config)
                        require("config.sourcekit").before_init(params, config)
                    end,
                },
            },
        },
    },
}
