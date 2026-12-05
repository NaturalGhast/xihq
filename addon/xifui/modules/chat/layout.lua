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
---@return table rows { { { t = text, x = offset, src = run }, ... }, ... }
function M.wrap(runs, width, measure, indent)
    indent = indent or 0;
    width = math.max(width, 1);
    local rows = { {} };
    local x, x0 = 0, 0;   -- x0: where the current row starts

    local function newRow()
        rows[#rows + 1] = {};
        x, x0 = indent, indent;
    end
    local function put(t, w, src)
        local row = rows[#rows];
        local last = row[#row];
        if last and last.src == src then
            last.t = last.t .. t;
        else
            row[#row + 1] = { t = t, x = x, src = src };
        end
        x = x + w;
    end

    for _, run in ipairs(runs) do
        for _, tok in ipairs(tokens(run.t)) do
            if tok == '\n' then
                newRow();
            else
                local isSpace = tok:find('^[ \t]+$') ~= nil;
                local rowStart = (x == x0);
                if isSpace then
                    -- Spaces at the start of a wrapped row are dropped, never at the start of the line.
                    if not (rowStart and #rows > 1) then
                        local w = measure(tok);
                        if x + w <= width then put(tok, w, run); else newRow(); end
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

return M;
