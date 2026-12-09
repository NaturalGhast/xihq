--[[
* XIHQ - the settings' Wiki page: which wiki /wiki and the wiki buttons open (in the system's browser).
--]]

local imgui = require('imgui');

local M = {};
local V = { url = nil, api = nil };

local function input(ctx, rows, id, text, help, s, key, hint)
    local theme = require('modules.ui.theme');
    local sc = theme.s;
    local y = rows.label(ctx, text, help);
    V[key] = V[key] or { tostring(rawget(s, key) or '') };
    imgui.SetCursorScreenPos({ ctx.cx, y + 4 * sc });
    imgui.PushItemWidth(ctx.cw);
    imgui.PushStyleColor(ImGuiCol_FrameBg, { 0.05, 0.05, 0.05, 0.85 });
    imgui.InputTextWithHint(id, hint, V[key], 256);
    imgui.PopStyleColor(1);
    imgui.PopItemWidth();
    if imgui.IsItemDeactivatedAfterEdit() and V[key][1] ~= (rawget(s, key) or '') then
        s[key] = V[key][1];
        if rows.save then rows.save(); end
    end
    ctx.y = y + 40 * sc;
end

---The page. ctx: where to draw; rows: the settings window's row helpers; s: the wiki settings.
function M.draw(ctx, rows, s)
    local wiki = require('lib.wiki');
    rows.heading(ctx, 'Wiki');
    local pick = function (id) return function () wiki.choose(s, id); if rows.save then rows.save(); end end; end
    local opts = { { 'Auto: ' .. wiki.site({ site = 'auto' }).name, pick('auto') } };
    for _, w in ipairs(wiki.SITES) do opts[#opts + 1] = { w.name, pick(w.id) }; end
    opts[#opts + 1] = { 'Custom', pick('custom') };
    rows.choice(ctx, '##xc_wiki_site', 'Wiki', "/wiki <words> opens its page in your browser. Auto: the server's.",
        wiki.label(s), opts);
    if s.site == 'custom' and not wiki.isAuto(s) then
        input(ctx, rows, '##xc_wiki_url', 'Page address', 'Where {title} goes in a page\'s address.', s, 'custom_url',
            'https://wiki.example.com/wiki/{title}');
        input(ctx, rows, '##xc_wiki_api', 'API address', 'Its api.php, to check a page exists. Empty: its search.', s, 'custom_api',
            'https://wiki.example.com/api.php');
    end
    rows.note(ctx, "Not on the chosen wiki: BG Wiki's page, else the wiki's search.");
end

return M;
