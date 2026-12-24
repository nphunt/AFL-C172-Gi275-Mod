--[[ XLua 2.0 ]]
-- GI275.lua: three Garmin GI 275 style units (ADI, HSI, EIS) for the Airfoillabs C172 NG Analog.
-- Works beside the G5 mod and shares code with it (Eric Xu / Laminar Research, X-Plane
-- Add-on License, see LICENSE). It changes no aircraft file. Not for real flight.
require("XPLMDefs")
require("XPLMDataAccess")
require("XPLMDisplay")
require("XPLMPanelGraphics")
require("XPLMPlanes")
require("XPLMProcessing")
require("XPLMScenery")
require("XPLMInstance")
require("XPLMMenus")
require("XPLMUtilities")
pcall(require, "XPLMNavigation")       -- only the map needs it, and it can do without

local VERSION = "0.18 test"
local cfg = {
    power_min_volts = 10, boot_s = 4, power_lost_countdown_s = 45, battery_min = 60, battery_charge_min = 120,
    click_small_mm = 10, click_large_mm = 18, drag_px_per_click = 14,
    hold_s = 0.8, tap_move = 20, swipe_up = 30, swipe_zone = 65,
    draw_on_demand = 1, adi_hz = 30, hsi_hz = 30, eis_hz = 10, touch_log = 1, touch_mark = 0, perf_log = 1,
    align_s = 6, roll_pointer_sky = 0,
    vso = 40, vs1 = 48, vfe = 85, vno = 129, vne = 163, vr = 55, vx = 62, vy = 74, vg = 68,
    rpm_max = 3500, rpm_green_lo = 2100, rpm_red = 2700, engine_on_rpm = 500,
    oil_p_min = 20, oil_p_green_lo = 50, oil_p_green_hi = 90, oil_p_max = 115,
    oil_t_green_lo = 100, oil_t_max = 245, ff_green_hi = 12, vac_min = 4.5, vac_max = 5.5, volts_low = 24.5,
    cht_lo = 100, cht_hi = 550, cht_red = 500, egt_lo = 800, egt_hi = 1700,
    fuel_tank = 28, fuel_max = 53, fuel_low = 5, fuel_red = 1.5, alert_delay_s = 3,
    lean_rise_f = 25, lean_drop_f = 8,
}

local function acf_path()
    local m = XPLMGetNthAircraftModel(0)
    if type(m) == "table" then m = m.outPath or m[2] end
    if type(m) == "table" then m = m[1] end
    return (tostring(m or ""):gsub("\\", "/"))
end

local dir
do
    local info = debug and debug.getinfo and debug.getinfo(1, "S")
    local src = info and info.source or ""
    if src:sub(1, 1) == "@" then dir = src:sub(2):gsub("\\", "/"):match("^(.*)/[^/]*$") end
    if not dir or dir == "" then dir = (acf_path():match("^(.*)/[^/]*$") or ".") .. "/plugins/xlua/scripts/GI275" end
end

local function load_module(name)
    local chunk, err = loadfile(dir .. "/" .. name .. ".lua")
    if not chunk then error(err, 0) end
    if setfenv and getfenv then setfenv(chunk, getfenv(1)) end
    return chunk()
end

local U = load_module("gi_util")
local G = load_module("gi_gfx")
local Sim = load_module("gi_sim")
local Sys = load_module("gi_system")
local Menu = load_module("gi_menu")
local Input = load_module("gi_input")
local Pages = load_module("gi_pages")
local Adi = load_module("gi_adi")
local Map = load_module("gi_map")
local Hsi = load_module("gi_hsi")
local Engine = load_module("gi_engine")
local Eis = load_module("gi_eis")
local Gyro = load_module("gi_gyro")
local Panel = load_module("gi_panel")
local Pick = load_module("gi_pick")
local Layout = load_module("gi_layout")
local Breakers = load_module("gi_breakers")
local Setup = load_module("gi_setup")
local Svt = load_module("gi_svt")
local Fail = load_module("gi_fail")
local Perf = load_module("gi_perf")
local Towers = load_module("gi_towers")
local log = U.log
Menu.VERSION = VERSION

-- home: centre of the front face, metres from the aircraft reference point; square_dz: how
-- much further out the version with the square frame sits
local units = {
    { n = 1, key = "adi", name = "ADI", battery = true, pages = { "ADI" }, adi_page = 1,
        home = { -0.2306, 0.3204, 1.3446 }, square_dz = 0.0164, fields = { "baro", "hdg_bug", "alt_bug" } },
    { n = 2, key = "hsi", name = "HSI", battery = true, pages = { "HSI", "HSI Map" },
        home = { -0.2306, 0.2281, 1.3446 }, square_dz = 0.0164, fields = { "hdg_bug", "crs" } },
    { n = 3, key = "eis", name = "EIS", battery = false, pages = { "Main", "AUX", "CHT/EGT", "Fuel" },
        home = { -0.1409, 0.1286, 1.3325 }, square_dz = 0.0015, fields = { "fuel" } },
}

-- options the pilot picks and counters, kept in panel.ini
local DEFAULT = { adi_dev = 1, vspeeds = 1, bearing1 = 0, bearing2 = 0, map_ring = 0, map_range = 4, fuel_est = -1, flight_h = 0,
    svt = 0, svt_headings = 1, svt_signs = 1, svt_slow = 0,
    svt_sky = 1, svt_tint = 30, svt_trim = 6.3, svt_towers = 1,
    ui_x = 40, ui_y = 90 }
local opt = { get = function(k) return Panel.settings[k] or DEFAULT[k] end, set = function(k, v) Panel.set(k, v) end }

Sim.fields.fuel = Sim.new_field("fuel", "Fuel Est", " GAL", 3, 1, 0, cfg.fuel_max, 1, {
    get = function() return math.max(0, Engine.fuel or 0) end, set = function(v) Engine.set_fuel(v) end })
Sim.fields.range = Sim.new_field("range", "Range", " NM", 3, 0, 1, 160, 1, { no_keypad = true,
    get = function() return Map.range() end,
    -- to the right zooms in
    turn = function(n) opt.set("map_range", U.clamp(U.round(opt.get("map_range")) - n, 1, #Map.RANGES)) Map.ring_shown() end })

local function toggle(label, key)
    return { label, function() opt.set(key, opt.get(key) ~= 0 and 0 or 1) end, function() return opt.get(key) ~= 0 and "On" or "Off" end }
end
local BEARING = { [0] = "Off", "NAV1", "GPS", "NAV2" }
local function bearing(n)
    local key = "bearing" .. n
    return { "Bearing " .. n, function() opt.set(key, (U.round(opt.get(key)) + 1) % 4) end, function() return BEARING[U.round(opt.get(key))] end }
end
units[1].options = function() return { toggle("CRS Devs", "adi_dev"), toggle("V-Speeds", "vspeeds"),
    { "Terrain SVT", function() Menu.sub(units[1], "Terrain SVT", { toggle("Syn Terrain", "svt"),
        { "Settings", function() Menu.sub(units[1], "SVT Settings", { toggle("Hrzn Hdg", "svt_headings"), toggle("Apt Signs", "svt_signs") }) end } }) end } } end
units[2].options = function() return { bearing(1), bearing(2), toggle("Range Ring", "map_ring"),
    { "CDI Source", Sim.next_source, function() return Sim.D.nav and Sim.D.nav.name or "" end } } end
units[2].on_page = function(u)
    u.field = u.page == 2 and u.field_by.range or u.fields[1]
    if u.page == 2 then Map.ring_shown() end
end
units[3].on_small, units[3].on_push = Eis.knob, Eis.push
for _, u in ipairs(units) do
    u.on, u.breaker_out, u.zones, u.dirty, u.next_draw = false, false, {}, true, 0
    u.align, u.startup, u.field_by = 0, false, {}
    u.pos, u.box, u.breaker_pos = { unpack(u.home) }, { -0.0413, 0.0413, -0.0413, 0.0413, 0 }, 0
    for i, k in ipairs(u.fields) do u.fields[i] = Sim.fields[k] u.field_by[k] = u.fields[i] end
    if u.key == "hsi" then u.field_by.range = Sim.fields.range end
end

local svt_hz
local loop, drs, cmds, tlog, tlog_rows = nil, {}, {}, nil, 0
local errors = {}

local function report(where, err)       -- each problem once, not every frame
    local s = where .. ": " .. tostring(err)
    if not errors[s] then errors[s] = true log("ERROR " .. s) end
end

-- screens --------------------------------------------------------------------------
local function draw_cb(n)
    local u, t0 = units[n], Perf.now()
    Fail.flags(u, Sim.D)
    local ok, err = pcall(Pages.draw, u, XPLMGetElapsedTime() % 1 < 0.5)
    if not ok then report("draw " .. u.name, err) end
    Perf.add("draw", t0)
end

local function brightness_cb(_, ambient, _, n)
    local ok, r = pcall(Sys.brightness, units[n], ambient)
    return ok and r or 0.5
end

local function no_bezel() end

local function create_device(u)
    u.device = XPLMCreateAvionicsEx({
        screenWidth = G.PX, screenHeight = G.PX, bezelWidth = G.PX, bezelHeight = G.PX,
        screenOffsetX = 0, screenOffsetY = 0, drawOnDemand = cfg.draw_on_demand ~= 0,
        bezelDrawCallback = no_bezel, drawCallback = draw_cb, brightnessCallback = brightness_cb,
        deviceID = "gi275_" .. u.key, deviceName = "GI 275 " .. u.name, refcon = u.n,
        contentType = XPLMWindowContentType.xplm_WindowContentTypePanelGraphics,
    })
    if u.device == nil then error("X-Plane did not create the " .. u.name .. " screen", 0) end
    XPLMSetAvionicsBrightnessRheo(u.device, 1.0)
    XPLMSetAvionicsPopupVisible(u.device, false)
end

-- datarefs and commands ------------------------------------------------------------
local function register(u)
    local pre = "gi275/" .. u.key .. "/"
    local function flag(f) return function() return f() and 1 or 0 end end
    local function add(h) drs[#drs + 1] = h end
    add(U.reg_int(pre .. "powered", flag(function() return u.st.mode ~= "off" end)))
    add(U.reg_int(pre .. "on_battery", flag(function() return u.st.on_battery end)))
    add(U.reg_float(pre .. "battery_min", function() return Sys.minutes(u) end))
    add(U.reg_int(pre .. "page", function() return u.page end))
    add(U.reg_float(pre .. "knob_large_turn", function() return (Input.anim(u)) end))
    add(U.reg_float(pre .. "knob_small_turn", function() return (select(2, Input.anim(u))) end))
    add(U.reg_float(pre .. "knob_push", function() return (select(3, Input.anim(u))) end))
    add(U.reg_float(pre .. "breaker_out", function() return u.breaker_out and 1 or 0 end))
    -- failures: ahrs, airdata, mag, display, battery; 1 = failed
    add(U.reg_int_array(pre .. "fail", #Fail.LIST, function(i) return u.fault[Fail.LIST[i + 1][1]] and 1 or 0 end,
        function(i, v) Fail.set(u, Fail.LIST[i + 1][1], v ~= 0) end))
    add(U.reg_int(pre .. "shown", flag(function() return Panel.is_shown(u) end)))
    local function command(name, text, down, up)
        local ref = XPLMCreateCommand(pre .. name, "GI 275 " .. u.name .. ": " .. text)
        cmds[#cmds + 1] = { ref, U.reg_cmd(ref, function(_, phase)
            local fn = phase == 0 and down or phase == 2 and up
            if fn then
                local ok, err = pcall(fn)
                if not ok then report(name, err) end
            end
        end) }
    end
    command("large_cw", "large knob right", function() Input.knob(u, "large", 1) end)
    command("large_ccw", "large knob left", function() Input.knob(u, "large", -1) end)
    command("small_cw", "small knob right", function() Input.knob(u, "small", 1) end)
    command("small_ccw", "small knob left", function() Input.knob(u, "small", -1) end)
    command("push", "push the small knob (hold: menu)", function() Input.push_down(u) end, function() Input.push_up(u) end)
    command("breaker_toggle", "circuit breaker in / out", function() Panel.request("breaker", u.key) end)
end

-- every frame ----------------------------------------------------------------------
-- how often the terrain is drawn; nil while there is none
function svt_hz(D)
    local u = units[1]
    if not Panel.is_shown(u) or u.st.mode ~= "on" then return nil end
    Fail.flags(u, D)
    if not Svt.active(u, D) then return nil end
    return opt.get("svt_slow") ~= 0 and math.min(15, cfg.adi_hz) or cfg.adi_hz
end

local function tick(dt)
    local D = Sim.read(dt)
    Adi.update(dt, D)
    Map.update(dt)
    for _, u in ipairs(units) do
        Fail.flags(u, D)
        local mode, cd = u.st.mode, u.st.countdown and math.ceil(u.st.countdown)
        Sys.update(u, dt, D)
        Input.update(u, math.min(dt, 0.1))
        if u.st.mode == "on" and mode ~= "on" then      -- just started
            u.align = u.key ~= "eis" and cfg.align_s or 0
            u.startup = u.key == "eis" and D.on_ground
            u.att_lost = false
        end
        if not D.att_ok then u.att_lost = true
        elseif u.att_lost then u.att_lost, u.align = false, cfg.align_s end     -- sensors back: align again
        Fail.messages(u, D, Sys.message)
        if u.st.mode == "on" and D.att_ok then u.align = math.max(0, u.align - dt) end
        if not D.on_ground then u.startup = false end
        if u.banner_t then u.banner_t = u.banner_t > dt and u.banner_t - dt or nil end
        if u.st.mode ~= mode or (u.st.countdown and math.ceil(u.st.countdown)) ~= cd then u.dirty = true end
    end
    Engine.update(dt, D, units[3].st.mode == "on")
    Panel.update(dt)
    Svt.update(opt.get("svt") ~= 0 and Panel.is_shown(units[1]) and units[1].st.mode == "on", Adi.PPD * G.S, D)
    local working = false
    for i = 1, 2 do
        local u = units[i]
        Fail.flags(u, D)
        working = working or Panel.is_shown(u) and D.hdg_ok and u.st.mode == "on" and u.align <= 0
    end
    Gyro.update(dt, D, working)
    Pick.update()
    Setup.update()
    Breakers.update()
    local t = XPLMGetElapsedTime()
    for _, u in ipairs(units) do
        -- a hidden unit draws nothing; a dark one only once
        if Panel.is_shown(u) and (u.dirty or u.st.mode == "on" and t >= u.next_draw) then
            u.dirty, u.next_draw = false, t + 1 / math.max(1, u.n == 1 and svt_hz(D) or cfg[u.key .. "_hz"])
            if cfg.draw_on_demand ~= 0 then XPLMAvionicsNeedsDrawing(u.device) end
        end
    end
end

local function loop_cb(since)
    Perf.frame(since or 0)
    local t0 = Perf.now()
    local ok, err = pcall(tick, U.clamp(since or 0, 0, 1))
    if not ok then report("update", err) end
    Perf.add("update", t0)
    return -1
end

local function on_event(u, part, x, y)
    if not tlog or tlog_rows >= 5000 then return end
    tlog_rows = tlog_rows + 1
    tlog:write(string.format("%.2f,%s,%s,%.1f,%.1f,%s\n", XPLMGetElapsedTime(), u and u.name or "-", part, x or -1, y or -1, Pick.trace()))
    tlog:flush()
end

-- lifecycle ------------------------------------------------------------------------
local function teardown()
    if loop then pcall(XPLMDestroyFlightLoop, loop) loop = nil end
    pcall(Pick.disable)
    pcall(Setup.disable)
    pcall(Breakers.disable)
    pcall(Engine.keep)
    pcall(Panel.disable)
    Svt.destroy()
    for _, u in ipairs(units) do
        if u.device then pcall(XPLMDestroyAvionics, u.device) u.device = nil end
    end
    for _, c in ipairs(cmds) do pcall(U.unreg_cmd, c[1], c[2]) end
    for _, h in ipairs(drs) do pcall(U.unreg_dataref, h) end
    cmds, drs = {}, {}
    G.destroy()
    if tlog then tlog:close() tlog = nil end
    Perf.disable()
end

local function enable()
    U.read_ini(dir .. "/config.ini", cfg)
    G.init()
    Sim.init(U)
    Sys.init(U, cfg)
    Menu.init(U, Sys, G)
    Input.init(U, cfg, Sys, Menu, Sim)
    Sim.fields.fuel.max = cfg.fuel_max
    Svt.init(U, G, opt, Adi.PPD, Towers)
    Adi.init(G, U, cfg, Menu, opt, Svt)
    Map.init(G, U, opt)
    Hsi.init(G, U, Menu, Adi, Map, Sim, opt)
    Engine.init(U, cfg, opt)
    Eis.init(G, U, cfg, Menu, Engine)
    Gyro.init(U, dir)
    Pages.init(G, Menu, Sys, Sim, cfg, Adi, Hsi, Eis)
    Layout.init(U, units, Panel)
    Panel.init(U, dir, units, Input.anim, Layout, Setup, Breakers)
    Fail.init(U)
    Perf.init(dir, cfg.perf_log ~= 0, function()
        local n = 0
        for _, u in ipairs(units) do if Panel.is_shown(u) then n = n + 1 end end
        return n, svt_hz(Sim.D) or 0
    end)
    Setup.init(U, G, units, Panel, Pick, Layout, Fail, Perf, Svt, opt)
    Breakers.init(U, units, Panel, Pick)
    Pick.init(U, cfg, units, Panel, Input, Perf)
    Pick.on_event = on_event
    for _, u in ipairs(units) do
        Fail.new(u)
        Sys.new(u)
        Input.new(u)
        u.on_power_off = function(x)
            Input.reset(x)
            x.startup, x.lean_mode, x.banner_t = false, false, nil
            if x.key == "eis" then Engine.reset() end
        end
        register(u)             -- before the object that uses these datarefs
        create_device(u)
    end
    Panel.enable(acf_path())
    Pick.enable()
    Breakers.enable()
    if cfg.touch_log ~= 0 then
        tlog, tlog_rows = io.open(dir .. "/touch_log.csv", "w"), 0
        if tlog then tlog:write("seconds,unit,part,x,y," .. Pick.TRACE .. "\n") end
    end
    -- before the flight model: X-Plane wants instances made then
    loop = XPLMCreateFlightLoop({ phase = XPLMFlightLoopPhaseType.xplm_FlightLoop_Phase_BeforeFlightModel, callbackFunc = loop_cb })
    XPLMScheduleFlightLoop(loop, -1, true)
    log("version " .. VERSION .. " ready, " .. dir)
end

function XPluginStart() return true end

function XPluginEnable()
    local ok, err = pcall(enable)
    if not ok then
        log("ERROR not started: " .. tostring(err))
        pcall(teardown)
        return false
    end
    return true
end

function XPluginDisable() teardown() end
function XPluginStop() end

function XPluginReceiveMessage(from, msg)
    -- a new flight: the units start again with the aircraft's power
    if from == (XPLM_PLUGIN_XPLANE or 0) and msg == (XPLM_MSG_AIRPORT_LOADED or 103) then
        for _, u in ipairs(units) do
            Fail.new(u)         -- a new flight starts with sound units
            if u.st then Sys.power_off(u) u.st.ext_prev, u.dirty = false, true end
        end
    end
end
