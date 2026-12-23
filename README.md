# DARK_SLUA_AI_LLM

LLM-friendly static analysis, linting, and developer tooling for **SLua** (Second Life Luau), built around the official Linden Lab SLua definitions.

DARK_SLUA_AI_LLM is the SLua/Luau companion to [MrWENS69/DARK_LSL_AI_LLM](https://github.com/MrWENS69/DARK_LSL_AI_LLM), which targets classic LSL.

> **Status:** early bootstrap / work in progress. No release yet.

## Why

SLua scripts use Luau syntax, so LSL linters do not apply. AI coding assistants need fast, machine-readable diagnostics to write correct SLua. This project aims to provide exactly that.

## Planned architecture

- **Type checking and language analysis:** [`luau-lsp`](https://github.com/JohnnyMorganz/luau-lsp) / `slua-analyze`, driven by the official Second Life type definitions.
- **Linting:** [`selene`](https://github.com/Kampfkarren/selene) with the official Second Life standard library configuration.
- **Definitions:** generated files from Linden Lab's [`secondlife/lsl-definitions`](https://github.com/secondlife/lsl-definitions) (`generated/`), such as `secondlife_newsolver.d.luau`, `secondlife_selene.yml`, and `secondlife.docs.json`.
- **LLM-friendly output:** compact, stable, JSON-capable diagnostics designed for AI coding agents (Claude Code and similar tools).

## Links

- Official SLua documentation: https://create.secondlife.com
- SLua runtime: https://github.com/secondlife/slua
- LSL companion project: https://github.com/MrWENS69/DARK_LSL_AI_LLM

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) and [SECURITY.md](SECURITY.md). Feature ideas and questions go to [Discussions](https://github.com/MrWENS69/DARK_SLUA_AI_LLM/discussions).

## License

Licensed under the [Apache License 2.0](LICENSE).
