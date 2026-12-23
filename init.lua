vim.g._init_started_time = vim.uv.hrtime()

require("highlights")

require("autocommands")

require("colorscheme")

require("winbar")

require("statusline")

require("options")

require("tabs").setup()

require("diagnostics")

require("usercommands")

require("modules")
