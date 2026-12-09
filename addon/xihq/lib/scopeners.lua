--[[
* XIHQ - skillchains opened by spells and job abilities, and the aeonic weapon skills. Made by
* tools/gen_retaildata.py from chains' skills.lua (Ivaar's SkillChains, as the chains add-on for
* Ashita ships it), under the licence below.
*   spells    [spell id] = { properties }: a BLU spell under Chain Affinity or Azure Lore, a SCH spell
*             under Immanence opens a chain (and closes one) as a weapon skill does
*   delay     [spell id] = seconds before the next step can follow it (else the rule's sc_open)
*   ja        [ability id, as the action packet has it] = { properties }: makes the target
*             chainbound (message 529): the next weapon skill can close it after 2 s, for 9 s
*   aeonic    [weapon skill id] = { property, weapon }: with Aftermath on and that weapon in hand,
*             the weapon skill opens with the property before its own
*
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
--]]

return {
    spells = {
        [144] = { 'Liquefaction' }, -- Fire
        [145] = { 'Liquefaction' }, -- Fire II
        [146] = { 'Liquefaction' }, -- Fire III
        [147] = { 'Liquefaction' }, -- Fire IV
        [148] = { 'Liquefaction' }, -- Fire V
        [149] = { 'Induration' }, -- Blizzard
        [150] = { 'Induration' }, -- Blizzard II
        [151] = { 'Induration' }, -- Blizzard III
        [152] = { 'Induration' }, -- Blizzard IV
        [153] = { 'Induration' }, -- Blizzard V
        [154] = { 'Detonation' }, -- Aero
        [155] = { 'Detonation' }, -- Aero II
        [156] = { 'Detonation' }, -- Aero III
        [157] = { 'Detonation' }, -- Aero IV
        [158] = { 'Detonation' }, -- Aero V
        [159] = { 'Scission' }, -- Stone
        [160] = { 'Scission' }, -- Stone II
        [161] = { 'Scission' }, -- Stone III
        [162] = { 'Scission' }, -- Stone IV
        [163] = { 'Scission' }, -- Stone V
        [164] = { 'Impaction' }, -- Thunder
        [165] = { 'Impaction' }, -- Thunder II
        [166] = { 'Impaction' }, -- Thunder III
        [167] = { 'Impaction' }, -- Thunder IV
        [168] = { 'Impaction' }, -- Thunder V
        [169] = { 'Reverberation' }, -- Water
        [170] = { 'Reverberation' }, -- Water II
        [171] = { 'Reverberation' }, -- Water III
        [172] = { 'Reverberation' }, -- Water IV
        [173] = { 'Reverberation' }, -- Water V
        [278] = { 'Scission' }, -- Geohelix
        [279] = { 'Reverberation' }, -- Hydrohelix
        [280] = { 'Detonation' }, -- Anemohelix
        [281] = { 'Liquefaction' }, -- Pyrohelix
        [282] = { 'Induration' }, -- Cryohelix
        [283] = { 'Impaction' }, -- Ionohelix
        [284] = { 'Compression' }, -- Noctohelix
        [285] = { 'Transfixion' }, -- Luminohelix
        [503] = { 'Compression' }, -- Impact
        [519] = { 'Transfixion', 'Scission' }, -- Screwdriver
        [527] = { 'Detonation' }, -- Smite of Rage
        [529] = { 'Liquefaction' }, -- Bludgeon
        [539] = { 'Compression', 'Reverberation' }, -- Terror Touch
        [540] = { 'Scission', 'Detonation' }, -- Spinal Cleave
        [543] = { 'Induration' }, -- Mandibular Bite
        [545] = { 'Compression' }, -- Sickle Slash
        [551] = { 'Reverberation' }, -- Power Attack
        [554] = { 'Compression', 'Reverberation' }, -- Death Scissors
        [560] = { 'Induration' }, -- Frenetic Rip
        [564] = { 'Impaction' }, -- Body Slam
        [567] = { 'Transfixion' }, -- Helldive
        [569] = { 'Impaction' }, -- Jet Stream
        [577] = { 'Detonation' }, -- Foot Kick
        [585] = { 'Fragmentation' }, -- Ram Charge
        [587] = { 'Scission' }, -- Claw Cyclone
        [589] = { 'Transfixion', 'Impaction' }, -- Dimensional Death
        [594] = { 'Liquefaction', 'Impaction' }, -- Uppercut
        [596] = { 'Liquefaction' }, -- Pinecone Bomb
        [597] = { 'Reverberation' }, -- Sprout Smack
        [599] = { 'Compression' }, -- Queasyshroom
        [603] = { 'Transfixion' }, -- Wild Oats
        [611] = { 'Distortion' }, -- Disseverment
        [617] = { 'Gravitation' }, -- Vertical Cleave
        [620] = { 'Impaction' }, -- Battle Dance
        [622] = { 'Induration' }, -- Grand Slam
        [623] = { 'Impaction' }, -- Head Butt
        [628] = { 'Impaction' }, -- Frypan
        [631] = { 'Reverberation' }, -- Hydro Shot
        [638] = { 'Transfixion' }, -- Feather Storm
        [640] = { 'Reverberation' }, -- Tail Slap
        [641] = { 'Detonation' }, -- Hysteric Barrage
        [643] = { 'Fusion' }, -- Cannonball
        [650] = { 'Induration', 'Detonation' }, -- Seedspray
        [652] = { 'Transfixion' }, -- Spiral Spin
        [653] = { 'Liquefaction', 'Impaction' }, -- Asuran Claws
        [654] = { 'Fragmentation' }, -- Sub-zero Smash
        [665] = { 'Fusion' }, -- Final Sting
        [666] = { 'Fusion', 'Impaction' }, -- Goblin Rush
        [667] = { 'Transfixion', 'Scission' }, -- Vanity Dive
        [669] = { 'Scission', 'Detonation' }, -- Whirl of Rage
        [670] = { 'Gravitation', 'Transfixion' }, -- Benthic Typhoon
        [673] = { 'Distortion', 'Scission' }, -- Quad. Continuum
        [677] = { 'Compression', 'Scission' }, -- Empty Thrash
        [682] = { 'Liquefaction', 'Detonation' }, -- Delta Thrust
        [688] = { 'Fragmentation', 'Transfixion' }, -- Heavy Strike
        [692] = { 'Detonation' }, -- Sudden Lunge
        [693] = { 'Liquefaction', 'Scission', 'Impaction' }, -- Quadrastrike
        [697] = { 'Gravitation' }, -- Amorphic Spikes
        [699] = { 'Distortion', 'Scission' }, -- Barbed Crescent
        [704] = { 'Gravitation' }, -- Paralyzing Triad
        [706] = { 'Fragmentation' }, -- Glutinous Dart
        [709] = { 'Fusion' }, -- Thrashing Assault
        [714] = { 'Gravitation', 'Reverberation' }, -- Sinker Drill
        [723] = { 'Fragmentation', 'Distortion' }, -- Saurian Slide
        [740] = { 'Light', 'Fragmentation' }, -- Tourbillion
        [742] = { 'Darkness', 'Gravitation' }, -- Bilgestorm
        [743] = { 'Darkness', 'Distortion' }, -- Bloodrake
        [885] = { 'Scission' }, -- Geohelix II
        [886] = { 'Reverberation' }, -- Hydrohelix II
        [887] = { 'Detonation' }, -- Anemohelix II
        [888] = { 'Liquefaction' }, -- Pyrohelix II
        [889] = { 'Induration' }, -- Cryohelix II
        [890] = { 'Impaction' }, -- Ionohelix II
        [891] = { 'Compression' }, -- Noctohelix II
        [892] = { 'Transfixion' }, -- Luminohelix II
    },
    delay = {
        [278] = 5, -- Geohelix
        [279] = 5, -- Hydrohelix
        [280] = 5, -- Anemohelix
        [281] = 5, -- Pyrohelix
        [282] = 5, -- Cryohelix
        [283] = 5, -- Ionohelix
        [284] = 5, -- Noctohelix
        [285] = 5, -- Luminohelix
        [885] = 5, -- Geohelix II
        [886] = 5, -- Hydrohelix II
        [887] = 5, -- Anemohelix II
        [888] = 5, -- Pyrohelix II
        [889] = 5, -- Cryohelix II
        [890] = 5, -- Ionohelix II
        [891] = 5, -- Noctohelix II
        [892] = 5, -- Luminohelix II
    },
    ja = {
        [209] = { 'Compression', 'Liquefaction', 'Induration', 'Reverberation', 'Scission' }, -- Wild Flourish
        [320] = { 'Light', 'Darkness', 'Gravitation', 'Fragmentation', 'Distortion', 'Compression', 'Liquefaction', 'Induration', 'Reverberation', 'Scission' }, -- Konzen-ittai
    },
    aeonic = {
        [15] = { 'Light', 'Godhand' }, -- Shijin Spiral
        [60] = { 'Light', 'Lionheart' }, -- Resolution
        [77] = { 'Darkness', 'Tri-Edge' }, -- Ruinator
        [93] = { 'Light', 'Chango' }, -- Upheaval
        [109] = { 'Darkness', 'Anguta' }, -- Entropy
        [125] = { 'Darkness', 'Trishula' }, -- Stardiver
        [141] = { 'Light', 'Heishi Shorinken' }, -- Blade: Shun
        [157] = { 'Light', 'Dojikiri Yasutsuna' }, -- Tachi: Shoha
        [174] = { 'Light', 'Tishtrya' }, -- Realmrazer
        [191] = { 'Darkness', 'Khatvanga' }, -- Shattersoul
        [203] = { 'Light', 'Fail-Not' }, -- Apex Arrow
        [221] = { 'Light', 'Fomalhaut' }, -- Last Stand
        [224] = { 'Light', 'Aeneas' }, -- Exenterator
        [226] = { 'Darkness', 'Sequence' }, -- Requiescat
    },
}
