--[[
* XIHQ - the typeface for text when FFXIV's isn't imported: Segoe UI on Windows.
*
* Under Wine or Proton (Linux, Steam Deck) there is no Segoe UI. Wine maps the Linux root to drive Z:,
* so the Linux system's own fonts are read from there instead: Noto Sans, DejaVu Sans or Liberation Sans,
* at the places Debian/Ubuntu, Arch/SteamOS and Fedora keep them, and inside Steam's runtime container
* (where the host's /usr is at /run/host/usr). Last come the fonts a Proton or Wine prefix has itself.
]]--

local M = {};

-- Each family: its regular and bold (or semibold) file names, and the folders they may be in. Folders
-- are tried in order; {fonts} is the Windows (or prefix) Fonts folder.
local LINUX_ROOTS = { 'Z:\\usr\\share\\fonts\\', 'Z:\\run\\host\\usr\\share\\fonts\\', 'Z:\\run\\host\\fonts\\' };

local function linux(subdirs)
    local out = {};
    for _, root in ipairs(LINUX_ROOTS) do
        for _, sub in ipairs(subdirs) do out[#out + 1] = root .. sub; end
    end
    return out;
end

M.FAMILIES = {
    { name = 'Segoe UI', regular = 'segoeui.ttf', bold = 'seguisb.ttf', dirs = { '{fonts}' } },
    { name = 'Noto Sans', regular = 'NotoSans-Regular.ttf', bold = { 'NotoSans-SemiBold.ttf', 'NotoSans-Bold.ttf' },
      dirs = linux({ 'truetype\\noto\\', 'noto\\', 'google-noto\\', 'TTF\\', '' }) },
    { name = 'DejaVu Sans', regular = 'DejaVuSans.ttf', bold = 'DejaVuSans-Bold.ttf',
      dirs = linux({ 'truetype\\dejavu\\', 'TTF\\', 'dejavu-sans-fonts\\', 'dejavu\\', 'truetype\\', '' }) },
    { name = 'Liberation Sans', regular = 'LiberationSans-Regular.ttf', bold = 'LiberationSans-Bold.ttf',
      dirs = linux({ 'truetype\\liberation2\\', 'truetype\\liberation\\', 'liberation-sans\\',
                     'liberation-sans-fonts\\', 'liberation\\', 'TTF\\', '' }) },
    -- What a Proton prefix carries (Liberation under Windows names), then Wine's own Tahoma.
    { name = 'Arial', regular = 'arial.ttf', bold = 'arialbd.ttf', dirs = { '{fonts}' } },
    { name = 'Tahoma', regular = 'tahoma.ttf', bold = 'tahomabd.ttf',
      dirs = { '{fonts}', 'Z:\\usr\\share\\wine\\fonts\\', 'Z:\\usr\\lib\\wine\\fonts\\',
               'Z:\\opt\\wine-stable\\share\\wine\\fonts\\' } },
};

---The Windows Fonts folder (Wine's prefix has one too, though it holds few fonts).
---@param getenv function? os.getenv, or a stand-in
function M.fontsDir(getenv)
    local win = (getenv or os.getenv)('WINDIR') or (getenv or os.getenv)('SystemRoot');
    if not win or win == '' then win = 'C:\\Windows'; end
    if not win:match('[\\/]$') then win = win .. '\\'; end
    return win .. 'Fonts\\';
end

---The first family found: its regular file, its bold (the regular when it has none) and its name.
---@param exists function? ashita.fs.exists, or a stand-in
---@param getenv function? os.getenv, or a stand-in
---@return string? regular, string? bold, string? name
function M.find(exists, getenv)
    exists = exists or (ashita and ashita.fs and ashita.fs.exists);
    if not exists then return nil; end
    local fonts = M.fontsDir(getenv);
    local function present(dir, files)
        if type(files) ~= 'table' then files = { files }; end
        for _, f in ipairs(files) do
            local p = dir .. f;
            local ok, yes = pcall(exists, p);
            if ok and yes then return p; end
        end
        return nil;
    end
    for _, fam in ipairs(M.FAMILIES) do
        local dirs = {};
        for _, d in ipairs(fam.dirs) do
            if d == '{fonts}' then
                dirs[#dirs + 1] = fonts;
                if fonts:lower() ~= 'c:\\windows\\fonts\\' then dirs[#dirs + 1] = 'C:\\Windows\\Fonts\\'; end
            else
                dirs[#dirs + 1] = d;
            end
        end
        for _, d in ipairs(dirs) do
            local regular = present(d, fam.regular);
            if regular then
                -- The bold from the same folder first, so the two match.
                local bold = present(d, fam.bold);
                if not bold then
                    for _, d2 in ipairs(dirs) do bold = bold or present(d2, fam.bold); end
                end
                return regular, bold or regular, fam.name;
            end
        end
    end
    return nil;
end

-- Typefaces merged into the main one for the symbols it lacks (Segoe UI has no ♪ ★ ♂ ◆ ① and such; the game's
-- text has them): one for symbols, then one with everything in Shift-JIS (Japanese), first found of each.
M.FALLBACKS = {
    { 'seguisym.ttf', dirs = { '{fonts}' } },
    { 'DejaVuSans.ttf', dirs = linux({ 'truetype\\dejavu\\', 'TTF\\', 'dejavu-sans-fonts\\', 'dejavu\\', 'truetype\\', '' }) },
    { 'NotoSansSymbols2-Regular.ttf', dirs = linux({ 'truetype\\noto\\', 'noto\\', 'google-noto\\', 'TTF\\', '' }) },
};
M.FALLBACKS_JA = {
    { 'YuGothR.ttc', 'YuGothM.ttc', 'meiryo.ttc', 'msgothic.ttc', dirs = { '{fonts}' } },
    { 'NotoSansCJK-Regular.ttc', 'NotoSansCJKjp-Regular.otf', 'NotoSansJP-Regular.otf',
      dirs = linux({ 'opentype\\noto-cjk\\', 'noto-cjk\\', 'opentype\\noto\\', 'google-noto-cjk\\', 'OTF\\', 'noto\\', '' }) },
    { 'msgothic.ttf', 'msgothic.ttc', dirs = { 'Z:\\usr\\share\\wine\\fonts\\', 'Z:\\usr\\lib\\wine\\fonts\\' } },
};

---The fallback typefaces present: a symbols one and a Japanese one, each when found (in that order).
---@param exists function? ashita.fs.exists, or a stand-in
---@param getenv function? os.getenv, or a stand-in
---@return string[]
function M.fallbacks(exists, getenv)
    exists = exists or (ashita and ashita.fs and ashita.fs.exists);
    if not exists then return {}; end
    local fonts = M.fontsDir(getenv);
    local function first(list)
        for _, fam in ipairs(list) do
            for _, d in ipairs(fam.dirs) do
                d = d == '{fonts}' and fonts or d;
                for _, f in ipairs(fam) do
                    local ok, yes = pcall(exists, d .. f);
                    if ok and yes then return d .. f; end
                end
            end
        end
    end
    local out = {};
    out[#out + 1] = first(M.FALLBACKS);
    out[#out + 1] = first(M.FALLBACKS_JA);
    return out;
end

return M;
