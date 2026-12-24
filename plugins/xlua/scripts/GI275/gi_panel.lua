-- gi_panel.lua: shows the GI 275s in the cockpit without changing the aircraft.
-- Adapted from g5_panel.lua. The .acf is only read. State is kept in panel.ini.
local P = { dirty = false, settings = {} }     -- settings: options kept between flights
local U, dir, units, anim, Layout, Setup, Breakers
local log = function() end
local FT = 0.3048
local cg, failed, dirty_t = nil, false, 0
local shown, objs, requests = {}, {}, {}
local glass, glass_objs = {}, {}       -- the screens: models of their own, moved with their unit
local menu, root_item, idx, menu_key = nil, nil, {}, nil
local LIMIT = { { -0.60, 0.60 }, { -0.20, 0.60 }, { 1.05, 1.65 } }
-- the breaker plate is moved like a unit
P.plate = { key = "cb", name = "Breaker plate", home = { -0.1170, 0.0120, 1.3296 }, box = { -0.014, 0.014, -0.035, 0.035, 0.0072 } }
P.custom = nil          -- the pilot's own arrangement while a named layout is on

function P.init(util, folder, unit_list, anim_fn, layout, setup, breakers)
    U, dir, units, anim, log = util, folder, unit_list, anim_fn, util.log
    Layout, Setup, Breakers = layout, setup, breakers
    P.plate.pos, P.custom, menu_key = { unpack(P.plate.home) }, nil, nil
end

local function touch()
    P.dirty, dirty_t, failed = true, XPLMGetElapsedTime(), false
end
P.changed = touch

function P.square() return P.settings.square == 1 end
function P.can_show() return cg ~= nil and not failed end
function P.dragging(u) return Setup.dragging(u) end

local function place(key)
    for _, u in ipairs(units) do if u.key == key then return u end end
    return key == "cb" and P.plate or nil
end

function P.move(p, dx, dy, dz)
    for i, d in ipairs({ dx, dy, dz }) do p.pos[i] = U.clamp(p.pos[i] + d, LIMIT[i][1], LIMIT[i][2]) end
    touch()
end

function P.set(key, value)
    if P.settings[key] ~= value then
        P.settings[key], P.dirty, dirty_t = value, true, XPLMGetElapsedTime()
    end
end

local function load_state()
    local f = io.open(dir .. "/panel.ini", "r")
    if not f then return end
    for line in f:lines() do
        local sk, sv = line:match("^%s*set%s*=%s*([%w_]+)%s+(%-?[%d%.]+)%s*$")
        if sk then P.settings[sk] = tonumber(sv) end
        local key, on, x, y, z, out, batt = line:match(
            "^%s*unit%s*=%s*(%w+)%s+(%d)%s+(%-?[%d%.]+)%s+(%-?[%d%.]+)%s+(%-?[%d%.]+)%s+(%d)%s+([%d%.]+)")
        local what, k, a, b, c = line:match("^%s*(%w+)%s*=%s*(%w+)%s+(%-?[%d%.]+)%s+(%-?[%d%.]+)%s*(%-?[%d%.]*)")
        a, b, c = tonumber(a), tonumber(b), tonumber(c)
        if what == "plate" and c then P.plate.pos = { a / 1000, b / 1000, c / 1000 }
        elseif what == "custom" then
            P.custom = P.custom or { gi = {}, g5 = {} }
            if k == "g5" then P.custom.g5 = { [0] = a == 1, b == 1 }
            elseif c then P.custom.gi[k] = { a / 1000, b / 1000, c / 1000 } end
        elseif what == "hid" and place(k) then place(k).hid[a] = b end
        for _, u in ipairs(units) do
            if key == u.key then
                u.on, u.breaker_out, u.st.batt = on == "1", out == "1", U.clamp(tonumber(batt) or 100, 0, 100)
                u.pos = { tonumber(x) / 1000, tonumber(y) / 1000, tonumber(z) / 1000 }
            end
        end
    end
    f:close()
    -- before version 0.7 the units sat further out: their old places are the new homes
    -- in 0.7 the HSI sat 6 mm further out than the ADI; wherever it was moved, bring it level
    local was = P.settings.places
    if was ~= 3 then
        local hsi = place("hsi")
        for _, u in ipairs(units) do if was ~= 2 then u.pos[3] = u.home[3] end end
        for _, p in ipairs({ hsi.pos, P.custom and P.custom.gi.hsi }) do
            if math.abs(p[3] - 1.351) < 0.0006 then p[3] = hsi.home[3] end
        end
        P.settings.places = 3
        touch()
    end
end

local function save_state()
    P.dirty = false
    local f, err = io.open(dir .. "/panel.ini", "w")
    if not f then log("panel: cannot save panel.ini: " .. tostring(err)) return end
    f:write("; written by the plugin (Plugins > Garmin GI 275)\n",
        "; unit = name, shown, right / up / toward the tail (mm, aircraft reference point), breaker pulled, battery %\n")
    for _, u in ipairs(units) do
        f:write(string.format("unit = %s %d %.1f %.1f %.1f %d %.1f\n", u.key, u.on and 1 or 0,
            u.pos[1] * 1000, u.pos[2] * 1000, u.pos[3] * 1000, u.breaker_out and 1 or 0, u.st.batt))
    end
    f:write("; the breaker plate; the G5s a unit covers (row, screen); your own layout\n")
    f:write(string.format("plate = cb %.1f %.1f %.1f\n", P.plate.pos[1] * 1000, P.plate.pos[2] * 1000, P.plate.pos[3] * 1000))
    for _, u in ipairs(units) do
        for row, screen in pairs(u.hid) do f:write(string.format("hid = %s %d %d\n", u.key, row, screen)) end
    end
    if P.custom then
        for k, p in pairs(P.custom.gi) do f:write(string.format("custom = %s %.1f %.1f %.1f\n", k, p[1] * 1000, p[2] * 1000, p[3] * 1000)) end
        f:write(string.format("custom = g5 %d %d\n", P.custom.g5[0] and 1 or 0, P.custom.g5[1] and 1 or 0))
    end
    local keys = {}
    for k in pairs(P.settings) do keys[#keys + 1] = k end
    table.sort(keys)
    if #keys > 0 then f:write("; options and counters\n") end
    for _, k in ipairs(keys) do f:write(string.format("set = %s %.4f\n", k, P.settings[k])) end
    f:close()
end

-- instances are measured from the reference CG in the .acf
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

-- the square version sits on the panel instead of in it, so further out
function P.base(u) return { u.pos[1] - cg[1], u.pos[2] - cg[2], u.pos[3] - cg[3] + (P.square() and u.square_dz or 0) } end
function P.is_shown(u) return shown[u] ~= nil end

local function hide(u)
    local inst, screen = shown[u], glass[u]
    shown[u], glass[u] = nil, nil
    if inst then pcall(XPLMDestroyInstance, inst) end
    if screen then pcall(XPLMDestroyInstance, screen) end
end

local function load_obj(file)
    local o = XPLMLoadObject(U.xp_relative(dir .. "/3D/" .. file))
    if o == nil then error("cannot load 3D/" .. file, 0) end
    return o
end

local function unload(u)
    hide(u)
    local o, s = objs[u], glass_objs[u]
    objs[u], glass_objs[u] = nil, nil
    if o then pcall(XPLMUnloadObject, o) end
    if s then
        if u.device then pcall(XPLMClearObjectAvionics, s, u.device) end
        pcall(XPLMUnloadObject, s)
    end
end

local function show_plate()
    local p = P.plate
    if not objs[p] then objs[p] = load_obj("GI275_breakers.obj") end
    local inst = XPLMCreateInstance(objs[p], { "gi275/adi/breaker_out", "gi275/hsi/breaker_out", "gi275/eis/breaker_out" })
    if inst == nil then error("X-Plane did not create the breakers", 0) end
    shown[p] = inst
    XPLMInstanceSetCoordinateSpace(inst, XPLMCoordinateSpace_t and XPLMCoordinateSpace_t.xplm_CoordSpace_AircraftInterior or 1, 0)
end

local function show(u)
    if not objs[u] then
        objs[u] = load_obj("GI275_" .. u.key .. (P.square() and "_square" or "") .. ".obj")
    end
    -- the glass is a model of its own, black under the display: paint there would shine through
    if not glass_objs[u] then
        local o = load_obj("GI275_screen_" .. u.key .. ".obj")
        glass_objs[u] = o
        local r = XPLMSetObjectAvionics(o, u.device)
        if r == nil or r == 0 or r == false then log("panel: X-Plane did not link the screen of " .. u.name) end
    end
    local pre = "gi275/" .. u.key .. "/"
    local inst = XPLMCreateInstance(objs[u], { pre .. "knob_large_turn", pre .. "knob_small_turn", pre .. "knob_push" })
    if inst == nil then error("X-Plane did not create " .. u.name, 0) end
    shown[u] = inst
    local screen = XPLMCreateInstance(glass_objs[u], { pre .. "knob_push" })
    if screen == nil then hide(u) error("X-Plane did not create the screen of " .. u.name, 0) end
    glass[u] = screen
    for _, i in ipairs({ inst, screen }) do
        XPLMInstanceSetCoordinateSpace(i, XPLMCoordinateSpace_t and XPLMCoordinateSpace_t.xplm_CoordSpace_AircraftInterior or 1, 0)
    end
    u.dirty = true
    log("panel: " .. u.name .. " in place")
end

-- requests from the menu and commands, done in the next flight loop
function P.request(what, arg) requests[#requests + 1] = { what, arg } end

local function build_menu()
    XPLMClearAllMenuItems(menu)
    idx = {}
    XPLMAppendMenuItem(menu, "Setup...", "setup", 0)
    XPLMAppendMenuSeparator(menu)
    for _, l in ipairs(Layout.LIST) do
        if Layout.rows or not Layout.needs_g5(l) then idx[l] = XPLMAppendMenuItem(menu, l.name, "layout " .. l.id, 0) end
    end
    idx.custom = XPLMAppendMenuItem(menu, "Custom", "layout custom", 0)
    XPLMAppendMenuItem(menu, "Hide all GI 275s", "none", 0)
    XPLMAppendMenuSeparator(menu)
    for _, u in ipairs(units) do idx[u] = XPLMAppendMenuItem(menu, "Show " .. u.name, "show " .. u.key, 0) end
    XPLMAppendMenuSeparator(menu)
    idx.square = XPLMAppendMenuItem(menu, "Square frame in front of the panel", "square", 0)
    XPLMAppendMenuSeparator(menu)
    for _, u in ipairs(units) do XPLMAppendMenuItem(menu, u.name .. " breaker in / out", "breaker " .. u.key, 0) end
end

-- the menu follows whatever changed the units: this menu, the setup window or the G5's
local function sync_menu()
    if not menu then return end
    local now, any = Layout.current(), false
    for _, u in ipairs(units) do any = any or u.on end
    local key = (Layout.rows and "g" or "-") .. (now and now.id or any and "custom" or "") .. (P.square() and "s" or "")
    for _, u in ipairs(units) do key = key .. (u.on and 1 or 0) end
    if key == menu_key then return end
    if not menu_key or menu_key:sub(1, 1) ~= key:sub(1, 1) then build_menu() end
    menu_key = key
    local function check(i, on)
        if i then XPLMCheckMenuItem(menu, i, on and XPLMMenuCheck.xplm_Menu_Checked or XPLMMenuCheck.xplm_Menu_Unchecked) end
    end
    for _, l in ipairs(Layout.LIST) do check(idx[l], l == now) end
    check(idx.custom, now == nil and any)
    check(idx.square, P.square())
    for _, u in ipairs(units) do check(idx[u], u.on) end
end

local function handle(r)
    local what, u = r[1], place(r[2])
    if what == "setup" then Setup.toggle() return
    elseif what == "layout" then
        -- no arrangement of the pilot's own yet: the window is the place to make one
        if not Layout.pick(r[2]) and r[2] == "custom" then Setup.open() end
    elseif what == "none" then
        for _, v in ipairs(units) do Layout.show(v, false) end
    elseif what == "square" then
        P.settings.square = P.square() and 0 or 1
        for _, v in ipairs(units) do unload(v) end
    elseif what == "home" and u then
        u.pos = { unpack(u.home) }
        if u ~= P.plate then Layout.moved(u) end
    elseif what == "moved" and u then
        if u ~= P.plate then Layout.moved(u) end
    elseif what == "show" and u then Layout.show(u, not u.on)
    elseif what == "breaker" and u then
        u.breaker_out = not u.breaker_out
        log(u.name .. " breaker " .. (u.breaker_out and "pulled" or "pushed in"))
    end
    touch()
end

function P.enable(acf)
    load_state()
    cg, failed = read_cg(acf), false
    if not cg then log("panel: no reference CG in " .. acf .. ", the units stay off") end
    if not (XPLMSetObjectAvionics and XPLMInstanceSetCoordinateSpace and XPLMCreateInstance) then
        log("panel: X-Plane 12.4.4 and xLua 2.0 are needed for the cockpit view")
        cg = nil
    end
    local plugins = XPLMFindPluginsMenu()
    root_item = XPLMAppendMenuItem(plugins, "Garmin GI 275", nil, 0)
    menu = XPLMCreateMenu("Garmin GI 275", plugins, root_item, function(_, item)
        local what, key = tostring(item):match("^(%w+)%s*(%w*)$")
        P.request(what, key)
    end, nil)
    sync_menu()
end

local function apply()
    local any = false
    for _, u in ipairs(units) do
        if u.on and cg and not failed then
            any = true
            if not shown[u] then show(u) end
            local b = P.base(u)
            local a1, a2, a3 = anim(u)
            local at = { x = b[1], y = b[2], z = b[3], pitch = 0, heading = 0, roll = 0 }
            XPLMInstanceSetPosition(shown[u], at, { a1, a2, a3 })
            XPLMInstanceSetPosition(glass[u], at, { a3 })
        elseif shown[u] then hide(u) end
    end
    if any then
        if not shown[P.plate] then show_plate() end
        local b = P.base(P.plate)
        XPLMInstanceSetPosition(shown[P.plate], { x = b[1], y = b[2], z = b[3], pitch = 0, heading = 0, roll = 0 }, Breakers.anim())
    elseif shown[P.plate] then hide(P.plate) end
end

function P.update(dt)
    local ok, err = pcall(function()
        Layout.update(dt)
        while #requests > 0 do handle(table.remove(requests, 1)) end
        sync_menu()
    end)
    if not ok then log("panel: ERROR: " .. tostring(err)) end
    ok, err = pcall(apply)
    if not ok then
        log("panel: ERROR: " .. tostring(err))
        failed = true
        for _, u in ipairs(units) do hide(u) end
        hide(P.plate)
    end
    if P.dirty and not Setup.dragging(P.plate) and XPLMGetElapsedTime() - dirty_t >= 0.5 then save_state() end
end

-- before the devices are destroyed
function P.disable()
    for _, r in ipairs(requests) do pcall(handle, r) end
    requests = {}
    pcall(save_state)
    for _, u in ipairs(units) do unload(u) end
    unload(P.plate)
    if menu then pcall(XPLMDestroyMenu, menu) menu = nil end
    if root_item then pcall(XPLMRemoveMenuItem, XPLMFindPluginsMenu(), root_item) root_item = nil end
end

return P
