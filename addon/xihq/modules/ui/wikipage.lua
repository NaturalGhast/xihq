--[[
* XIHQ - the settings' Wiki page: which wiki /wiki reads, and whether it opens in the game or the browser.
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
    local site = wiki.site(s);
    local opts = {};
    for _, w in ipairs(wiki.SITES) do
        opts[#opts + 1] = { w.name, function () s.site = w.id; wiki.history, wiki.view = {}, nil; if rows.save then rows.save(); end end };
    end
    opts[#opts + 1] = { 'Custom', function () s.site = 'custom'; wiki.history, wiki.view = {}, nil; if rows.save then rows.save(); end end };
    rows.choice(ctx, '##xc_wiki_site', 'Wiki', '/wiki <words> searches it.', s.site == 'custom' and 'Custom' or site.name, opts);
    rows.toggle(ctx, s, 'browser', 'Open in browser', 'Off: in a window in the game.');
    if s.site == 'custom' then
        input(ctx, rows, '##xc_wiki_url', 'Page address', 'Where {title} goes in a page\'s address.', s, 'custom_url',
            'https://wiki.example.com/wiki/{title}');
        input(ctx, rows, '##xc_wiki_api', 'API address', 'Its api.php. Empty: pages open in the browser.', s, 'custom_api',
            'https://wiki.example.com/api.php');
    end
    rows.note(ctx, 'Pages are fetched only when you ask, and kept until XIHQ unloads.');
end

return M;
