# Third-party notices

BloodC is under the [Apache License 2.0](LICENSE). This repository contains no third-party source
files. Two groups of third-party software matter all the same.

## Contained in a compiled `bloodc`

`blood build` links parts of [Blood](https://github.com/anomalyco/blood)'s runtime and standard
library into the program. Whoever distributes a compiled `bloodc` has to include Blood's license.
Blood in turn contains work by others, listed in the `THIRD-PARTY-NOTICES.md` of its release.

    MIT License

    Copyright (c) 2026 Anomaly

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

## Downloaded by the tests

`tools/pins.py` downloads these into `.ext/`, which Git ignores. They stay under their own licenses
and are not part of BloodC. `toolchain.toml` pins the exact versions.

| Project | License |
|---|---|
| [c-testsuite](https://github.com/c-testsuite/c-testsuite) | MIT for the runner; each test case names its own |
| [SQLite](https://github.com/sqlite/sqlite) | Public domain |
| [libsqlite3-sys](https://github.com/rusqlite/rusqlite), whose crates carry SQLite's amalgamations | MIT |
| [CPython](https://github.com/python/cpython) | Python Software Foundation License 2 |

`tests/conformance/c-testsuite.tsv` holds only test numbers and results, and no code from that suite.
