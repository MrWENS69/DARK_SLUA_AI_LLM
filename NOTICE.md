# Third-party notices

The code of this repository is licensed under the Apache License, Version 2.0
(see `LICENSE`). The material listed here is not: it keeps the license of its
source. The first two sections apply to every `sluaint` binary and to the
release archives, which ship this file; the third only concerns the test
corpus, which is neither in the binaries nor in the Python package.

## SLua, Luau and Lua: MIT License

Every `sluaint` binary is built from, and statically links, Linden Lab's
[secondlife/slua](https://github.com/secondlife/slua) at the commit named in
`engine/VERSION.txt`: the SLua fork of Luau (parser, compiler, type checker,
virtual machine), with the LSL front end Tailslide that the compiler library
carries. `src/bytecode.cpp` reuses the algorithm of
`BytecodeBuilder::calcLinesSpan` from the same sources. The license of that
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
