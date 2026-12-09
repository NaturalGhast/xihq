# Third-party notices

XI:HQ is free software under the GNU General Public License, version 3 or later (LICENSE in its source).
Parts of it follow others' work, under their own terms, given here.

## TargetRing (Broguypal)

`bin\xihq_scene.dll` (built from `tools/scene` in XI:HQ's source) draws the target's markers inside the game's
own scene the way TargetRing does: the game's scene draw patched to call it while the depth buffer is still
bound, the depth state it draws with, its pre-transformed vertices, and the target's place read from its
model. <https://github.com/Broguypal/Addons/tree/main/TargetRing>

```
BSD 3-Clause License

Copyright (c) 2026 Broguypal

All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are met:

1. Redistributions of source code must retain the above copyright notice, this
   list of conditions and the following disclaimer.

2. Redistributions in binary form must reproduce the above copyright notice,
   this list of conditions and the following disclaimer in the documentation
   and/or other materials provided with the distribution.

3. Neither the name of the copyright holder nor the names of its contributors
   may be used to endorse or promote products derived from this software
   without specific prior written permission.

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

## XICamera (Hokuten85)

`modules/camera/reach.lua` and `modules/camera/push.lua` use XICamera's signatures and offsets for the camera's
distance limit and its wall push, and keep its rules for patching them.
<https://github.com/Hokuten85/XICamera>

```
Copyright © 2020, Kelly Grant-Leanna
All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are met :

* Redistributions of source code must retain the above copyright
  notice, this list of conditions and the following disclaimer.
* Redistributions in binary form must reproduce the above copyright
  notice, this list of conditions and the following disclaimer in the
  documentation and/or other materials provided with the distribution.
* Neither the name of XICamera nor the
  names of its contributors may be used to endorse or promote products
  derived from this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND
ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED.IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR ANY
DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
(INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND
ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

## physis (redstrate)

`tools\xihq-xivimport.exe` (built from `tools/xivimport` in XI:HQ's source) reads XIV's game files with physis,
from your own XIV install. physis is under the GNU General Public License, version 3, as XI:HQ is (LICENSE in
its source). <https://github.com/redstrate/physis>, revision `bf38d280816ab07b43084428c610c7c1ed3f073c`.

## The importer's other Rust crates

`tools\xihq-xivimport.exe` also contains these crates from <https://crates.io>, under the licences given. Each
crate's licence and copyright notice are in its source; `tools/xivimport/Cargo.lock` pins the versions.

- MIT or Apache-2.0: array-init, base64, bitflags, block-buffer, cfg-if, const-oid, cpufeatures, crc32fast,
  crypto-common, digest, either, equivalent, fdeflate, flate2, getrandom, gif, half, hashbrown, http,
  httparse, hybrid-array, indexmap, itoa, log, once_cell, percent-encoding, png, rustls-pki-types, sha2,
  typed-path, typenum, ureq, ureq-proto, utf8-zero, weezl, windows-link, windows-sys, zeroize
- MIT: binrw, bytes, simd-adler32, strum, zip
- MIT, Apache-2.0 or ISC: rustls
- Apache-2.0 and ISC: ring
- ISC: rustls-webpki, untrusted
- BSD 3-Clause: subtle
- Zlib: zlib-rs
- MIT, Zlib or Apache-2.0: bytemuck, miniz_oxide
- BSD 2-Clause, MIT or Apache-2.0: zerocopy
- 0BSD, MIT or Apache-2.0: adler2
- Unlicense or MIT: memchr
- CC0-1.0, MIT-0 or Apache-2.0: constant_time_eq
- CDLA-Permissive-2.0: webpki-roots (Mozilla's root certificates)
