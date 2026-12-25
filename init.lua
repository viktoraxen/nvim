vim.g._init_started_time = vim.uv.hrtime()

require("highlights")

require("autocommands")

require("colorscheme")

require("winbar").setup()

require("statusline").setup()

require("options")

require("filetypes")

require("tabs").setup()

require("diagnostics")

require("usercommands")

require("modules")
