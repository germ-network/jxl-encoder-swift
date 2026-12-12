# Notices

This package ports parts of libjxl and skcms to Swift, and uses the other
third-party items below. Most source files' headers name what they port, and
[`Reference/decision-inventory.tsv`](Reference/decision-inventory.tsv) records
per-module lineage.

## libjxl

[libjxl](https://github.com/libjxl/libjxl) v0.12.0 (commit `a7a9c787`),
including [libjxl-tiny](https://github.com/libjxl/libjxl-tiny), the same
project's simplified encoder that this port began from. BSD-3-Clause:

```
Copyright (c) the JPEG XL Project Authors.
All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are met:

1. Redistributions of source code must retain the above copyright notice, this
   list of conditions and the following disclaimer.

2. Redistributions in binary form must reproduce the above copyright notice,
   this list of conditions and the following disclaimer in the documentation
   and/or other materials provided with the distribution.

3. Neither the name of the copyright holder nor the names of its
   contributors may be used to endorse or promote products derived from
   this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE
FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR
SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER
CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY,
OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

## skcms

[skcms](https://github.com/google/skcms), as vendored by libjxl at
`a7a9c787` (`third_party/skcms`, commit `96d9171c`). `ICCTransform.swift`,
`ICCProfile.swift` and `ICCColorEncoding.swift` port its ICC parsing, transform
and profile-comparison code, and the test fixture
`Reference/fixtures/Rec2020_PQ_cicp.icc` (with the profiles derived from it) is
copied from its `profiles/misc/`. BSD-3-Clause:

```
Copyright (c) 2018 Google Inc. All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are
met:

   * Redistributions of source code must retain the above copyright
notice, this list of conditions and the following disclaimer.
   * Redistributions in binary form must reproduce the above
copyright notice, this list of conditions and the following disclaimer
in the documentation and/or other materials provided with the
distribution.
   * Neither the name of Google Inc. nor the names of its
contributors may be used to endorse or promote products derived from
this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
"AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
OWNER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

## swift-numerics

[swift-numerics](https://github.com/apple/swift-numerics), Apache License 2.0.
A package dependency for `RealModule`, not vendored.

## Compact-ICC-Profiles

Five test-fixture ICC profiles under `Reference/fixtures/` come from
[Compact-ICC-Profiles](https://github.com/saucecontrol/Compact-ICC-Profiles),
CC0 1.0. See [`Reference/fixtures/README.md`](Reference/fixtures/README.md).

## libjxl testdata

The `flower` test fixtures are adapted from `jxl/flower/flower.pnm` in
[libjxl/testdata](https://github.com/libjxl/testdata) (commit `73695d30`,
libjxl's `testdata` submodule at `a7a9c787`), licensed under
[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Changes: cropped
(`Reference/crop_ppm.py`), and some crops re-encoded as JPEG with libjpeg-turbo
`cjpeg`. The adapted images are `flower_*.ppm` and `jpeg_flower_*.jpg` under
`Tests/JXLEncoderTests/Fixtures/semantic/` and
`Tests/JXLEncoderTests/Fixtures/entropy/tree_jpeg_flower_1024.jpg`; the other
`*flower*` fixtures are reference data computed from them.
[`Reference/provenance.tsv`](Reference/provenance.tsv) records each derivation.

## Trademarks and endorsement

Clause 3 of the licences above applies: neither the names of the JPEG XL
Project Authors, Google, nor any contributor may be used to endorse or promote
this package. This is an independent port and is neither produced nor endorsed
by them.
