-- gi_gyro.lua: keeps the old heading gyro in step with the GI 275, because the KAP 140
-- steers by it. Adapted from g5_panel.lua. Only one script may do this, and the G5 goes first.
local Y = {}
local U, g5_ini
local h, t, tries, g5_busy = {}, 0, 0, false

function Y.init(util, dir)
    U, g5_ini = util, dir:gsub("[^/]+$", "") .. "G5/panel.ini"
    h.cmd = U.find_cmd("sim/instruments/DG_sync_mag")
    h.vac = U.find("sim/cockpit2/gauges/indicators/heading_vacuum_deg_mag_pilot")
    t, tries = 0, 0
end

-- 1 while the G5 does it. An older G5 mod has no such dataref: then its saved "shown"
-- switch decides. Looked up every time, because either script may load first.
local function look_for_g5()
    local ref = XPLMFindDataRef("laminar/g5/sync_active")
    if ref and XPLMIsDataRefGood(ref) then g5_busy = XPLMGetDatai(ref) ~= 0 return end
    g5_busy = false
    ref = XPLMFindDataRef("laminar/g5/breaker_out")
    if not (ref and XPLMIsDataRefGood(ref)) then return end        -- not running
    local f = io.open(g5_ini, "r")
    if not f then return end
    for line in f:lines() do
        if line:match("^%s*on%s*=%s*1") then g5_busy = true end
    end
    f:close()
end

-- working: a GI 275 ADI or HSI is shown, on and has a heading
function Y.update(dt, D, working)
    t = t + dt
    if t < 0.5 or D.paused or not working or not h.cmd or not h.vac then return end
    t = 0
    look_for_g5()
    if g5_busy then tries = 0 return end
    local err = U.angdiff(U.getf(h.vac, 0), D.hdg)
    if math.abs(err) < 0.3 then tries = 0 return end
    if tries == 0 and math.abs(err) > 3 then
        U.log(string.format("heading gyro was %.0f deg off, set to the GI 275's heading", err))
    end
    tries = tries + 1
    -- a stopped gyro may not follow: keep trying, but slowly
    if tries <= 20 or tries % 20 == 0 then U.cmd_once(h.cmd) end
end

return Y
