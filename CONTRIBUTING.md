# Contributing to DARK_SLUA_AI_LLM

Thanks for your interest in improving `sluaint`.

## Ground rules

- All issues, pull requests, commits, and docs are written in English.
- Feature ideas and questions go to [Discussions](https://github.com/MrWENS69/DARK_SLUA_AI_LLM/discussions); Issues are for bugs (a false report, a missed mistake, a crash) and for the maintainers' work items.
- `main` is protected: every change lands through a pull request with a passing CI check.

## Workflow

1. Fork the repository and create a branch from `main`.
2. Read [`AGENTS.md`](AGENTS.md): layout, build, tests, and the checklist for adding a diagnostic.
3. Keep the change focused. A new diagnostic comes with a corpus script carrying assertion markers; a rule about Second Life names the source of the fact it enforces.
4. Make sure `python -m unittest discover -s tests -p 'test_*.py'` passes with the binary you built.
5. Open a pull request using the template.

A false positive is the most useful bug report: paste the smallest script that shows it and the line `sluaint` printed.

## Security

Do not report vulnerabilities in public issues. See [SECURITY.md](SECURITY.md).

## License

By contributing, you agree that your contributions are licensed under the Apache License 2.0.
