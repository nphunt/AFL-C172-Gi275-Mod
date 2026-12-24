-- gi_menu.lua: half-screen menu, keypad, slider, page bar and dialogs.
-- Layout from the GI 275 Pilot's Guide p. 5-12, drawn with our own shapes.
local M = {}
local U, Sys, G
local TOP = 212                                     -- upper edge of the half-screen menu
local ROW = { x = 124, w = 94, step = 99, y0 = 62, y1 = 152 }   -- three buttons beside Back

function M.init(util, sys, gfx) U, Sys, G = util, sys, gfx end

function M.is_open(u) return u.menu ~= nil end
function M.kind(u) return u.menu and u.menu[#u.menu].kind end
function M.close(u) u.menu, u.dirty = nil, true end
local function top(u) return u.menu[#u.menu] end

local function push_level(u, lv)
    lv.sel, lv.scroll = lv.sel or 1, 0
    u.menu[#u.menu + 1] = lv
    u.dirty = true
end

function M.back(u)
    if #u.menu > 1 then u.menu[#u.menu] = nil u.dirty = true else M.close(u) end
end

-- keypad: digits are kept as a string without the decimal point
function M.keypad(u, f)
    u.menu = u.menu or {}
    local v = U.round(f.get() * 10 ^ f.dec)
    if f.wrap and v == 0 then v = 360 end
    push_level(u, { kind = "keypad", title = f.label, field = f, fresh = true, cur = 1,
        buf = string.format("%0" .. f.digits .. "d", v):sub(-f.digits) })
end

function M.type(lv, d)
    local n = #lv.buf
    if lv.fresh then lv.buf = string.rep("0", n) end
    lv.fresh, lv.err = false, nil
    if d == "<" then lv.buf = "0" .. lv.buf:sub(1, n - 1) else lv.buf = lv.buf:sub(2) .. d end
end

local function enter(u, lv)
    local f = lv.field
    local v = tonumber(lv.buf) / 10 ^ f.dec
    if v < f.min - 1e-9 or v > f.max + 1e-9 then
        lv.err = string.format("%." .. f.dec .. "f to %." .. f.dec .. "f", f.min, f.max)
        return
    end
    f.set(v)
    M.back(u)
end

-- the menu tree ------------------------------------------------------------------
local function backlight(u)
    push_level(u, { kind = "slider", title = "Backlight",
        get = function() return u.st.level end,
        set = function(v) u.st.auto, u.st.level = false, U.clamp(v, 0.05, 1) end,
        auto = function() return u.st.auto end,
        toggle = function() u.st.auto = not u.st.auto end })
end

local function battery_lines(u)
    local st = u.st
    if not u.battery then return { "No backup battery" } end
    if u.fault.battery then return { "Battery fault", "No backup power" } end
    return { string.format("Remaining charge  %.0f%%", st.batt),
        string.format("Backup time  %.0f min", Sys.minutes(u)),
        st.on_battery and "Running on battery" or st.batt >= 100 and "Fully charged" or st.ext and "Charging" or "Idle" }
end

local function messages(u)
    u.st.msg_new = false
    push_level(u, { kind = "info", title = "Messages", lines = function()
        local t = {}
        for _, k in ipairs({ "ext", "low", "ahrs", "airdata", "mag", "battery" }) do t[#t + 1] = u.st.msgs[k] end
        if #t == 0 then t[1] = "No messages" end
        return t
    end })
end

local function system(u)
    local items = {}
    -- the guide shows Power Off on units with a battery; the others follow the aircraft
    if u.battery then items[1] = { "Power Off", function() Sys.power_off(u) end } end
    items[#items + 1] = { "Battery", function()
        push_level(u, { kind = "info", title = "Battery", lines = function() return battery_lines(u) end }) end }
    items[#items + 1] = { "Info", function()
        push_level(u, { kind = "info", title = "Info", lines = function()
            return { "GI 275 " .. u.name .. " for X-Plane", "Version " .. M.VERSION, "Not for real flight" } end }) end }
    push_level(u, { kind = "row", title = "System", items = items })
end

-- a row of items one level deeper
function M.sub(u, title, items) push_level(u, { kind = "row", title = title, items = items }) end

function M.open(u)
    u.menu = {}
    u.inp.bar_t = 0
    local items = {}
    for _, f in ipairs(u.fields) do
        if not f.no_keypad and not (f.locked and f.locked()) then
            items[#items + 1] = { f.label, function() M.keypad(u, f) end, function() return f.text() end }
        end
    end
    if u.options then
        items[#items + 1] = { "Options", function()
            push_level(u, { kind = "row", title = u.pages[u.page] .. " Options", items = u.options(u) })
        end }
    end
    items[#items + 1] = { "Messages", function() messages(u) end }
    items[#items + 1] = { "Backlight", function() backlight(u) end }
    items[#items + 1] = { "System", function() system(u) end }
    push_level(u, { kind = "row", title = "Menu", items = items })
end

-- knobs --------------------------------------------------------------------------
local function keep_visible(lv) lv.scroll = U.clamp(lv.scroll, lv.sel - 3, lv.sel - 1) end

function M.scroll(u, n)
    local lv = top(u)
    if lv.kind ~= "row" then return false end
    local was = lv.scroll
    lv.scroll = U.clamp(lv.scroll + n, 0, math.max(0, #lv.items - 3))
    lv.sel = U.clamp(lv.sel, lv.scroll + 1, lv.scroll + 3)
    u.dirty = true
    return lv.scroll ~= was
end

function M.knob(u, which, n)
    local lv = top(u)
    if lv.kind == "row" then
        lv.sel = U.clamp(lv.sel + n, 1, #lv.items)
        keep_visible(lv)
    elseif lv.kind == "slider" then
        lv.set(lv.get() + n * 0.05)
    elseif lv.kind == "keypad" then
        if which == "large" then lv.cur = U.clamp(lv.cur + n, 1, #lv.buf)
        else
            local d = (tonumber(lv.buf:sub(lv.cur, lv.cur)) + n) % 10
            lv.buf = lv.buf:sub(1, lv.cur - 1) .. d .. lv.buf:sub(lv.cur + 1)
            lv.err = nil
        end
        lv.fresh = false
    end
end

function M.push(u)
    local lv = top(u)
    if lv.kind == "row" then lv.items[lv.sel][2]()
    elseif lv.kind == "keypad" then enter(u, lv)
    elseif lv.kind == "slider" then lv.toggle()
    else M.back(u) end
end

-- drawing: every function adds its touch areas to z ---------------------------------
local function button(u, z, id, x0, y0, x1, y1, label, fn, o)
    o = o or {}
    local C = G.C
    G.box(x0, y0, x1, y1, u.pressed == id and C.pressed or C.button, o.active and C.cyan or C.edge, o.active and 3 or 1.5)
    G.shine(x0, y0, x1, y1)
    local cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    if o.value then
        G.text(label, cx, cy + 14, o.size or 18, C.white)
        G.text(o.value, cx, cy - 14, o.size or 18, C.cyan)
    elseif label then
        G.text(label, cx, cy, o.size or 20, C.white)
    end
    z[#z + 1] = { id = id, x0 = x0, y0 = y0, x1 = x1, y1 = y1, tap = fn, hold = o.hold }
end
M.button = button

-- a value the pilot can set: touch selects it for the small knob, a second touch opens
-- the keypad, touch and hold syncs. o: label, fill, ink, hide, locked
function M.data_field(u, z, f, x0, y0, x1, y1, text, o)
    o = o or {}
    local C = G.C
    local active = u.field == f
    G.box(x0, y0, x1, y1, u.pressed == f.key and C.pressed or o.fill or C.panel, active and C.cyan or C.edge, active and 3 or 1.5)
    G.shine(x0, y0, x1, y1)
    local cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    local ink = o.ink or C.cyan
    if o.label then
        G.text(o.label, cx, cy + 14, 18, C.white)
        cy = cy - 11
    end
    if not o.hide then G.text(text, cx, cy, o.size or 21, ink) end
    z[#z + 1] = { id = f.key, x0 = x0, y0 = y0, x1 = x1, y1 = y1, tap = function()
        if u.field == f and not (f.locked and f.locked()) and not f.no_keypad then M.keypad(u, f) else u.field = f end
    end, hold = f.sync and function()
        u.field = f
        f.set(f.sync())
    end }
end

local function back_button(u, z, x0, y0, x1, y1)
    local C = G.C
    button(u, z, "back", x0, y0, x1, y1, nil, function() M.back(u) end, { hold = function() M.close(u) end })
    local cx, cy = (x0 + x1) / 2, (y0 + y1) / 2 + 12
    G.poly(C.cyan, { cx - 20, cy, cx - 4, cy + 13, cx - 4, cy - 13 })
    G.rect(cx - 5, cy - 4, cx + 18, cy + 4, C.cyan)
    G.text("Back", cx, cy - 28, 17, C.white)
end

local function arrow(u, z, id, cx, cy, dir, fn, on)
    button(u, z, id, cx - 38, cy - 20, cx + 38, cy + 20, nil, fn)
    G.poly(on and G.C.cyan or G.C.dkgrey, { cx + dir * 14, cy, cx - dir * 9, cy + 13, cx - dir * 9, cy - 13 })
end

local function half_panel(u, z, title)
    -- touching the page above closes the menu
    z[#z + 1] = { id = "off", x0 = 0, y0 = TOP + 10, x1 = G.W, y1 = G.H, tap = function() M.close(u) end }
    G.rect(0, 0, G.W, TOP, G.C.panel)
    G.line(0, TOP, G.W, TOP, G.C.cyan, 2)
    G.text(title, G.CX, 184, 24, G.C.white)
    back_button(u, z, 44, ROW.y0, 116, ROW.y1)
end

local draw = {}

function draw.row(u, z, lv)
    half_panel(u, z, lv.title)
    for k = 1, 3 do
        local i = lv.scroll + k
        local it = lv.items[i]
        if it then
            local x = ROW.x + (k - 1) * ROW.step
            button(u, z, "item" .. i, x, ROW.y0, x + ROW.w, ROW.y1, it[1], function() lv.sel = i it[2]() end,
                { active = i == lv.sel, value = it[3] and it[3](), size = 17 })
        end
    end
    if #lv.items > 3 then
        arrow(u, z, "left", 176, 30, -1, function() M.scroll(u, -1) end, lv.scroll > 0)
        arrow(u, z, "right", 304, 30, 1, function() M.scroll(u, 1) end, lv.scroll < #lv.items - 3)
        G.text(lv.sel .. "/" .. #lv.items, 240, 30, 16, G.C.grey)
    end
end

function draw.info(u, z, lv)
    half_panel(u, z, lv.title)
    for i, s in ipairs(lv.lines()) do G.text(s, 132, 168 - i * 28, 19, G.C.white, G.JL, G.regular) end
end

function draw.slider(u, z, lv)
    half_panel(u, z, lv.title)
    local x0, x1, y0, y1 = 132, 412, 100, 152
    local v = lv.get()
    local xv = x0 + (x1 - x0) * v
    G.rect(x0, y0, x1, y1, G.C.dkgrey)
    G.rect(x0, y0, xv, y1, G.C.cyan)
    G.rect(xv - 3, y0 - 5, xv + 3, y1 + 5, G.C.white)
    z[#z + 1] = { id = "slider", x0 = x0, y0 = y0, x1 = x1, y1 = y1,
        drag = function(x) lv.set((x - x0) / (x1 - x0)) end }
    G.text(string.format("%.0f%%", v * 100), 390, 184, 20, G.C.cyan)
    button(u, z, "auto", 192, 34, 320, 84, "Auto", lv.toggle, { active = lv.auto() })
    G.rect(226, 40, 286, 46, lv.auto() and G.C.green or G.C.dkgrey)
end

function draw.keypad(u, z, lv)
    local C, f = G.C, lv.field
    G.clear(C.panel)
    G.text(lv.err or f.label, 240, 406, 22, lv.err and C.yellow or C.white)
    -- the entered value, one cell per digit
    local n, w = #lv.buf, 30
    local x = 206 - (n * w + (f.dec > 0 and 10 or 0)) / 2
    G.box(x - 8, 340, x + n * w + (f.dec > 0 and 10 or 0) + 8, 386, C.black, C.cyan, 2)
    for i = 1, n do
        if f.dec > 0 and i == n - f.dec + 1 then G.text(".", x + 4, 363, 32, C.cyan) x = x + 10 end
        if i == lv.cur and not lv.fresh then G.rect(x + 3, 344, x + w - 3, 347, C.white) end
        G.text(lv.buf:sub(i, i), x + w / 2, 363, 32, C.cyan)
        x = x + w
    end
    button(u, z, "bksp", 304, 340, 374, 386, "BKSP", function() M.type(lv, "<") end, { size = 17 })
    for d = 1, 9 do
        local cx, cy = 156 + (d - 1) % 3 * 84, 298 - math.floor((d - 1) / 3) * 74
        button(u, z, "k" .. d, cx - 39, cy - 34, cx + 39, cy + 34, tostring(d), function() M.type(lv, tostring(d)) end, { size = 34 })
    end
    button(u, z, "k0", 201, 42, 279, 110, "0", function() M.type(lv, "0") end, { size = 34 })
    back_button(u, z, 32, 176, 108, 264)
    button(u, z, "enter", 372, 176, 448, 264, "Enter", function() enter(u, lv) end, { size = 20, active = true })
end

function M.draw(u, z)
    local lv = top(u)
    draw[lv.kind](u, z, lv)
end

-- page name and position dots, shown for a moment after the large knob turns
function M.page_bar(u)
    local C = G.C
    G.box(120, 366, 360, 422, C.panel, C.edge, 1.5)
    G.text(u.pages[u.page], 240, 402, 24, C.white)
    for i = 1, #u.pages do
        G.disc(240 + (i - (#u.pages + 1) / 2) * 20, 378, i == u.page and 6 or 3.5, i == u.page and C.cyan or C.grey)
    end
end

function M.power_dialog(u, z)
    local C = G.C
    G.box(50, 118, 430, 306, C.panel, C.yellow, 2)
    G.text("External power lost.", 240, 278, 24, C.white)
    G.text(string.format("Shutting down in %d", math.ceil(u.st.countdown)), 240, 246, 24, C.white)
    local sel = u.dialog_sel or 1
    button(u, z, "stay", 78, 134, 232, 216, "Stay On", function() Sys.stay_on(u) end, { active = sel == 1, size = 24 })
    button(u, z, "off", 248, 134, 402, 216, "Pwr Off", function() Sys.power_off(u) end, { active = sel == 2, size = 24 })
end

-- battery symbol and message sign, upper left; flash = the message is new
function M.status(u, flash)
    local C, st = G.C, u.st
    if u.battery and (st.on_battery or st.batt < 99.5) then
        local col = st.batt > 40 and C.green or st.batt > 15 and C.yellow or C.red
        G.box(124, 314, 158, 330, C.black, col, 2)
        G.rect(158, 318, 162, 326, col)
        G.rect(127, 317, 127 + 28 * st.batt / 100, 327, col)
        if not st.on_battery then G.poly(C.white, { 136, 321, 144, 330, 142, 323 }) G.poly(C.white, { 146, 323, 138, 314, 140, 321 }) end
    end
    if next(st.msgs) and (flash or not st.msg_new) then
        G.poly(C.black, { 130, 336, 143, 359, 156, 336 })
        G.loop(C.white, 2, { 130, 336, 143, 359, 156, 336 })
        G.text("!", 143, 344, 17, C.white)
    end
end

return M
