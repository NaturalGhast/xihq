--[[
* XIHQ - which thread the game draws on, so code patches are only rewritten or freed there.
*
* Ashita runs /addon unload and /addon reload on its command thread while the game goes on drawing. A hook's bytes
* rewritten from there can be run half-written, and a stub freed from there can be inside a call (review H1,
* 2026-12-14). So an unload off the drawing thread only switches the hooks off (they then do what the game's own
* code did) and leaves them, and the next load takes them over; the full restore runs only on the drawing thread
* (a crash in XIHQ's frame: lib/failsafe's trip).
*
* M.mark() at the start of each d3d_present; M.here() is true only on that thread (false before any frame).
--]]

local M = { tid = nil };

local okFfi, ffi = pcall(require, 'ffi');
if okFfi then pcall(ffi.cdef, [[ uint32_t xihq_dt_GetCurrentThreadId(void) __asm__("GetCurrentThreadId"); ]]); end

M.sys = {
    tid = function () return tonumber(ffi.C.xihq_dt_GetCurrentThreadId()); end,
};

---The drawing thread is this one (d3d_present).
function M.mark()
    local ok, t = pcall(M.sys.tid);
    if ok and t then M.tid = t; end
end

---True when running on the thread the game draws on.
function M.here()
    if not M.tid then return false; end
    local ok, t = pcall(M.sys.tid);
    return ok and t == M.tid;
end

return M;
