-- gi_engine.lua: engine values, fuel totalizer, lean assist and alerts (no drawing).
-- Values come from the aircraft's own gauges (Airfoillabs), with X-Plane's as a fallback.
-- Units were checked against X-Plane's in a recorded engine run (work/PHASE0.md).
local E = { v = { egt = {}, cht = {} } }
local U, cfg, set                       -- set: options and counters kept between flights
local H = {}
local KG_GAL = 2.7216                   -- 100LL, kg per US gallon
local AFL = { rpm = "C172/cockpit/rpm", oil_p = "C172/cockpit/oilPress", oil_t = "C172/cockpit/oilTemp",
    ff = "C172/cockpit/fuelFlow", fuel_l = "C172/cockpit/lFuelQty", fuel_r = "C172/cockpit/rFuelQty",
    amps = "C172/cockpit/amps", vac = "C172/cockpit/vacPress", tach = "C172/cockpit/rpmHobbs" }
local ENG = "sim/cockpit2/engine/indicators/"
local XP = { rpm = ENG .. "engine_speed_rpm", oil_p = ENG .. "oil_pressure_psi", oil_t = ENG .. "oil_temperature_deg_C",
    ff = ENG .. "fuel_flow_kg_sec", fuel = "sim/cockpit2/fuel/fuel_quantity",
    egt = ENG .. "EGT_CYL_deg_cel", cht = ENG .. "CHT_CYL_deg_cel",
    amps = "sim/cockpit2/electrical/battery_amps", vac = "sim/cockpit2/gauges/indicators/suction_1_ratio",
    hobbs = "sim/time/hobbs_time" }

function E.init(util, config, settings)
    U, cfg, set = util, config, settings
    for i = 1, 4 do
        AFL["egt" .. i], AFL["cht" .. i] = "C172/engine/egtCyl_" .. i, "C172/engine/chtCyl_" .. i
    end
    E.found = nil
end

-- the aircraft may create its datarefs after this script starts, so look until found
local look_t = 0
local function find(dt)
    look_t = look_t - dt
    if E.found or look_t > 0 then return end
    look_t = 2
    local all = true
    for k, name in pairs(AFL) do
        if not H[k] then H[k] = XPLMFindDataRef(name) end
        all = all and H[k] ~= nil
    end
    for k, name in pairs(XP) do if not H["xp_" .. k] then H["xp_" .. k] = XPLMFindDataRef(name) end end
    E.found = all
end

local function f_of(c) return c * 1.8 + 32 end

local function read()
    local v = E.v
    local function pick(k, fallback)
        if H[k] then return U.getf(H[k], 0) end
        return fallback(U.getfa(H["xp_" .. k], 0, 0))
    end
    local function same(x) return x end
    v.rpm, v.oil_p, v.oil_t = pick("rpm", same), pick("oil_p", same), pick("oil_t", same)
    v.ff = pick("ff", function(x) return x * 3600 / KG_GAL end)
    v.amps, v.vac = pick("amps", same), pick("vac", function(x) return x * 5 end)
    v.fuel_l = H.fuel_l and U.getf(H.fuel_l, 0) or U.getfa(H.xp_fuel, 0, 0) / KG_GAL
    v.fuel_r = H.fuel_r and U.getf(H.fuel_r, 0) or U.getfa(H.xp_fuel, 1, 0) / KG_GAL
    for i = 1, 4 do
        v.egt[i] = H["egt" .. i] and U.getf(H["egt" .. i], 0) or f_of(U.getfa(H.xp_egt, i - 1, 0))
        v.cht[i] = H["cht" .. i] and U.getf(H["cht" .. i], 0) or f_of(U.getfa(H.xp_cht, i - 1, 0))
    end
    -- tach drums: four whole digits and the tenths, each stored as digit / 10
    v.tach = nil
    if H.tach then
        local t = 0
        for i = 0, 3 do t = t * 10 + math.floor(U.getfa(H.tach, i, 0) * 10 + 0.001) end
        v.tach = t + U.getfa(H.tach, 4, 0)
    end
    v.hobbs = H.xp_hobbs and U.getf(H.xp_hobbs, 0) / 3600 or 0
end

local function hottest(t)
    local k = 1
    for i = 2, 4 do if t[i] > t[k] then k = i end end
    return k
end
function E.spread(t) return math.max(t[1], t[2], t[3], t[4]) - math.min(t[1], t[2], t[3], t[4]) end

-- lean assist (p. 72-74) ---------------------------------------------------------------
-- A cylinder peaks once it rose by lean_rise_f and then fell by lean_drop_f.
local L = { state = "ground" }
E.lean = L
function E.lean_reset()
    L.state, L.first, L.last, L.start, L.top, L.ff_top, L.peak, L.t = "ready", nil, nil, nil, {}, {}, {}, 0
end
E.LEAN_TEXT = { ground = { "Ground", "Inhibit" }, ready = { "Ready", "To Lean" }, looking = { "Looking", "For Peak" },
    first = { "First", "Peak" }, last = { "Last", "Peak" } }

local function lean(on_ground, dt)
    local v = E.v
    if on_ground then L.state = "ground" return end
    if L.state == "ground" or not L.top then E.lean_reset() end
    L.t = L.t + dt
    if not L.start then
        L.start = {}
        for i = 1, 4 do L.start[i], L.top[i], L.ff_top[i] = v.egt[i], v.egt[i], v.ff end
    end
    local rising, done, newest = false, 0, nil
    for i = 1, 4 do
        if L.peak[i] then done = done + 1
        else
            if v.egt[i] > L.top[i] then L.top[i], L.ff_top[i] = v.egt[i], v.ff end
            -- before any real rise the starting point follows the temperature down
            if L.top[i] - L.start[i] < cfg.lean_rise_f and v.egt[i] < L.start[i] then
                L.start[i], L.top[i], L.ff_top[i] = v.egt[i], v.egt[i], v.ff
            end
            if L.top[i] - L.start[i] >= cfg.lean_rise_f then
                rising = true
                if L.top[i] - v.egt[i] >= cfg.lean_drop_f then
                    L.peak[i], done, newest = { t = L.top[i], ff = L.ff_top[i] }, done + 1, i
                    if not L.first then L.first, L.t = i, 0 end
                end
            end
        end
    end
    if done == 4 and newest then L.last, L.t = newest, 0 end
    L.state = L.last and "last" or L.first and "first" or rising and "looking" or "ready"
end

-- alerts (p. 86-88) ----------------------------------------------------------------------
-- level 2 = warning, 1 = caution. page: where it can be seen besides the Main page.
local alerts = {}
E.alerts = alerts
local function level_of(id)
    local v = E.v
    local run = v.rpm > cfg.engine_on_rpm
    if id == "rpm" then return v.rpm > cfg.rpm_red + 10 and 2 or 0 end
    if id == "oil_p" then
        if not run then return 0 end
        return (v.oil_p < cfg.oil_p_min or v.oil_p > cfg.oil_p_max) and 2 or 0
    end
    if id == "oil_t" then return v.oil_t > cfg.oil_t_max and 2 or 0 end
    if id == "cht" then return math.max(unpack(v.cht)) > cfg.cht_red and 2 or 0 end
    if id == "fuel" then
        local m = math.min(v.fuel_l, v.fuel_r)
        return m < cfg.fuel_red and 2 or m < cfg.fuel_low and 1 or 0
    end
    if id == "vac" then return run and (v.vac < cfg.vac_min or v.vac > cfg.vac_max) and 1 or 0 end
    if id == "volts" then return v.volts < cfg.volts_low and 1 or 0 end
    return 0
end
local IDS = { "rpm", "oil_p", "oil_t", "cht", "fuel", "vac", "volts" }
local ON_PAGE = { rpm = "all", fuel = "all", cht = "CHT/EGT" }

local function check(dt)
    for _, id in ipairs(IDS) do
        local a, l = alerts[id] or { level = 0, t = 0, ack = true, after = 0 }, level_of(id)
        alerts[id] = a
        a.after = math.max(0, a.after - dt)
        a.t = l > a.level and a.t + dt or 0
        if a.t >= cfg.alert_delay_s then a.level, a.ack, a.t = l, false, 0
        elseif l < a.level then a.level = l if l == 0 then a.ack = true end end
    end
end

-- highest first: new warning, seen warning, new caution, seen caution
function E.top_alert()
    local best, rank = nil, 0
    for _, id in ipairs(IDS) do
        local a = alerts[id]
        if a and a.level > 0 then
            local r = a.level * 2 + (a.ack and 0 or 1)
            if r > rank then best, rank = a, r end
        end
    end
    return best
end

function E.unseen()
    local t = E.top_alert()
    if not t then return false end
    for _, id in ipairs(IDS) do if alerts[id].level > 0 and not alerts[id].ack then return true end end
    return false
end

-- true when everything unacknowledged can be seen on that page
function E.acknowledge(page)
    for _, id in ipairs(IDS) do
        local a = alerts[id]
        if a and a.level > 0 and not a.ack and page ~= "Main" and ON_PAGE[id] ~= "all" and ON_PAGE[id] ~= page then return false end
    end
    for _, id in ipairs(IDS) do
        local a = alerts[id]
        if a and a.level > 0 and not a.ack then a.ack, a.after = true, 5 end
    end
    return true
end

-- does the gauge of this alert blink right now
function E.blinks(id) local a = alerts[id] return a and a.level > 0 and (not a.ack or a.after > 0) end
function E.level(id) return alerts[id] and alerts[id].level or 0 end

-- shock cooling: the fastest falling cylinder, deg F per minute
local cool = { t = 0 }
local function cooling(dt)
    cool.t = cool.t + dt
    if not cool.ref then cool.ref, cool.t = { unpack(E.v.cht) }, 0 end
    if cool.t >= 10 then
        local worst = 0
        for i = 1, 4 do worst = math.max(worst, (cool.ref[i] - E.v.cht[i]) * 60 / cool.t) end
        E.v.cooling, cool.ref, cool.t = worst, { unpack(E.v.cht) }, 0
    end
end

-- every frame -------------------------------------------------------------------------
local kept_t = 0
function E.update(dt, D, powered)
    find(dt)
    read()
    local v = E.v
    v.volts, v.hot_egt, v.hot_cht = D.bus0, hottest(v.egt), hottest(v.cht)
    if D.paused then dt = 0 end
    -- the totalizer needs the flow sensor, so it only counts while the unit has power
    E.fuel, E.used, E.flight = E.fuel or set.get("fuel_est"), E.used or 0, E.flight or set.get("flight_h")
    if powered then
        local burn = math.max(0, v.ff) * dt / 3600
        E.used = E.used + burn
        if E.fuel >= 0 then E.fuel = math.max(0, E.fuel - burn) end
        if not D.on_ground then E.flight = E.flight + dt / 3600 end
        kept_t = kept_t + dt
        if kept_t >= 30 then E.keep() end
        cooling(dt)
        lean(D.on_ground, dt)
        check(dt)
    end
end

function E.keep()
    kept_t = 0
    if E.fuel then set.set("fuel_est", U.round(E.fuel * 100) / 100) set.set("flight_h", U.round(E.flight * 1000) / 1000) end
end

function E.reset()                      -- unit switched off
    E.keep()
    for k in pairs(alerts) do alerts[k] = nil end
    E.used, cool.ref = 0, nil
    E.lean_reset()
end
function E.set_fuel(gal) E.fuel, E.used = U.clamp(gal, 0, cfg.fuel_max), 0 E.keep() end
function E.has_fuel() return E.fuel ~= nil and E.fuel >= 0 end

return E
