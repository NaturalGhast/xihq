# Third-party notices

XI:HQ is free software under the GNU General Public License, version 3 or later (LICENSE in its source).
Parts of it follow others' work, under their own terms, given here.

## Ashita's add-ons: ahgo, config, stepdialog (atom0s, Ashita Development Team)

`modules/ui/ahgame.lua` opens the game's auction menu away from a counter as ahgo does: the same patch to the
menu's distance check (its byte pattern), put back once the menu closes, and the counter's open answer handed
to the game. `modules/ui/gameconfig.lua` uses the config add-on's signatures, and `lib/eventmsg.lua` moves
dialogue on as stepdialog does, with its signatures. These add-ons are part of Ashita, under the GNU General
Public License, version 3 or later, as XI:HQ is (LICENSE in its source). <https://www.ashitaxi.com/>

## ahpro (Relli)

`modules/ui/ahgame.lua` uses the byte patterns and menu layouts that ahpro (from facelift) uses to work through
the game's own auction menus on the live game. <https://github.com/relliko/ahpro>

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

## chains: SkillChains (Ivaar)

`lib/scopeners.lua` and `lib/retail_petsc.lua` are made by `tools/gen_retaildata.py` from `skills.lua` of the
chains add-on for Ashita (based on Ivaar's SkillChains): which spells and job abilities open skillchains, helix
timing, the aeonic weapon skills, and retail's automaton weapon skill properties.

```
Copyright © 2017, Ivaar
All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are met:

* Redistributions of source code must retain the above copyright
  notice, this list of conditions and the following disclaimer.
* Redistributions in binary form must reproduce the above copyright
  notice, this list of conditions and the following disclaimer in the
  documentation and/or other materials provided with the distribution.
* Neither the name of SkillChains nor the
  names of its contributors may be used to endorse or promote products
  derived from this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND
ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED. IN NO EVENT SHALL IVAAR BE LIABLE FOR ANY
DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
(INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND
ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

## XIUI (tirem)

`lib/retail_spelldur.lua` is made by `tools/gen_retaildata.py` from XIUI's `handlers/database/debuff_retail.lua`:
the retail profile's spell durations. `lib/gamestate.lua` uses XIUI's signatures for the interface-hidden and
drawn-player checks (credited there to Velyn). <https://github.com/tirem/XIUI>

```
MIT License

Copyright (c) 2023 tirem [github.com/tirem]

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

## MobDB (ThornyFFXI)

`lib/retail_moblevels.lua` is made by `tools/gen_retaildata.py` from MobDB's `data` folder, as XIUI ships it:
the retail profile's monster levels. <https://github.com/ThornyFFXI/mobdb>

```
MIT License

Copyright (c) 2022 ThornyFFXI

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

## physis (redstrate)

`tools\xihq-xivimport.exe` (built from `tools/xivimport` in XI:HQ's source) reads XIV's game files with physis,
from your own XIV install. physis is under the GNU General Public License, version 3, as XI:HQ is (LICENSE in
its source). <https://github.com/redstrate/physis>, revision `bf38d280816ab07b43084428c610c7c1ed3f073c`.

## The importer's other Rust crates

`tools\xihq-xivimport.exe` also contains Rust crates from <https://crates.io>, under MIT, Apache-2.0, ISC, BSD,
Zlib, CDLA-Permissive-2.0 and other licences. Each crate, its licence texts and its copyright notices are in
[THIRD-PARTY-LICENSES.txt](THIRD-PARTY-LICENSES.txt) beside this file, physis's included.
