--[[
* xifui - word wrap for coloured runs.
* Pure Lua: the text measuring function is passed in (ImGui's CalcTextSize in game, a stub in tests).
--]]

local M = {};

-- Splits text into tokens: words, runs of spaces, line breaks, and single non-ASCII characters
-- (so Japanese text can wrap between any two characters).
local function tokens(text)
    local out, i, n = {}, 1, #text;
    while i <= n do
        local b = text:byte(i);
        if b == 0x0A then
            out[#out + 1] = '\n';
            i = i + 1;
        elseif b == 0x20 or b == 0x09 then
            local j = i;
            while j + 1 <= n and (text:byte(j + 1) == 0x20 or text:byte(j + 1) == 0x09) do j = j + 1; end
            out[#out + 1] = text:sub(i, j);
            i = j + 1;
        elseif b >= 0x80 then
            local len = (b >= 0xF0 and 4) or (b >= 0xE0 and 3) or (b >= 0xC0 and 2) or 1;
            out[#out + 1] = text:sub(i, i + len - 1);
            i = i + len;
        else
            local j = i;
            while j + 1 <= n do
                local c = text:byte(j + 1);
                if c == 0x20 or c == 0x09 or c == 0x0A or c >= 0x80 then break; end
                j = j + 1;
            end
            out[#out + 1] = text:sub(i, j);
            i = j + 1;
        end
    end
    return out;
end
M.tokens = tokens;

-- Splits one token that is wider than the row into pieces that fit, a character at a time.
local function chars(text)
    local out, i = {}, 1;
    while i <= #text do
        local b = text:byte(i);
        local len = (b >= 0xF0 and 4) or (b >= 0xE0 and 3) or (b >= 0xC0 and 2) or 1;
        out[#out + 1] = text:sub(i, i + len - 1);
        i = i + len;
    end
    return out;
end

---Lays runs out into rows no wider than width.
---@param runs table { { t = text, ... }, ... } Extra fields are carried onto the pieces as .src.
---@param width number The row width.
---@param measure function measure(text) -> width.
---@param indent number|nil How far rows after the first start in.
---@return table rows { { { t = text, x = offset, src = run, o = caret }, ..., o = caret }, ... }
---  o: where the piece (or the row) starts in all the runs' text put together, counted in bytes before it
---  (0 = the start). Selecting and copying go by it.
function M.wrap(runs, width, measure, indent)
    indent = indent or 0;
    width = math.max(width, 1);
    local rows = { { o = 0 } };
    local x, x0 = 0, 0;   -- x0: where the current row starts
    local pos = 0;        -- bytes of the text gone by

    local function newRow()
        rows[#rows + 1] = { o = pos };
        x, x0 = indent, indent;
    end
    local function put(t, w, src)
        local row = rows[#rows];
        local last = row[#row];
        if last and last.src == src and last.o + #last.t == pos then
            last.t = last.t .. t;
        else
            row[#row + 1] = { t = t, x = x, src = src, o = pos };
        end
        x = x + w;
        pos = pos + #t;
    end

    for _, run in ipairs(runs) do
        for _, tok in ipairs(tokens(run.t)) do
            if tok == '\n' then
                pos = pos + 1;
                newRow();
            else
                local isSpace = tok:find('^[ \t]+$') ~= nil;
                local rowStart = (x == x0);
                if isSpace then
                    -- Spaces at the start of a wrapped row are dropped, never at the start of the line.
                    -- A dropped space still counts in the text (a row starts after it).
                    if not (rowStart and #rows > 1) then
                        local w = measure(tok);
                        if x + w <= width then put(tok, w, run); else pos = pos + #tok; newRow(); end
                    else
                        pos = pos + #tok;
                        if #rows[#rows] == 0 then rows[#rows].o = pos; end
                    end
                else
                    local w = measure(tok);
                    if x + w > width and not rowStart then
                        newRow();
                        rowStart = true;
                    end
                    if x + w > width then
                        -- Wider than a whole row: break it by characters.
                        for _, ch in ipairs(chars(tok)) do
                            local cw = measure(ch);
                            if x + cw > width and x > x0 then newRow(); end
                            put(ch, cw, run);
                        end
                    else
                        put(tok, w, run);
                    end
                end
            end
        end
    end
    return rows;
end

-- ---------------------------------------------------------------- the scrollbar

---Where the scrollbar's thumb sits on its track.
---@param viewH number The log's visible height.
---@param contentH number The height of all its lines.
---@param scrollY number How far it is scrolled (0 = the oldest line at the top).
---@param trackH number The track's length.
---@param minThumb number The shortest the thumb gets.
---@return number top The thumb's top, from the track's top.
---@return number h The thumb's length (the whole track when everything fits).
function M.thumb(viewH, contentH, scrollY, trackH, minThumb)
    local maxY = contentH - viewH;
    if maxY <= 0 or trackH <= 0 then return 0, math.max(trackH, 0); end
    local h = math.min(trackH, math.max(minThumb or 0, trackH * viewH / contentH));
    local f = math.min(1, math.max(0, scrollY / maxY));
    return (trackH - h) * f, h;
end

---The scroll that puts the thumb's top at top (the inverse of thumb).
function M.scrollFor(top, viewH, contentH, trackH, minThumb)
    local maxY = contentH - viewH;
    if maxY <= 0 then return 0; end
    local _, h = M.thumb(viewH, contentH, 0, trackH, minThumb);
    if trackH - h <= 0 then return 0; end
    local f = math.min(1, math.max(0, top / (trackH - h)));
    return f * maxY;
end

return M;
