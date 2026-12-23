# Notes for coding agents

- Test: `swift run afui-selftest` from the repository root. There is no XCTest target.
- Tests must not show a window, open a terminal or start an agent.
- Colours belong in `Palette.swift` or `Theme.swift`. The accent is never a status colour.
- Outside values run by the launcher script must go through `TerminalHandoff.shellQuote`; the header comment uses `cleanTitle`.
- Settings come from the config file only. Do not add built-in agents or a fallback terminal.
- Use `@ViewState`, not `@State`: see `ViewState.swift`. `@State` does not build with the Command Line Tools and the macOS 27 SDK.
