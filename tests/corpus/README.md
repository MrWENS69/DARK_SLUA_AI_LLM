# Real-world SLua code

Third-party scripts that `sluaint` is tested on, copied **byte for byte** from
public repositories under a license that allows it. Nothing here is edited by
hand: `python tools/import_examples.py` rewrites the folders from the commits
pinned in that script.

| Folder | Source | License | Content |
| --- | --- | --- | --- |
| `slua-conformance/` | [secondlife/slua](https://github.com/secondlife/slua) `tests/conformance` | MIT | the SLua scripts of the conformance tests of the SLua runtime |
| `nexiitext5/` | [Martin-Pitt/NexiiText5](https://github.com/Martin-Pitt/NexiiText5) | MIT | a text rendering library for prims |
| `slua-text-on-prim/` | [LiamHoffen/slua-text-on-prim](https://github.com/LiamHoffen/slua-text-on-prim) | MIT | text on eight-face mesh prims |
| `read-notecard-sync/` | [A-Salyx/SLua-Read-Notecard-Sync-Prototype](https://github.com/A-Salyx/SLua-Read-Notecard-Sync-Prototype) | CC0 1.0 | a notecard reader written with coroutines |
| `read-from-notebook/` | [beachsoft02/read_from_notebook_slua](https://github.com/beachsoft02/read_from_notebook_slua) | MIT | a notecard reader written with coroutines |
| `rezless/` | [i-doll/rezless](https://github.com/i-doll/rezless) `examples/slua-*` | MIT | the SLua example scripts of a test framework |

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

- The community scripts are free of errors, except two globals that
  `slua-text-on-prim` reads inside table constructors before anything assigns
  them (they are `nil` there).
- The conformance scripts call the hooks of their test harness (`setclock`,
  `ares`, `LLEvents:_handleEvent`...), which no script in Second Life has, and
  some of them check on purpose that a mistake is refused: an event name
  LLEvents does not know, a handler defined with `:`. `sluaint` reports the
  same mistakes the runtime tests expect to fail.
