# LiquidCode

A VS Code–style code editor for macOS, written in Swift and designed entirely in Liquid Glass.

## Features

- **Workspace**: open folders, a lazy file tree with Git decorations, drag-and-drop moves, context menus (new/rename/trash/reveal/copy path), live reload when files change on disk.
- **Tabs**: code, images (zoom/pan), video and audio (AVKit), PDFs (PDFKit), Markdown previews, Git diffs, settings, extension pages. Reorder tabs by dragging; ⌘-click a tab to close it.
- **Code editor**: TextKit 1 editor with syntax highlighting for 20+ languages, line numbers, current-line and bracket-match highlights, auto-indent, auto-closing pairs, soft tabs, toggle comment (⌘/), indent/outdent (⌘] / ⌘[), move line (⌥↑/↓), duplicate line (⇧⌥↓), delete line (⇧⌘K), find bar (⌘F), go to line (⌃G), word wrap (⌥Z), auto save.
- **Built-in language support**: error reporting and formatting for 20+ languages through language servers (LSP). Errors and warnings show as squiggly underlines with hover messages, gutter dots, an inline message for the current line, a Problems panel (⇧⌘M), and status bar counts. **Format Document** (⇧⌥F) or **Format on Save** uses Prettier, swift-format, clang-format, ruff, rustfmt, or the language server's own formatter.
- **Command palette**: ⌘P to open files (fuzzy matching), ⇧⌘P for commands, `:` to go to a line.
- **Search**: find and replace across the project with case, whole-word and regex options and include globs.
- **Source control**: stage, unstage, discard, commit (⌘↩), commit & push, pull, push, sync, fetch, branches, commit history, diffs, init repo.
- **GitHub**: sign in through the browser (OAuth device flow) or with a personal access token. Clone your repositories, publish a folder as a new repo, and push and pull with no credential setup. Tokens are stored in the Keychain.
- **Terminal**: integrated terminals (SwiftTerm) that open in the project folder, with multiple sessions.
- **Extensions**: a built-in gallery with **Claude**, **Discord Rich Presence**, **Markdown Preview**, and **Glass Themes**.
- **Discord Rich Presence**: shows "Playing LiquidCode · Editing App.swift · Workspace: my-app" on your Discord profile, with language icons, elapsed time and an idle status. It talks to the Discord desktop app over its local socket, and every detail it shares has a privacy toggle.
- **Claude extension**: a chat panel (⇧⌘L) that can read, search, edit and run code in your project. It can use either:
  - **Claude Code CLI**: uses your existing Claude Code login and sessions, or
  - **Claude API**: uses an API key, runs LiquidCode's own agent loop with file and shell tools, and asks for approval before edits and commands. Edits are applied through the editor, so you can undo them with ⌘Z.
- **Liquid Glass everywhere**: the window itself is transparent Liquid Glass that refracts whatever is behind it, with floating glass panels and morphing glass tabs and buttons. You can customize it in Settings → Appearance: *Liquid Glass* or *Clear Glass* (both transparent) or an animated gradient (Aurora, Ocean, Sunset, Graphite). You can also set the glass tint colour, the tint strength (more see-through or more legible), and light/dark appearance.

## Requirements

- macOS 26 or later (Liquid Glass APIs)
- Xcode 26 or later / Swift 6.2+
- `git` (comes with the Xcode command line tools)

## Build and run

```sh
# Quick run during development
swift run

# Build a proper app bundle at build/LiquidCode.app
scripts/build-app.sh

# ...and copy it to /Applications
scripts/build-app.sh --install
```

To check that every syntax grammar compiles: `swift run LiquidCode --self-test`.
To check language servers end to end: `swift run LiquidCode --lsp-test <folder> <file>…` prints each file's diagnostics, then formats it.

Open a folder or file from the command line with `LiquidCode path/to/project`.
If the release build runs out of memory, lower parallelism with `JOBS=1 scripts/build-app.sh`.

## GitHub sign-in

There are two ways to sign in:

1. **Browser sign-in (recommended)**: create a GitHub OAuth App at <https://github.com/settings/applications/new>. Any homepage and callback URL will do. Tick **Enable Device Flow**, then paste the Client ID into LiquidCode (Settings → GitHub, or the sign-in sheet). To ship the ID inside the app, build with `GITHUB_CLIENT_ID=Iv1.xxxx scripts/build-app.sh`.
2. **Personal access token**: the sign-in sheet links to a pre-filled token page with the `repo`, `read:user`, `user:email` and `workflow` scopes.

LiquidCode passes credentials to git through environment-scoped config (`GIT_CONFIG_*`), so your global git config and other credential helpers are never modified.

## Language support

| Language | Errors & warnings | Formatting | Setup |
| --- | --- | --- | --- |
| Swift | sourcekit-lsp | swift-format | Built into Xcode |
| C / C++ / Objective-C | clangd | clang-format | Built into Xcode |
| TypeScript & JavaScript (incl. JSX/TSX) | typescript-language-server | Prettier | Automatic (npm) |
| Astro | @astrojs/language-server | Prettier + prettier-plugin-astro | Automatic (npm) |
| Svelte | svelte-language-server | Prettier + prettier-plugin-svelte | Automatic (npm) |
| Vue | — | Prettier | Automatic (npm) |
| Python | Pyright | ruff (or black) | Automatic (npm); ruff via Homebrew |
| HTML, CSS/SCSS/Less, JSON | vscode-langservers-extracted | Prettier | Automatic (npm) |
| YAML | yaml-language-server | Prettier | Automatic (npm) |
| Markdown | — | Prettier | Automatic (npm) |
| Shell | bash-language-server | — | Automatic (npm) |
| Dockerfile | dockerfile-language-server | — | Automatic (npm) |
| PHP | Intelephense | server | Automatic (npm) |
| Go | gopls | gopls (gofmt) | One click (Homebrew) |
| Rust | rust-analyzer | rustfmt | One click (Homebrew) |
| Java | Eclipse JDT LS | server | One click (Homebrew) |
| Kotlin | kotlin-language-server | server | One click (Homebrew) |
| Lua | lua-language-server | server | One click (Homebrew) |
| Zig | zls | zls | One click (Homebrew) |
| Dart & Flutter | dart language-server | server | Needs the Dart/Flutter SDK |

"Automatic" tools install into `~/Library/Application Support/LiquidCode/tools` (needs Node.js) the first time you open a matching file. If a project has its own `node_modules/.bin` copy of a tool or a Prettier config, LiquidCode uses those. Manage everything in **Settings → Languages**, where you can turn languages on or off, install tools, and restart servers.

## Discord Rich Presence

1. Install **Discord Rich Presence** from the Extensions view.
2. At <https://discord.com/developers/applications>, create an application named **LiquidCode**. Discord shows this name after "Playing".
3. Paste its **Application ID** into Settings → Discord Rich Presence. You can also bake it into the app with `DISCORD_CLIENT_ID=… scripts/build-app.sh`.
4. Optional: under *Rich Presence → Art Assets*, upload a logo named `liquidcode`, plus language icons named after language ids (`swift`, `python`, `typescript`, `rust`, …).

Keep the Discord desktop app running, with *Activity Privacy → Share your detected activities* turned on. The status bar dot turns green once LiquidCode is connected.

## Claude extension

Open **Extensions** in the activity bar and install **Claude**. Then pick a connection in the Claude panel's settings (the slider icon):

- **Claude Code**: install the CLI with `curl -fsSL https://claude.ai/install.sh | bash`. The panel has a button that runs this in the integrated terminal. Then sign in once by running `claude`. The **Permissions** setting controls what Claude Code can do without asking. Use *Accept Edits* for file changes. Shell commands need *Bypass All*.
- **Claude API**: paste an API key from <https://platform.claude.com/settings/keys>. You can choose the model (Opus 5.5 by default, or Sonnet 5.5, Haiku 5.5, Fable 5.1) and the effort level. The panel uses adaptive thinking and streaming, and turns on server-side refusal fallbacks (except on Haiku).

The current file and selection are sent as context. Click the file chip in the composer to turn this off.

## Project layout

```
Sources/LiquidCode/
  App/          entry point, menu commands, self-test
  Models/       Workspace state, documents, tabs, file tree, settings
  Services/     git, GitHub auth, search, terminals, file watching, keychain
  Editor/       text view, line-number gutter, grammars, syntax themes
  Views/        window layout, sidebar panes, editor tabs, palette, sheets
  Extensions/   extension gallery + Claude (chat, tools, panel)
```

Libraries: [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm), [MarkdownUI](https://github.com/gonzalezreal/swift-markdown-ui), [KeychainAccess](https://github.com/kishikawakatsumi/KeychainAccess).
