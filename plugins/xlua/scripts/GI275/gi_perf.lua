-- gi_perf.lua: how much time this script takes from every frame of X-Plane.
-- Only the script itself: what the graphics card does with the screens is not in it. For
-- that, compare the fps rows with the units shown and hidden. perf_log.csv, one row per 10 s.
local P = { text = "measuring..." }
local EVERY, MAX_ROWS = 10, 2000
local file, rows, shown_count
local sum, total, peak, busy, frames, time, count, svt

-- Windows' fine clock; os.clock (1 ms steps, right on average) when it is not available
local now, exact = os.clock, false
do
    local ok, f = pcall(function()
        local ffi = require("ffi")
        pcall(ffi.cdef, "int QueryPerformanceCounter(int64_t *); int QueryPerformanceFrequency(int64_t *);")
        local v = ffi.new("int64_t[1]")
        assert(ffi.C.QueryPerformanceFrequency(v) ~= 0)
        local hz = tonumber(v[0])
        return function() ffi.C.QueryPerformanceCounter(v) return tonumber(v[0]) / hz end
    end)
    if ok and pcall(f) then now, exact = f, true end
end
P.now = function() return now() end

local function clear() sum, total, peak, busy, frames, time, count = { update = 0, draw = 0, window = 0 }, 0, 0, 0, 0, 0, nil end

function P.init(dir, log, shown)
    shown_count, rows = shown, 0
    clear()
    file = log and io.open(dir .. "/perf_log.csv", "w") or nil
    if file then
        file:write("seconds,units_shown,svt_hz,frames,fps,script_ms_per_frame,worst_frame_ms,update_ms,screens_ms,click_windows_ms,clock\n")
    end
end

function P.add(what, t0)
    local d = math.max(0, now() - t0)
    sum[what], busy = sum[what] + d, busy + d
end

-- for callbacks that X-Plane calls directly
function P.wrap(what, fn)
    return function(...)
        local t0 = now()
        local r = fn(...)
        P.add(what, t0)
        return r
    end
end

-- once per frame, before anything else
function P.frame(since)
    local n, hz = shown_count()
    if n ~= count or hz ~= svt then clear() count, svt = n, hz end      -- never mix shown and hidden units, terrain on and off
    total, peak, busy = total + busy, math.max(peak, busy), 0
    frames, time = frames + 1, time + since
    if time < EVERY then return end
    local ms = 1000 / frames
    P.ms, P.fps = total * ms, frames / time
    P.text = string.format("%.2f ms per frame, %.0f fps", P.ms, P.fps)
    if file and rows < MAX_ROWS then
        rows = rows + 1
        file:write(string.format("%.0f,%d,%d,%d,%.1f,%.3f,%.2f,%.3f,%.3f,%.3f,%s\n", XPLMGetElapsedTime(), n, hz, frames, P.fps, P.ms,
            peak * 1000, sum.update * ms, sum.draw * ms, sum.window * ms, exact and "fine" or "1 ms"))
        file:flush()
    end
    clear()
    count = n
end

function P.disable() if file then file:close() file = nil end end

return P
