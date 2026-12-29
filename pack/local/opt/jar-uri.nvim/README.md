# jar-uri.nvim

Open files inside jars, read-only. Makes go-to-definition into library sources
work with language servers that answer with a location inside a jar, such as
kotlin-lsp.

Both forms are handled:

- `jar:file:///path/to/lib-sources.jar!/pkg/File.kt`
- `/path/to/lib-sources.jar!/pkg/File.kt`

Compiled `.class` files, which is what the server points to when a library has
no sources jar, are decompiled by the language server. That requires a running
server with a `decompile` command, such as kotlin-lsp. It only recovers the
signatures, not the function bodies.

## Requirements

- Neovim 0.13+
- `unzip`

Run `:checkhealth jar-uri` to verify.

## Setup

None, installing the plugin is enough. There is no `setup()` and no keymaps.
