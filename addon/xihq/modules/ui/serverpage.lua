--[[
* XIHQ - the settings' Server page: the server XIHQ sees, the rules it uses there (lib/serverprofile), and
* what it has learned in play.
--]]

local M = {};

---The page. ctx: where to draw; rows: the settings window's row helpers.
function M.draw(ctx, rows)
    local sp = require('lib.serverprofile');
    local colours = require('modules.ui.theme').C;
    local id, P = sp.server(), sp.active();
    rows.heading(ctx, 'Server');
    rows.note(ctx, ('%s%s.'):format(id.host and (id.host .. ', ') or '', id.label));
    local auto = sp.build(id.profile);
    local opts = { { 'Auto (' .. (auto and auto.label or id.profile) .. ')', function () sp.pick('auto'); end } };
    for _, name in ipairs(sp.names()) do
        local b = sp.build(name);
        if b then opts[#opts + 1] = { b.label, function () sp.pick(name); end }; end
    end
    rows.choice(ctx, '##xc_server_rules', 'Rules', 'Timings and data XIHQ uses here.',
        P.auto and ('Auto (' .. P.label .. ')') or P.label, opts);
    rows.note(ctx, sp.rulesLine());
    if #P.uncertain > 0 then rows.note(ctx, 'Not confirmed here: ' .. table.concat(P.uncertain, ', ') .. '.'); end
    rows.heading(ctx, 'Learned in play');
    rows.note(ctx, sp.learnedLine());
    if not sp.learning() then
        rows.note(ctx, "Shown only: this server's rules are exact.");
    else
        rows.note(ctx, 'Used in place of the rules above once there are enough.', colours.dim);
    end
    rows.action(ctx, '##xc_server_forget', 'Forget what was learned', nil, 'Clear', function () sp.forget(); end);
    rows.note(ctx, 'Own profiles: Ashita\\config\\addons\\xihq\\servers\\<name>.lua. Then /addon reload xihq.');
end

return M;
