--[[
* XIHQ - how long the status a spell leaves lasts on retail (base seconds), by spell id: the retail
* profile's (lib/serverprofile), in place of lib/spelldur. Made by tools/gen_retaildata.py from
* XIUI's handlers/database/debuff_retail.lua, under the licence below.
*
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
--]]

return {
    [23]=60, [24]=120, [25]=180, [33]=60, [56]=180, [58]=120, [59]=120, [79]=180, [80]=120, [98]=90,
    [112]=12, [216]=120, [217]=180, [220]=90, [221]=120, [222]=150, [225]=90, [226]=120, [227]=150, [230]=60,
    [231]=120, [232]=180, [235]=90, [236]=90, [237]=90, [238]=90, [239]=90, [240]=90, [252]=5, [253]=60,
    [254]=180, [255]=30, [256]=60, [257]=300, [258]=60, [259]=90, [273]=60, [274]=90, [276]=180, [278]=90,
    [279]=90, [280]=90, [281]=90, [282]=90, [283]=90, [284]=90, [285]=90, [286]=180, [356]=120, [357]=180,
    [359]=120, [361]=180, [362]=60, [365]=30, [366]=120, [368]=64, [369]=80, [370]=96, [371]=112, [372]=128,
    [373]=144, [374]=160, [376]=30, [377]=60, [421]=120, [422]=180, [423]=180, [454]=60, [455]=60, [456]=60,
    [457]=60, [458]=60, [459]=60, [460]=60, [461]=60, [463]=30, [466]=30, [471]=60, [472]=120, [513]=60,
    [515]=60, [524]=60, [531]=30, [532]=5, [534]=60, [535]=60, [536]=60, [537]=60, [539]=60, [548]=90,
    [555]=60, [561]=180, [563]=60, [565]=60, [572]=30, [575]=5, [576]=90, [582]=120, [584]=60, [588]=60,
    [596]=60, [597]=180, [598]=90, [599]=180, [603]=60, [604]=60, [606]=30, [608]=60, [610]=60, [611]=180,
    [612]=16, [616]=5, [618]=30, [620]=60, [621]=120, [623]=5, [628]=5, [633]=30, [634]=30, [638]=180,
    [640]=5, [644]=90, [648]=30, [650]=120, [651]=90, [652]=60, [654]=180, [660]=90, [669]=5, [671]=60,
    [675]=60, [678]=90, [682]=60, [687]=90, [692]=5, [699]=120, [703]=180, [704]=60, [705]=180, [707]=15,
    [841]=120, [842]=120, [843]=120, [844]=120, [845]=120, [846]=120, [871]=90, [872]=90, [873]=90, [874]=90,
    [875]=90, [876]=90, [877]=90, [878]=90, [879]=300, [884]=180, [885]=90, [886]=90, [887]=90, [888]=90,
    [889]=90, [890]=90, [891]=90, [892]=90,
}
