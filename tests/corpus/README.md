# Real-world SLua code

Third-party scripts that `sluaint` is tested on, copied **byte for byte** from
public repositories under a license that allows it. Nothing here is edited by
hand: `python tools/import_examples.py` rewrites the folders from the commit
pinned in the `SOURCE.txt` of each, and `--latest` moves a source to the head
of its repository when one of its scripts changed. A weekly job does that
and opens a pull request.

| Folder | Source | License | Content |
| --- | --- | --- | --- |
| `learn-lua/` | [secondlife/create](https://github.com/secondlife/create) `script/learn-lua` | CC0 1.0 | the SLua code examples of Linden Lab's guide, one file per code block |
| `suzanna-linn/` | [Suzanna-Linn/slua](https://github.com/Suzanna-Linn/slua) `docs/files` | MIT | the example scripts of Suzanna Linn's SLua guide |
| `slua-conformance/` | [secondlife/slua](https://github.com/secondlife/slua) `tests/conformance` | MIT | the SLua scripts of the conformance tests of the SLua runtime |
| `nexiitext5/` | [Martin-Pitt/NexiiText5](https://github.com/Martin-Pitt/NexiiText5) | MIT | a text rendering library for prims |
| `slua-text-on-prim/` | [LiamHoffen/slua-text-on-prim](https://github.com/LiamHoffen/slua-text-on-prim) | MIT | text on eight-face mesh prims |
| `read-notecard-sync/` | [A-Salyx/SLua-Read-Notecard-Sync-Prototype](https://github.com/A-Salyx/SLua-Read-Notecard-Sync-Prototype) | CC0 1.0 | a notecard reader written with coroutines |
| `read-from-notebook/` | [beachsoft02/read_from_notebook_slua](https://github.com/beachsoft02/read_from_notebook_slua) | MIT | a notecard reader written with coroutines |
| `rezless/` | [i-doll/rezless](https://github.com/i-doll/rezless) `examples/slua-*` | MIT | the SLua example scripts of a test framework |

The first two are written by the people who follow every change of SLua:
when the language changes, their examples change, and the weekly refresh
shows it as a diff of the reports.

Each folder holds the `LICENSE` of its repository and a `SOURCE.txt` naming the
exact commit. The scripts belong to their authors.

## The `.expected` files

`NAME.expected` is the exact report of `sluaint NAME`, run from the root of
this repository. `tests/test_corpus.py` fails when a report changes, so a
change to a rule shows what it does to real code before it is merged:

```sh
python tools/import_examples.py --refresh-expected
git diff -- tests/corpus        # every new or lost line must be right
```

What the reports say today:

- **Linden Lab's guide** (`learn-lua/`): 110 code blocks, most of them
  fragments that use names defined elsewhere on the page, reported as such
  (`E1101`). One is a mistake of the guide: a JSON text written between
  backticks, where `{` starts an interpolation, which the compiler refuses
  (`json-11a9b67c.luau`).
- **Suzanna Linn's guide** (`suzanna-linn/`): 94 scripts, 51 without any
  finding. The errors are in the scripts that show an error on purpose
  (`pcall` and `xpcall` lessons) and in one that shows the LSL way next to
  the SLua way.
- **The community scripts** are free of errors, except two globals that
  `slua-text-on-prim` reads inside table constructors before anything assigns
  them (they are `nil` there).
- **The conformance scripts** call the hooks of their test harness
  (`setclock`, `ares`, `LLEvents:_handleEvent`...), which no script in Second
  Life has, and some of them check on purpose that a mistake is refused: an
  event name LLEvents does not know, a handler defined with `:`. `sluaint`
  reports the same mistakes the runtime tests expect to fail.
