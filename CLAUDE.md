@AGENTS.md

Claude Code specifics: the `skills/slua-dev/` folder is a skill for writing
and linting SLua in other projects. Working on sluaint itself does not need
it; use `AGENTS.md` above, build with CMake and run
`python -m unittest discover -s tests -p 'test_*.py'` before every commit.
