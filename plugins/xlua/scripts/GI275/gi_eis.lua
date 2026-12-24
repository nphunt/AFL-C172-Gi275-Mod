-- gi_eis.lua: engine pages. Layout from the Pilot's Guide p. 57-88, limits in config.ini.
local P = {}
local G, U, cfg, Menu, E
local CX = 240

function P.init(gfx, util, config, menu, engine) G, U, cfg, Menu, E = gfx, util, config, menu, engine end

local function hours(h) return h and string.format("%.1f", h) or "--" end
local function gal(v) return v and v >= 0 and string.format("%.1f", v) or "___" end

-- start-up screen (p. 58) -------------------------------------------------------------
function P.startup(u, z)
    local C, v = G.C, E.v
    G.clear(C.black)
    Menu.data_field(u, z, u.field_by.fuel, 140, 292, 340, 376, gal(E.fuel) .. " GAL", { label = "Fuel Remaining", size = 28 })
    for i, r in ipairs({ { "Flt Hrs", hours(E.flight) }, { "HOBBS Hrs", hours(v.hobbs) }, { "Tach Hrs", hours(v.tach) } }) do
        local y = 296 - i * 32
        G.text(r[1], 140, y, 21, C.white, G.JL)
        G.text(r[2], 340, y, 23, C.white, G.JR)
    end
    Menu.button(u, z, "continue", 140, 88, 340, 166, "Continue", function() u.startup = false u.dirty = true end, { size = 30, active = true })
end

-- gauge parts ---------------------------------------------------------------------------
local function flash_ink(id, flash)     -- color of a value: alert color, blinking when new
    local C, l = G.C, E.level(id)
    if l == 0 then return C.white end
    if E.blinks(id) and not flash then return C.dkgrey end
    return l == 2 and C.red or C.yellow
end

-- the tachometer is on every page (p. 59)
local function rpm(flash)
    local C, v = G.C, E.v.rpm
    local cy, r = 336, 78
    local function ang(x) return -112 + U.clamp(x, 0, cfg.rpm_max) / cfg.rpm_max * 224 end
    G.arc(CX, cy, r, ang(0), ang(cfg.rpm_max), C.white, 3)
    G.arc(CX, cy, r - 4, ang(cfg.rpm_green_lo), ang(cfg.rpm_red), C.green, 9)
    local q = G.turned(CX, cy, ang(cfg.rpm_red))
    local x0, y0 = q(0, r - 14)
    local x1, y1 = q(0, r + 6)
    G.line(x0, y0, x1, y1, C.red, 6)
    q = G.turned(CX, cy, ang(v))
    G.poly(C.white, G.map(q, { 0, r - 4, -9, r - 26, 9, r - 26 }))
    G.text("RPM", CX, cy + 18, 18, C.white)
    G.text(U.round(v / 10) * 10, CX, cy - 10, 36, flash_ink("rpm", flash))
end

local function beaker(x, y0, y1, v)
    local C = G.C
    local h = (y1 - y0) * U.clamp(v / cfg.fuel_tank, 0, 1)
    G.rect(x, y0, x + 18, y0 + h, v < cfg.fuel_low and C.yellow or C.blue)
    G.rect(x, y0, x + 18, y0 + 3, C.red)
    G.loop(C.white, 1.5, { x, y0, x, y1, x + 18, y1, x + 18, y0 })
end

function P.fuel_gauge(y, flash)         -- always on the page, also over an open menu
    local C, v = G.C, E.v
    G.box(168, y, 312, y + 60, C.black)
    beaker(172, y + 4, y + 56, v.fuel_l)
    beaker(290, y + 4, y + 56, v.fuel_r)
    for i, q in ipairs({ v.fuel_l, v.fuel_r }) do       -- only the low tank changes color
        G.text(U.round(q), 162 + i * 52, y + 42, 26, q < cfg.fuel_low and flash_ink("fuel", flash) or C.white)
    end
    G.text("Fuel GAL", CX, y + 14, 16, C.white)
end

local function lines(split)
    local C = G.C
    G.line(30, 300, 450, 300, C.grey, 1.5)
    G.line(32, 78, 448, 78, C.grey, 1.5)
    if split then G.line(CX, 78, CX, 300, C.grey, 1.5) end
end

-- horizontal bar with colored ranges: zones = { { from, to, color }, ... }
local function strip(x0, x1, y, v, lo, hi, zones, mark)
    local C = G.C
    local function X(a) return x0 + (x1 - x0) * U.clamp((a - lo) / (hi - lo), 0, 1) end
    G.line(x0, y, x1, y, C.white, 2.5)
    G.line(x0, y - 7, x0, y + 7, C.white, 2)
    G.line(x1, y - 7, x1, y + 7, C.white, 2)
    for _, r in ipairs(zones) do
        if r[1] == r[2] then G.rect(X(r[1]) - 2, y - 8, X(r[1]) + 2, y + 8, r[3])
        else G.rect(X(r[1]), y - 4, X(r[2]), y + 4, r[3]) end
    end
    if mark then G.poly(C.magenta, { X(mark), y - 5, X(mark) - 6, y - 16, X(mark) + 6, y - 16 }) end
    G.poly(C.white, { X(v), y + 4, X(v) - 7, y + 17, X(v) + 7, y + 17 })
end

local function zones(id)
    local C = G.C
    if id == "oil_p" then return { { cfg.oil_p_green_lo, cfg.oil_p_green_hi, C.green }, { cfg.oil_p_min, cfg.oil_p_min, C.red }, { cfg.oil_p_max, cfg.oil_p_max, C.red } } end
    if id == "oil_t" then return { { cfg.oil_t_green_lo, cfg.oil_t_max, C.green }, { cfg.oil_t_max, cfg.oil_t_max, C.red } } end
    if id == "ff" then return { { 0, cfg.ff_green_hi, C.green } } end
    return { { cfg.vac_min, cfg.vac_max, C.green } }
end

local STRIPS = {
    { "oil_p", "Oil P", "PSI", 0, 120, "%.0f" }, { "oil_t", "Oil T", "°F", 75, 250, "%.0f" },
    { "ff", "Fuel F", "GPH", 0, 19, "%.1f" }, { "vac", "Vac", "inHg", 3, 7, "%.1f" },
}

-- one bar pair per cylinder: CHT green, EGT blue
local function bars(x0, step, w, y0, y1, limit_line)
    local C, v = G.C, E.v
    local function H(t, lo, hi) return (y1 - y0) * U.clamp((t - lo) / (hi - lo), 0, 1) end
    for i = 1, 4 do
        local x = x0 + (i - 1) * step
        local ch, eh = H(v.cht[i], cfg.cht_lo, cfg.cht_hi), H(v.egt[i], cfg.egt_lo, cfg.egt_hi)
        G.rect(x, y0, x + w, y0 + ch, v.cht[i] > cfg.cht_red and C.red or C.green)
        G.rect(x + w + 2, y0, x + 2 * w + 2, y0 + eh, C.blue)
    end
    if limit_line then
        local y = y0 + H(cfg.cht_red, cfg.cht_lo, cfg.cht_hi)
        G.line(x0 - 6, y, x0 + 3 * step + 2 * w + 8, y, C.red, 2)
    end
    G.line(x0 - 6, y0, x0 + 3 * step + 2 * w + 8, y0, C.white, 2)
    return H
end

local function volts_amps(flash)
    local C, v = G.C, E.v
    G.text(string.format("%.0f A", v.amps), 124, 50, 22, C.white)
    G.text("AMPS", 124, 26, 15, C.grey)
    G.text(string.format("%.1f V", v.volts), 356, 50, 22, flash_ink("volts", flash))
    G.text("BUS", 356, 26, 15, C.grey)
end

local page = {}

page["Main"] = function(u, z, D, flash)
    local C, v = G.C, E.v
    lines(true)
    G.text("CHT °F", 92, 284, 17, C.white)
    G.text("EGT °F", 180, 284, 17, C.white)
    G.text(U.round(v.cht[v.hot_cht]), 92, 258, 25, E.level("cht") > 0 and flash_ink("cht", flash) or C.green)
    G.text(U.round(v.egt[v.hot_egt]), 180, 258, 25, C.blue)
    bars(60, 44, 15, 114, 236, true)
    for i = 1, 4 do
        local x = 60 + (i - 1) * 44 + 16
        G.text(i, x, 100, 17, C.white)
        -- a line under the hottest cylinder: green CHT, blue EGT
        if i == v.hot_cht then G.rect(x - 16, 87, x - 1, 91, C.green) end
        if i == v.hot_egt then G.rect(x + 1, 87, x + 16, 91, C.blue) end
    end
    z[#z + 1] = { id = "cylinders", x0 = 44, y0 = 86, x1 = 232, y1 = 296, tap = function() u.page = 3 u.dirty = true end }
    for k, s in ipairs(STRIPS) do
        local y = 300 - k * 55.5
        if k > 1 then G.line(CX, y + 55.5, 440, y + 55.5, C.dkgrey, 1) end
        strip(256, 372, y + 30, v[s[1]], s[4], s[5], zones(s[1]))
        G.text(s[2], 256, y + 11, 17, C.white, G.JL)
        local ink = flash_ink(s[1], flash)
        G.text(string.format(s[6], v[s[1]]), 434, y + 33, 24, ink, G.JR)
        G.text(s[3], 434, y + 13, 14, C.grey, G.JR)
    end
    volts_amps(flash)
end

page["AUX"] = function(u, z, D, flash)
    local C, v = G.C, E.v
    lines(true)
    local cells = {
        { "Time (UTC)", string.format("%02d:%02d:%02d", D.utc_h, D.utc_m, D.utc_s) }, { "CHT Diff", string.format("%.0f °F", E.spread(v.cht)) },
        { "OAT", string.format("%.0f °C", D.oat) }, { "EGT Diff", string.format("%.0f °F", E.spread(v.egt)) },
        { "Ground Speed", string.format("%.0f KT", D.gs) }, { "HOBBS", hours(v.hobbs) },
        { "Fuel Used", string.format("%.1f GAL", E.used) }, { "Tach", hours(v.tach) },
    }
    for i, c in ipairs(cells) do
        local x, y = i % 2 == 1 and 138 or 342, 300 - math.floor((i - 1) / 2) * 55.5
        if i > 2 then G.line(x - 98, y, x + 98, y, C.dkgrey, 1) end
        G.text(c[1], x, y - 16, 16, C.grey)
        G.text(c[2], x, y - 39, 23, C.white)
    end
    volts_amps(flash)
end

page["CHT/EGT"] = function(u, z, D, flash)
    local C, v, L = G.C, E.v, E.lean
    local leaning = u.lean_mode
    lines(false)
    local x0, step, w, y0, y1 = 96, 72, 25, 134, 232
    G.text("EGT", 424, 262, 16, C.white)
    G.text("°F", 424, 244, 14, C.grey)
    G.text("CHT", 58, 122, 16, C.white)
    local H = bars(x0, step, w, y0, y1, true)
    G.text(cfg.cht_red, 64, y0 + H(cfg.cht_red, cfg.cht_lo, cfg.cht_hi), 15, C.white)
    G.text(cfg.cht_lo, 64, y0 + 6, 15, C.white)
    G.text(cfg.egt_hi, 412, y1 - 4, 15, C.white)
    G.text(cfg.egt_lo, 412, y0 + 6, 15, C.white)
    for i = 1, 4 do
        local x = x0 + (i - 1) * step + w + 1
        G.text(i, x, y0 + 14, 20, C.white)
        local hot = i == v.hot_egt
        if hot then G.rect(x - 27, 251, x + 27, 273, C.blue) end
        G.text(U.round(v.egt[i]), x, 262, 20, hot and C.black or C.blue)
        hot = i == v.hot_cht
        if hot then G.rect(x - 22, 111, x + 22, 131, C.green) end
        G.text(U.round(v.cht[i]), x, 121, 19, v.cht[i] > cfg.cht_red and C.red or hot and C.black or C.green)
        local p = leaning and L.state ~= "ground" and L.peak and L.peak[i]
        if p then
            local y = y0 + H(p.t, cfg.egt_lo, cfg.egt_hi)
            G.line(x + 1, y, x + w + 1, y, C.cyan, 2.5)
            if i == L.first or i == L.last then
                local d = string.format("%d", U.round(v.egt[i] - p.t))
                if i == L.first then G.rect(x - 24, 276, x + 24, 296, C.blue) G.text(d, x, 286, 18, C.black)
                else G.box(x - 24, 276, x + 24, 296, C.black, C.cyan, 1.5) G.text(d, x, 286, 18, C.cyan) end
                G.text(U.round(p.t), x, 241, 15, C.cyan)
            end
        end
    end
    if v.cooling and v.cooling >= 30 then       -- shock cooling, two barbs from 60 deg F per minute
        G.line(38, 214, 38, 170, C.vac, 4)
        G.strip(C.vac, 4, { 28, 182, 38, 170, 48, 182 })
        if v.cooling >= 60 then G.strip(C.vac, 4, { 28, 194, 38, 182, 48, 194 }) end
    end
    -- fuel flow with the flow at the peak
    local who = leaning and L.state ~= "ground" and L.peak and L.peak[L.last or L.first or 0]
    G.text("FF", 86, 92, 18, C.white)
    strip(106, 236, 92, v.ff, 0, 19, zones("ff"), who and who.ff)
    G.text(string.format("%.1f GPH", v.ff), 334, 94, 21, C.white, G.JR)
    if who then
        G.poly(C.magenta, { 348, 88, 360, 88, 354, 100 })
        G.text(string.format("%.1f", v.ff - who.ff), 366, 94, 20, C.magenta, G.JL)
    end
    -- page mode, changed with the small knob
    G.text(leaning and "Lean" or "MON", 128, 58, 19, C.cyan)
    G.disc(118, 40, 4, leaning and C.grey or C.cyan)
    G.disc(134, 40, 4, leaning and C.cyan or C.grey)
    if leaning then
        G.text("PSH Reset", 128, 22, 14, C.white)
        if who and L.t > 4 then
            local i = L.last or L.first
            G.text(string.format("%d°", U.round(v.egt[i] - who.t)), 354, 54, 24, C.cyan)
            G.text("Peak", 354, 28, 17, C.white)
        else
            local t = E.LEAN_TEXT[L.state]
            if who then G.rect(316, 14, 392, 70, C.white) end
            G.text(t[1], 354, 54, 19, who and C.black or C.white)
            G.text(t[2], 354, 30, 19, who and C.black or C.white)
        end
    else
        G.text(U.round(E.spread(v.cht)), 334, 54, 20, C.green)
        G.text(U.round(E.spread(v.egt)), 378, 54, 20, C.blue)
        G.text("CHT EGT", 356, 36, 14, C.white)
        G.text("DIFF °F", 356, 20, 14, C.white)
    end
    if u.banner_t and u.banner_t > 0 then
        G.box(130, 226, 350, 270, C.panel, C.edge, 1.5)
        G.text(leaning and "Lean Assist Mode" or "Monitor Mode", CX, 248, 22, C.white)
    end
end

page["Fuel"] = function(u, z, D, flash)
    local C, v = G.C, E.v
    lines(false)
    G.text("Current", 282, 284, 17, C.grey)
    G.text("At WPT", 392, 284, 17, C.grey)
    G.line(330, 160, 330, 294, C.grey, 1.5)
    local flow = v.ff > 0.5 and v.ff or nil
    local function hm(h) return h and string.format("%d+%02d", math.floor(h), math.floor(h * 60) % 60) or "--+--" end
    local function n(x) return x and string.format("%.0f", x) or "---" end
    local fuel = E.has_fuel() and E.fuel or nil
    local gs = D.gps_ok and D.gs > 20 and D.gs or nil
    local left = fuel and flow and fuel / flow
    -- at the active GPS waypoint
    local need = flow and gs and D.gps_wpt and D.gps_dme / gs * flow or nil
    local there = fuel and need and math.max(0, fuel - need) or nil
    local low = need and fuel and need > fuel
    local rows = {
        { "Fuel EST", "GAL", fuel and string.format("%.1f", fuel) or "___", there and string.format("%.1f", there) or "---" },
        { "Endurance", "HH+MM", hm(left), hm(there and there / flow) },
        { "Range", "NM", n(left and gs and left * gs), n(there and there / flow * gs) },
    }
    for i, r in ipairs(rows) do
        local y = 288 - i * 34
        G.text(r[1], 50, y, 20, C.white, G.JL)
        G.text(r[2], 154, y, 13, C.grey, G.JL)
        G.text(r[3], 318, y, 24, C.white, G.JR)
        G.text(r[4], 428, y, 24, low and C.yellow or C.white, G.JR)
    end
    G.line(32, 154, 448, 154, C.grey, 1.5)
    G.text("Fuel Used", 86, 138, 16, C.white)
    G.text(string.format("%.1f", E.used), 86, 114, 23, C.white)
    G.text("GAL", 86, 93, 13, C.grey)
    G.text("Efficiency", 394, 138, 16, C.white)
    G.text(flow and gs and string.format("%.1f", gs / flow) or "---", 394, 114, 23, C.white)
    G.text("NM/GAL", 394, 93, 13, C.grey)
    strip(150, 262, 116, v.ff, 0, 19, zones("ff"))
    G.text("Fuel F", 150, 94, 16, C.white, G.JL)
    G.text(string.format("%.1f", v.ff), 330, 119, 23, C.white, G.JR)
    G.text("GPH", 330, 97, 13, C.grey, G.JR)
    volts_amps(flash)
end

-- warning / caution triangle, upper left; touch it to acknowledge
local function annunciator(u, z, flash)
    local a = E.top_alert()
    if not a then return end
    local C, warn = G.C, a.level == 2
    local lit = a.ack and warn or not a.ack and flash
    local col = warn and C.red or C.yellow
    local t = { 108, 368, 84, 324, 132, 324 }
    G.poly(lit and col or C.black, t)
    G.loop(not a.ack and C.cyan or col, 2.5, t)
    G.text(warn and "W" or "C", 108, 337, 22, lit and (warn and C.white or C.black) or col)
    z[#z + 1] = { id = "alert", x0 = 86, y0 = 322, x1 = 130, y1 = 366, tap = function() P.ack(u) end }
end

function P.ack(u)
    if not E.acknowledge(u.pages[u.page]) then u.page = 1 E.acknowledge("Main") end
    u.dirty = true
end

function P.draw(u, z, D, flash)
    G.clear(G.C.black)
    page[u.pages[u.page]](u, z, D, flash)
    rpm(flash)
    P.fuel_gauge(10, flash)
    z[#z + 1] = { id = "fuel_page", x0 = 168, y0 = 10, x1 = 312, y1 = 72, tap = function() u.page = 4 u.dirty = true end }
    annunciator(u, z, flash)
end

function P.over_menu(u, z, flash)
    P.fuel_gauge(224, flash)
    annunciator(u, z, flash)
end

-- knobs on the engine pages; true = handled
function P.knob(u, n)
    if u.startup then
        local f = u.field_by.fuel
        f.set(U.round(f.get()) + n)
        return true
    end
    if u.pages[u.page] == "CHT/EGT" then
        local was = u.lean_mode
        u.lean_mode = n > 0
        u.banner_t = 1.5
        if u.lean_mode and not was then E.lean_reset() end
    end
    return true
end

function P.push(u)
    if u.startup then u.startup = false return true end
    if E.unseen() then P.ack(u) return true end
    if u.pages[u.page] == "CHT/EGT" and u.lean_mode then E.lean_reset() end
    return true
end

return P
