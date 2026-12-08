--[[
* XIHQ - the settings' Updates page (lib/update does the work).
--]]

local M = {};

---Whether the page's name gets a mark: a newer release is out.
function M.mark()
    local ok, up = pcall(require, 'lib.update');
    return ok and up.available ~= nil;
end

---The page. ctx: where to draw; rows: the settings window's row helpers; s: the updates settings.
function M.draw(ctx, rows, s)
    local up = require('lib.update');
    local colours = require('modules.ui.theme').C;
    rows.heading(ctx, 'Updates');
    local line, col;
    if up.job then
        line, col = (up.job.kind == 'check' and 'Checking...' or ('Downloading ' .. (up.job.rel and up.job.rel.version or '') .. '...')), colours.dim;
    elseif up.available then
        line, col = ('%s is out. Installed: %s.'):format(up.available.version, up.current), colours.good;
    elseif up.lastError then
        line, col = up.lastError, colours.bad;
    else
        line, col = ('Installed: %s.%s'):format(up.current, up.state.checked and ' Up to date.' or ''), colours.dim;
    end
    rows.note(ctx, line, col);
    rows.toggle(ctx, s, 'check', 'Check for updates daily', 'Asks GitHub once a day. Nothing else goes online.', nil, nil, true);
    rows.toggle(ctx, s, 'prerelease', 'Include betas', nil, nil, nil, true);
    rows.toggle(ctx, s, 'auto', 'Install updates automatically', 'Not in a fight or a cutscene. XIHQ reloads.');
    rows.action(ctx, '##xc_upd_check', 'Check now', nil, 'Check now', function () up.check(true); end);
    if up.available then
        rows.action(ctx, '##xc_upd_install', 'Install', 'Your settings are kept.', 'Install ' .. up.available.version,
            function () up.slash({ '/xihq', 'update' }); end);
    end
    local back = up.backupVersion();
    if back then
        rows.action(ctx, '##xc_upd_back', 'Roll back', nil, 'Back to ' .. back, function () up.rollback(); end);
    end
end

return M;
