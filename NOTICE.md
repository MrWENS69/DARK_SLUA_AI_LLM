# Third-party notices

The code of this repository is licensed under the Apache License, Version 2.0
(see `LICENSE`). The material listed here is not: it keeps the license of its
source. The first four sections apply to every `sluaint` binary and to the
release archives, which ship this file; the last one only concerns the test
corpus, which is neither in the binaries nor in the Python package.

## SLua, Luau and Lua: MIT License

Every `sluaint` binary is built from, and statically links, Linden Lab's
[secondlife/slua](https://github.com/secondlife/slua) at the commit named in
`engine/VERSION.txt`: the SLua fork of Luau (parser, compiler, type checker,
virtual machine, and the executor and test harness `sluaint --test` runs
scripts in), with the LSL front end Tailslide that the compiler library
carries. `src/bytecode.cpp` reuses the algorithm of
`BytecodeBuilder::calcLinesSpan` from the same sources, and `src/harness/` is a
copy of `Executor/src/Harness.cpp` and `Executor/include/Luau/Harness.h`, put in
a namespace of its own. The license of that
repository:

```
MIT License

Copyright (c) 2025 Linden Lab
Copyright (c) 2019-2026 Roblox Corporation
Copyright (c) 1994–2019 Lua.org, PUC-Rio.

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies
of the Software, and to permit persons to whom the Software is furnished to do
so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

That source tree also contains, and the binary therefore links:

- **Tailslide** (`Tailslide/`), MIT License, the same permission notice as
  above; it derives from lslint, whose code is in the public domain.
- **Lua CJSON** (`VM/src/cjson/`), Copyright (c) 2010-2012 Mark Pulford, MIT
  License, the same permission notice as above.
- **APR base64** (`VM/src/apr/`), from the Apache Portable Runtime, licensed
  to the Apache Software Foundation under the Apache License, Version 2.0, the
  license in `LICENSE`.
- **Ares** (`VM/src/ares.cpp`), the persistence library of the virtual
  machine, based on Eris and Pluto, Copyright (c) 2022 by Harold Cindy,
  Copyright (c) 2013-2015 by Florian Nuecke, MIT License, the same permission
  notice as above. The executor `sluaint --test` runs scripts in uses it.

## Second Life VS Code extension: MIT License

`src/modules.cpp` writes a script with the modules it requires in the form the
script preprocessor of
[secondlife/sl-vscode-plugin](https://github.com/secondlife/sl-vscode-plugin)
writes it: the few lines of Luau around the modules are the ones of that
extension, Linden Lab, MIT License, the same permission notice as above.

## Second Life definitions: MIT License

Files: `definitions/secondlife.d.luau`, `definitions/secondlife_newsolver.d.luau`
(verbatim copies), `definitions/slua_doc.json` (generated), and their copies
embedded in every `sluaint` binary. `tools/update_definitions.py` takes them
from Linden Lab's [lsl-definitions](https://github.com/secondlife/lsl-definitions)
at the commit named in `definitions/VERSION.txt`. The license of that
repository:

```
MIT License

Copyright (c) 2025 Linden Research, Inc.

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Examples of `sluaint --doc --examples`: MIT License and CC0 1.0

File: `examples/slua_examples.json`, embedded in every binary. Short excerpts,
unchanged, of the scripts of the test corpus described in the last section
(all of its sources but `slua-conformance`), taken by
`tools/build_examples.py`. Each excerpt is stored, and shown, with the script
it comes from, its repository, the commit, its license and its copyright
holder. The excerpts of the pages of Linden Lab's guide and of
`read-notecard-sync` are in the public domain (CC0 1.0). The others are under
the MIT License, whose text is the one reproduced in the first section, with
these copyright notices:

- Copyright (c) 2025 Suzanna Linn
- Copyright (c) 2025 Martin "Nexii" Pitt
- Copyright (c) 2025 Liam Hoffen
- Copyright (c) 2025 beachsoft02
- Copyright (c) 2026 Five

## Notes of `sluaint --doc --notes`: CC BY-SA 3.0 and CC BY 4.0

File: `examples/slua_notes.json`, embedded in every binary.
`tools/build_examples.py` extracts it from the reference that Linden Lab
publishes in [secondlife/create](https://github.com/secondlife/create), at the
commit the file names.

Content adapted from the [Second Life Wiki](https://wiki.secondlife.com/),
copyright Linden Research, Inc. and its contributors, licensed under
[CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/); the pages
that do not come from the wiki are documentation of Linden Research, Inc.
under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Each entry
names its page and the license that applies. Changes: the introduction, the
caveats and the notes are extracted from the pages as plain text; the links
are reduced to their text and the code blocks are left out. This file stays
under those licenses: it is data that the binary shows, and no part of the
code of `sluaint` derives from it.

## Test corpus: MIT License and CC0 1.0

Files: `tests/corpus/`. Scripts copied byte for byte by
`tools/import_examples.py` from the public repositories below, each at the
commit named in the `SOURCE.txt` of its folder, next to the `LICENSE` file of
its repository. They belong to their authors. The files of `learn-lua/` are
the code blocks of the pages of the guide, each block in a file of its own.

| Folder | Source | License | Copyright |
| --- | --- | --- | --- |
| `learn-lua/` | [secondlife/create](https://github.com/secondlife/create) | CC0 1.0 | Linden Research, Inc., which dedicates the code examples of its documentation to the public domain |
| `suzanna-linn/` | [Suzanna-Linn/slua](https://github.com/Suzanna-Linn/slua) | MIT | Suzanna Linn (the code examples of her guide; its text, not copied here, is CC BY 4.0) |
| `slua-conformance/` | [secondlife/slua](https://github.com/secondlife/slua) | MIT | Linden Lab, Roblox Corporation, Lua.org and PUC-Rio |
| `nexiitext5/` | [Martin-Pitt/NexiiText5](https://github.com/Martin-Pitt/NexiiText5) | MIT | Martin "Nexii" Pitt |
| `slua-text-on-prim/` | [LiamHoffen/slua-text-on-prim](https://github.com/LiamHoffen/slua-text-on-prim) | MIT | Liam Hoffen |
| `read-notecard-sync/` | [A-Salyx/SLua-Read-Notecard-Sync-Prototype](https://github.com/A-Salyx/SLua-Read-Notecard-Sync-Prototype) | CC0 1.0 | dedicated to the public domain by its author |
| `read-from-notebook/` | [beachsoft02/read_from_notebook_slua](https://github.com/beachsoft02/read_from_notebook_slua) | MIT | beachsoft02 |
| `rezless/` | [i-doll/rezless](https://github.com/i-doll/rezless) | MIT | Five |
