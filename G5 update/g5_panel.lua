-- g5_panel.lua: shows the G5s in the 3D panel WITHOUT changing the aircraft.
-- Added for the Airfoillabs C172 NG Analog; not part of the original G5.
-- The G5 models are placed in the cockpit as instances fixed to the aircraft
-- (X-Plane 12.4.4), and X-Plane puts the live G5 screens on them. The .acf and
-- the aircraft's own objects are never written.
-- Plugins > Garmin G5 shows and hides them and opens the setup window
-- (g5_setup.lua). Everything is kept in panel.ini.
require("XPLMDefs")
require("XPLMScenery")
require("XPLMInstance")
require("XPLMMenus")
require("XPLMDisplay")
require("XPLMUtilities")
require("XPLMProcessing")
require("XPLMDataAccess")

local P = {}
local U, dir, units, anim
local log = function() end
local FT = 0.3048

-- Every G5 in the cockpit is a "place": { id, name, unit, home, pos, on }.
-- pos = centre of the bezel, metres from the aircraft reference point.
-- unit 1 = PFD, 2 = HSI. Extras are copies: same screen, same controls.
local HOME = { { -0.2313, 0.3209, 1.3535 }, { -0.2303, 0.2280, 1.3535 } }
-- clear panel on the right, between the copilot's yoke and the side wall
local EXTRA_HOME = { { 0.3100, 0.1250, 1.3535 }, { 0.4000, 0.1250, 1.3535 } }
-- the breaker plate: beside the aircraft's own breakers, lower left
local CB_HOME = { -0.1680, -0.0020, 1.3296 }
local CB_BOX = { -0.026, 0.026, -0.014, 0.014, 0.0072 }      -- left, right, bottom, top, front
local LIMIT = { { -0.60, 0.60 }, { -0.20, 0.60 }, { 1.05, 1.65 } }
local MAX_EXTRAS = 4
P.UNIT_NAME = { "PFD", "HSI" }

P.on = false            -- all of them shown or not
P.places = {}
P.dirty = false         -- positions changed since panel.ini was written
local dirty_t = 0
local cg = nil
local objs, plate = {}, nil             -- per unit: { obj, bound }; the backing plate
local shown = {}                        -- place -> { inst, inst_plate }
local failed = false                    -- after an error: wait for the next change
local menu, root_item, idx = nil, nil, {}
local requests = {}
local clog, clog_rows, clog_t = nil, 0, 0    -- click_log.csv
local cmds = {}

local function copy(v) return { v[1], v[2], v[3] } end

-- places --------------------------------------------------------------------
local function clamp_pos(p)
    for i = 1, 3 do p[i] = math.max(LIMIT[i][1], math.min(LIMIT[i][2], p[i])) end
end

local function originals()
    return { { id = "pfd", name = "PFD", unit = 1, home = copy(HOME[1]), pos = copy(HOME[1]), on = true },
        { id = "hsi", name = "HSI", unit = 2, home = copy(HOME[2]), pos = copy(HOME[2]), on = true },
        { id = "cb", name = "G5 breakers", unit = 0, box = CB_BOX, home = copy(CB_HOME), pos = copy(CB_HOME), on = true } }
end

function P.extras()
    local n = 0
    for _, p in ipairs(P.places) do if p.extra then n = n + 1 end end
    return n
end

function P.can_add() return P.extras() < MAX_EXTRAS end

local function rename()
    local n = { 0, 0 }
    for _, p in ipairs(P.places) do
        if p.extra then
            n[p.unit] = n[p.unit] + 1
            p.name = P.UNIT_NAME[p.unit] .. " copy " .. n[p.unit]
        end
    end
end

local function add_extra(unit, pos, on)
    local taken = {}
    for _, p in ipairs(P.places) do taken[p.id] = true end
    local k = 1
    while taken["extra" .. k] do k = k + 1 end
    local home = copy(EXTRA_HOME[unit])
    -- a second copy of the same screen: not exactly on top of the first
    for _, p in ipairs(P.places) do
        if p.extra and p.unit == unit then home[2] = home[2] + 0.02 home[3] = home[3] + 0.004 end
    end
    clamp_pos(home)
    local p = { id = "extra" .. k, name = "", unit = unit, extra = true, home = home,
        pos = pos or copy(home), on = on ~= false }
    P.places[#P.places + 1] = p
    rename()
    return p
end

function P.touch()
    P.dirty = true
    dirty_t = XPLMGetElapsedTime()
    failed = false
end

-- move one place, or all of them by the same amount
function P.move(place, d, together)
    local list = together and P.places or { place }
    -- together: stop as a group at the edge, so the spacing stays
    for i = 1, 3 do
        for _, p in ipairs(list) do
            d[i] = math.max(LIMIT[i][1] - p.pos[i], math.min(LIMIT[i][2] - p.pos[i], d[i]))
        end
    end
    for _, p in ipairs(list) do
        for i = 1, 3 do p.pos[i] = p.pos[i] + d[i] end
    end
    P.touch()
end

-- saved state ---------------------------------------------------------------
local function load_state()
    P.places = originals()
    local f = io.open(dir .. "/panel.ini", "r")
    if not f then return end
    local old = { 0, 0, 0 }
    for line in f:lines() do
        line = line:gsub(";.*", "")
        local id, unit, on, x, y, z = line:match("^%s*place%s*=%s*(%w+)%s+(%d)%s+(%d)%s+(%-?[%d%.]+)%s+(%-?[%d%.]+)%s+(%-?[%d%.]+)")
        x, y, z, unit = tonumber(x), tonumber(y), tonumber(z), tonumber(unit)
        if id and x and y and z then
            local pos = { x / 1000, y / 1000, z / 1000 }
            clamp_pos(pos)
            local found = false
            for _, p in ipairs(P.places) do
                if p.id == id and not p.extra then p.pos, p.on, found = pos, on ~= "0", true end
            end
            if not found and (unit == 1 or unit == 2) and P.can_add() then add_extra(unit, pos, on ~= "0") end
        else
            local b1, b2 = line:match("^%s*breakers_out%s*=%s*(%d)%s+(%d)")
            if b1 then P.Breakers.out = { b1 == "1", b2 == "1" } end
            local k, v = line:match("^%s*([%w_]+)%s*=%s*(%-?[%d%.]+)")
            v = tonumber(v)
            if k == "on" and v then P.on = v ~= 0 end
            -- the first version kept one offset for both
            for i, name in ipairs({ "right_mm", "up_mm", "toward_pilot_mm" }) do
                if k == name and v then old[i] = v / 1000 end
            end
        end
    end
    f:close()
    for n = 1, 2 do
        for i = 1, 3 do P.places[n].pos[i] = P.places[n].pos[i] + old[i] end
        clamp_pos(P.places[n].pos)
    end
end

local function save_state()
    P.dirty = false
    local f, err = io.open(dir .. "/panel.ini", "w")
    if not f then log("panel: cannot save panel.ini: " .. tostring(err)) return end
    f:write("; G5s in the 3D panel (written by the plugin; Plugins > Garmin G5)\n")
    f:write("; place = id, screen (1 PFD, 2 HSI), shown, right / up / toward the tail (mm, aircraft reference point)\n")
    f:write(string.format("on = %d\n", P.on and 1 or 0))
    f:write(string.format("breakers_out = %d %d\n", P.Breakers.out[1] and 1 or 0, P.Breakers.out[2] and 1 or 0))
    for _, p in ipairs(P.places) do
        f:write(string.format("place = %s %d %d %.1f %.1f %.1f\n", p.id, p.unit, p.on and 1 or 0,
            p.pos[1] * 1000, p.pos[2] * 1000, p.pos[3] * 1000))
    end
    f:close()
end

-- the .acf is only read: its reference CG, which instances are measured from
local function read_cg(acf)
    local f = io.open(acf, "r")
    if not f then return nil end
    local y, z
    for line in f:lines() do
        y = y or tonumber(line:match("^P acf/_cgY (%S+)"))
        z = z or tonumber(line:match("^P acf/_cgZ (%S+)"))
        if y and z then break end
    end
    f:close()
    return y and z and { 0, y * FT, z * FT } or nil
end

-- a place's bezel centre in the CG frame (instances, click areas, mouse)
function P.base(p)
    return { p.pos[1] - cg[1], p.pos[2] - cg[2], p.pos[3] - cg[3] }
end

-- objects and instances -----------------------------------------------------
local function load_obj(name)
    local o = XPLMLoadObject(U.xp_relative(dir .. "/3D/" .. name))
    if o == nil then error("cannot load 3D/" .. name, 0) end
    return o
end

local function need_objects(unit)
    if not plate then plate = load_obj("G5_plate.obj") end
    if objs[unit] then return end
    local o = { obj = load_obj(unit == 1 and "G5_panel.obj" or "G5_2_panel.obj") }
    objs[unit] = o
    local r = XPLMSetObjectAvionics(o.obj, units[unit].avionic)
    o.bound = (r ~= 0 and r ~= false and r ~= nil)
    if not o.bound then log("panel: X-Plane did not link the screen of unit " .. unit) end
end

local function interior(inst)
    local space = XPLMCoordinateSpace_t and XPLMCoordinateSpace_t.xplm_CoordSpace_AircraftInterior or 1
    XPLMInstanceSetCoordinateSpace(inst, space, 0)
end

local function hide(p)
    local s = shown[p]
    shown[p] = nil
    if not s then return end
    if s.inst then pcall(XPLMDestroyInstance, s.inst) end
    if s.inst_plate then pcall(XPLMDestroyInstance, s.inst_plate) end
end

local function hide_all()
    for p in pairs(shown) do hide(p) end
end

local cb_obj = nil
local function show(p)
    if p.id == "cb" then
        if not cb_obj then cb_obj = load_obj("G5_breakers.obj") end
        local s = {}
        shown[p] = s
        s.inst = XPLMCreateInstance(cb_obj, { "laminar/g5/breaker_out", "laminar/g5_2/breaker_out" })
        if s.inst == nil then error("X-Plane did not create the breakers", 0) end
        interior(s.inst)
        return
    end
    need_objects(p.unit)
    local s, u = {}, units[p.unit]
    shown[p] = s
    s.inst_plate = XPLMCreateInstance(plate, { nil })
    s.inst = XPLMCreateInstance(objs[p.unit].obj, { u.prefix .. "power_button_status",
        u.prefix .. "knob_ring_brightness", u.prefix .. "knob_button_status", u.prefix .. "knob_turn_val" })
    if s.inst == nil or s.inst_plate == nil then error("X-Plane did not create the instance", 0) end
    interior(s.inst_plate)
    interior(s.inst)
    log("panel: " .. p.name .. " in place")
end

local function update_place(p)
    local s, b = shown[p], P.base(p)
    local pos = { x = b[1], y = b[2], z = b[3], pitch = 0, heading = 0, roll = 0 }
    if p.id == "cb" then
        XPLMInstanceSetPosition(s.inst, pos, P.Breakers.anim())
        return
    end
    XPLMInstanceSetPosition(s.inst_plate, pos, { nil })
    XPLMInstanceSetPosition(s.inst, pos, anim(units[p.unit]))
end

-- the click areas of g5_pick.lua: one slot for every G5 shown
local function sync_slots()
    for n = 1, 2 do
        local m = units[n] and units[n].mount
        if m then
            local k = 0
            for _, p in ipairs(P.places) do
                if p.unit == n and shown[p] then
                    k = k + 1
                    local s = m[k] or { n = 0, psi = 0, the = 0, phi = 0, on = true }
                    s.base = P.base(p)
                    m[k] = s
                end
            end
            for i = #m, k + 1, -1 do m[i] = nil end
        end
    end
end

function P.is_shown(p) return shown[p] ~= nil end

-- requests: from the menu and the window, done in the next flight loop --------
function P.request(what, arg, arg2) requests[#requests + 1] = { what, arg, arg2 } end

local function sync_menu()
    if menu and idx.on then
        XPLMCheckMenuItem(menu, idx.on, P.on and XPLMMenuCheck.xplm_Menu_Checked or XPLMMenuCheck.xplm_Menu_Unchecked)
    end
end

local function handle(r)
    local what, p = r[1], r[2]
    if what == "toggle" then
        P.on = not P.on
        sync_menu()
    elseif what == "popup1" or what == "popup2" then
        P.toggle_popup(units[what == "popup1" and 1 or 2])
        return
    elseif what == "breaker" then
        P.Breakers.toggle(p)
        return
    elseif what == "setup" then
        P.Setup.toggle()
        return
    elseif what == "show" then
        p.on = r[3]
    elseif what == "move" then
        P.move(p, r[3][1], r[3][2])
    elseif what == "home" then
        p.pos = copy(p.home)
    elseif what == "home_all" then
        for _, q in ipairs(P.places) do q.pos = copy(q.home) end
    elseif what == "add" and P.can_add() then
        P.Setup.selected = add_extra(p)
        P.on = true
        sync_menu()
    elseif what == "remove" then
        for i, q in ipairs(P.places) do
            if q == p and q.extra then
                hide(q)
                table.remove(P.places, i)
                break
            end
        end
        rename()
    end
    P.touch()
end

-- laminar/g5/places: lets another panel mod (the GI 275) see and swap the G5s. Six
-- rows of four integers, the two G5s and then the copies: screen (1 PFD, 2 HSI, 0 no
-- such row), shown, x and y (mm). Writing 0 / 1 to "shown" hides / shows that G5.
local ROWS = 2 + MAX_EXTRAS
local places_dr = nil

local function row_place(row)
    for _, p in ipairs(P.places) do
        if p.unit > 0 then
            if row == 0 then return p end
            row = row - 1
        end
    end
end

local function places_get(i)
    local p, k = row_place(math.floor(i / 4)), i % 4
    if not p then return 0 end
    if k == 0 then return p.unit end
    if k == 1 then return P.on and p.on and cg and not failed and 1 or 0 end
    return math.floor(p.pos[k - 1] * 1000 + 0.5)
end

local function places_set(i, v)
    local p = i % 4 == 1 and row_place(math.floor(i / 4))
    if not p or (v ~= 0) == (P.on and p.on) then return end
    if v ~= 0 then
        if not P.on then        -- off as a group: only this one comes on
            for _, q in ipairs(P.places) do if q.unit > 0 then q.on = false end end
            P.on = true
        end
        p.on, p.away = true, nil
    else
        p.on, p.away = false, true
        local left = false
        for _, q in ipairs(P.places) do left = left or q.unit > 0 and q.on end
        if not left then        -- the last one: off as a group, so the menu brings them back
            P.on = false
            for _, q in ipairs(P.places) do if q.away then q.on, q.away = true, nil end end
        end
    end
    sync_menu()
    P.touch()
end

local function build_menu()
    local plugins = XPLMFindPluginsMenu()
    root_item = XPLMAppendMenuItem(plugins, "Garmin G5", nil, 0)
    menu = XPLMCreateMenu("Garmin G5", plugins, root_item, function(_, item) P.request(item) end, nil)
    idx.on = XPLMAppendMenuItem(menu, "Show G5s in panel", "toggle", 0)
    XPLMAppendMenuItem(menu, "Setup window (move, add)...", "setup", 0)
    XPLMAppendMenuSeparator(menu)
    XPLMAppendMenuItem(menu, "PFD pop-up window", "popup1", 0)
    XPLMAppendMenuItem(menu, "HSI pop-up window", "popup2", 0)
    sync_menu()
end

-- click log: a row every 2 s while the G5s are in the panel, and one per click
local function click_row(u, what)
    if not clog or clog_rows >= 2000 then return end
    local s = u.Pick.trace()
    if not s then return end
    clog_rows = clog_rows + 1
    clog:write(string.format("%.1f,%d,%s,%s\n", XPLMGetElapsedTime(), u.n, what, s))
    clog:flush()
end

-- autopilot heading ----------------------------------------------------------
-- The aircraft's autopilot steers by the old vacuum heading gyro, which X-Plane
-- starts at a random heading and lets drift. With a G5 over it the pilot can no
-- longer see or set it, and HDG mode flies a wrong heading. A real G5 feeds its
-- own heading to the autopilot, so while one is shown and has a magnetic
-- heading, the gyro is kept in step (X-Plane's own command for that).
local gyro = { t = 0, tries = 0 }

local function g5_heading_ok()
    for p in pairs(shown) do
        local u = units[p.unit]
        local st = u and u.st
        if st and (st.mode == u.Sys.PFD or st.mode == u.Sys.HSI) and not st.aligning
            and st.valid and st.valid.mag then return true end
    end
    return false
end

-- laminar/g5/sync_active: 1 while the G5 keeps the gyro aligned, so no other mod does
local sync_dr = nil
local function sync_active()
    return P.sync_heading and gyro.cmd and gyro.vac and gyro.mag and g5_heading_ok() and 1 or 0
end

local function sync_gyro()
    if not P.sync_heading or not (gyro.cmd and gyro.vac and gyro.mag) then return end
    local now = XPLMGetElapsedTime()
    if now - gyro.t < 0.5 or not g5_heading_ok() then return end
    gyro.t = now
    local err = (XPLMGetDataf(gyro.vac) - XPLMGetDataf(gyro.mag) + 540) % 360 - 180
    if math.abs(err) < 0.5 then gyro.tries = 0 return end
    if gyro.tries == 0 and math.abs(err) > 3 then
        log(string.format("panel: heading gyro was %.0f deg off, set to the G5's heading", err))
    end
    gyro.tries = gyro.tries + 1
    -- a stopped gyro (no vacuum) may not follow: keep trying, but slowly
    if gyro.tries <= 20 or gyro.tries % 20 == 0 then XPLMCommandOnce(gyro.cmd) end
end

-- public --------------------------------------------------------------------
-- anim_fn(u) -> { power button, ring glow, knob push, knob turn }
function P.init(util, script_dir, unit_list, anim_fn, popup_fn, setup, breakers)
    U, dir, units, anim, P.toggle_popup, P.Setup = util, script_dir, unit_list, anim_fn, popup_fn, setup
    log = U.log
    P.Breakers = breakers
    load_state()
    for _, p in ipairs(P.places) do if p.id == "cb" then breakers.place = p end end
    setup.init(util, P, unit_list)
    for n = 1, 2 do if units[n] then units[n].mount = { panel = true } end end
end

function P.enable(acf)
    cg = read_cg(acf)
    if not cg then log("panel: no reference CG in " .. acf .. ", the panel view stays off") end
    if not (XPLMSetObjectAvionics and XPLMInstanceSetCoordinateSpace and XPLMCreateInstance) then
        log("panel: this xLua / X-Plane has no cockpit instances (12.4.4 and xLua 2.0 are needed)")
        cg = nil
    end
    failed = false
    P.Breakers.enable()     -- before any object that uses its datarefs
    sync_dr = U.reg_int("laminar/g5/sync_active", sync_active)
    places_dr = U.reg_int_array("laminar/g5/places", ROWS * 4, places_get, places_set)
    gyro.cmd = XPLMFindCommand("sim/instruments/DG_sync_mag")
    gyro.vac = XPLMFindDataRef("sim/cockpit2/gauges/indicators/heading_vacuum_deg_mag_pilot")
    gyro.mag = XPLMFindDataRef("sim/cockpit2/gauges/indicators/heading_AHARS_deg_mag_pilot")
    gyro.tries = 0
    if not (gyro.cmd and gyro.vac and gyro.mag) then log("panel: no heading gyro to keep in step") end
    clog = io.open(dir .. "/click_log.csv", "w")
    clog_rows, clog_t = 0, 0
    if clog then clog:write("seconds,unit,event," .. units[1].Pick.TRACE .. "\n") end
    for _, u in ipairs(units) do u.Pick.on_pick = function(what) pcall(click_row, u, what) end end
    for _, c in ipairs({ { "laminar/g5/panel_toggle", "show / hide the G5s in the panel", "toggle" },
        { "laminar/g5/panel_setup", "open the G5 setup window", "setup" } }) do
        local ref = XPLMCreateCommand(c[1], c[2])
        cmds[#cmds + 1] = { ref, U.reg_cmd(ref, function(_, phase) if phase == 0 then P.request(c[3]) end end) }
    end
    build_menu()
end

local function apply()
    local want = P.on and cg ~= nil and not failed
    for p in pairs(shown) do if not (want and p.on) then hide(p) end end
    if want then
        for _, p in ipairs(P.places) do
            if p.on and (p.id == "cb" or units[p.unit] and units[p.unit].avionic) then
                if not shown[p] then show(p) end
                update_place(p)
            end
        end
    end
    sync_slots()
end

function P.update()
    while #requests > 0 do handle(table.remove(requests, 1)) end
    local ok, err = pcall(apply)
    if not ok then
        log("panel: ERROR: " .. tostring(err))
        failed = true
        hide_all()
        sync_slots()
    end
    if cg then
        P.Setup.update()
        P.Breakers.update(P.Setup.drag_mode)
    end
    local t = XPLMGetElapsedTime()
    -- not in the middle of a drag; a moment after the last change
    if P.dirty and not P.Setup.dragging() and t - dirty_t >= 0.5 then save_state() end
    pcall(sync_gyro)
    if P.on and t - clog_t >= 2 then
        clog_t = t
        for _, u in ipairs(units) do pcall(click_row, u, "-") end
    end
end

-- before the G5 devices are destroyed
function P.disable()
    for _, r in ipairs(requests) do pcall(handle, r) end
    requests = {}
    if P.dirty then save_state() end
    P.Setup.disable()
    if clog then clog:close() clog = nil end
    hide_all()
    for n, o in pairs(objs) do
        if o.bound then pcall(XPLMClearObjectAvionics, o.obj, units[n].avionic) end
        pcall(XPLMUnloadObject, o.obj)
    end
    objs = {}
    if plate then pcall(XPLMUnloadObject, plate) plate = nil end
    if cb_obj then pcall(XPLMUnloadObject, cb_obj) cb_obj = nil end
    P.Breakers.disable()
    if sync_dr then pcall(U.unreg_dataref, sync_dr) sync_dr = nil end
    if places_dr then pcall(U.unreg_dataref, places_dr) places_dr = nil end
    for _, c in ipairs(cmds) do pcall(U.unreg_cmd, c[1], c[2]) end
    cmds = {}
    if menu then pcall(XPLMDestroyMenu, menu) menu = nil end
    if root_item then pcall(XPLMRemoveMenuItem, XPLMFindPluginsMenu(), root_item) root_item = nil end
end

return P
