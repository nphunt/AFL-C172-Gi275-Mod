-- gi_hsi.lua: HSI and HSI Map pages. Layout and rules from the Pilot's Guide p. 39-50.
local H = {}
local G, U, Menu, Adi, Map, Sim, opt
local CX, CY = 240, 193
local DOT = 47

function H.init(gfx, util, menu, adi, map, sim, options) G, U, Menu, Adi, Map, Sim, opt = gfx, util, menu, adi, map, sim, options end

local CARD = { [0] = "N", [9] = "E", [18] = "S", [27] = "W" }

local function rose(head)
    local C = G.C
    for k = 0, 71 do
        local a = k * 5 - head
        local q = G.turned(CX, CY, a)
        local x0, y0 = q(0, k % 2 == 0 and 221 or 229)
        if y0 > -5 then
            local x1, y1 = q(0, 239)
            G.line(x0, y0, x1, y1, C.white, 2)
        end
        if k % 6 == 0 then
            local x, y = q(0, 205)
            if y > 0 then G.text_rot(CARD[k / 2] or k / 2, x, y, 24, C.white, a) end
        end
    end
end

local function bugs(D, nav)
    local C, h = G.C, nav.head
    local q = G.turned(CX, CY, D.hdg_bug - h)
    G.poly(C.cyan, G.map(q, { -15, 239, -15, 224, -7, 224, 0, 233, 0, 239 }))
    G.poly(C.cyan, G.map(q, { 15, 239, 15, 224, 7, 224, 0, 233, 0, 239 }))
    if D.gps_ok and D.gs > 5 and not nav.track then
        G.poly(C.gps, G.map(G.turned(CX, CY, D.track - h), { 0, 238, 7, 228, 0, 218, -7, 228 }))
    end
end

local function heading_box(nav)
    local C = G.C
    local col = nav.track and C.gps or C.white
    if not nav.track then G.poly(C.white, { CX, 413, CX - 8, 400, CX - 8, 382, CX + 8, 382, CX + 8, 400 }) end
    G.box(nav.track and 166 or 197, 348, 283, 384, C.black, C.white, 2)
    if nav.track then G.text("TRK", 172, 365, 18, C.white, G.JL) end
    G.text(string.format("%03d°", (U.round(nav.head) - 1) % 360 + 1), 280, 366, 31, col, G.JR)
end

-- course pointer: one line for source 1, two for source 2 (p. 44)
local function shaft(q, v0, v1, col, double)
    if double then
        for s = -1, 1, 2 do G.strip(col, 2, G.map(q, { s * 4, v0, s * 4, v1 })) end
    else
        G.poly(col, G.map(q, { -3, v0, -3, v1, 3, v1, 3, v0 }))
    end
end

local function course(D, nav)
    local C, n = G.C, D.nav
    local col = n.gps and C.gps or C.nav
    local q = G.turned(CX, CY, n.course - nav.head)
    for _, k in ipairs({ -2, -1, 1, 2 }) do
        local x, y = q(k * DOT, 0)
        G.circle(x, y, 5, C.white, 2, 16)
    end
    shaft(q, 82, 196, col, n.second)
    shaft(q, -226, -82, col, n.second)
    if n.second then G.loop(col, 2, G.map(q, { 0, 226, -15, 196, 15, 196 }))
    else G.poly(col, G.map(q, { 0, 226, -15, 196, 15, 196 })) end
    if not n.valid then return end
    local u = U.clamp(D.hdef, -2.4, 2.4) * DOT
    G.poly(col, G.map(q, { u - 3, -76, u - 3, 76, u + 3, 76, u + 3, -76 }))
    -- the triangle points to the station, at the head for TO and at the tail for FROM
    if D.fromto == 1 then G.poly(col, G.map(q, { 0, 112, -11, 92, 11, 92 }))
    elseif D.fromto == 2 then G.poly(col, G.map(q, { 0, -112, -11, -92, 11, -92 })) end
end

-- bearing pointers (p. 49): cyan, outside the gray ring
local SOURCES = { [1] = { "NAV1", "nav1" }, [2] = { "GPS", "gps" }, [3] = { "NAV2", "nav2" } }
local function bearing_value(D, k)
    if k == "gps" then return D.gps_wpt and D.gps_brg or nil end
    local loc = Sim.nav_flags(D[k .. "_type"], D[k .. "_freq"])
    return D[k .. "_ok"] ~= 0 and not loc and D[k .. "_brg"] or nil
end

local function bearings(D, nav)
    local C, any = G.C, false
    for i = 1, 2 do
        local s = SOURCES[U.round(opt.get("bearing" .. i))]
        if s then
            any = true
            local b = bearing_value(D, s[2])
            if b then
                local q = G.turned(CX, CY, b - nav.head)
                shaft(q, 162, i == 1 and 202 or 184, C.cyan, i == 2)
                shaft(q, -202, -162, C.cyan, i == 2)
                if i == 1 then G.strip(C.cyan, 3, G.map(q, { -13, 188, 0, 204, 13, 188 }))
                else G.loop(C.cyan, 2.5, G.map(q, { -15, 184, 0, 204, 15, 184 })) end
            end
            local x0 = i == 1 and 100 or 300
            G.box(x0, 67, x0 + 80, 89, C.black, C.edge, 1.5)
            local ax = x0 + 14
            if i == 1 then G.line(ax, 70, ax, 84, C.cyan, 2.5)
            else G.line(ax - 3, 70, ax - 3, 79, C.cyan, 2) G.line(ax + 3, 70, ax + 3, 79, C.cyan, 2) end
            G.strip(C.cyan, 2, { ax - 7, 78, ax, 86, ax + 7, 78 })
            G.text(b and s[1] or s[1] .. " --", x0 + 50, 78, 16, C.white)
        end
    end
    if any then G.circle(CX, CY, 160, C.ring, 1.5) end
end

local function clock(min)
    if not min or min <= 0 or min >= 6000 then return "--:--" end
    local s = U.round(min * 60)
    if s >= 3600 then return string.format("%d+%02d", math.floor(s / 3600), math.floor(s / 60) % 60) end
    return string.format("%02d:%02d", math.floor(s / 60), s % 60)
end

-- the four quarters around the aircraft
local function texts(D)
    local C, n = G.C, D.nav
    local col = n.gps and C.gps or C.nav
    G.text(n.label, 128, 272, 24, col)
    if n.phase then G.text(n.phase, 346, 272, 24, col) end
    if n.mode then G.text(n.mode, 346, 246, 20, col) end
    if n.id then G.text(n.id, 72, 158, 23, col, G.JL) end
    if n.dis then
        G.text("DIS", 72, 128, 17, C.grey, G.JL)
        G.text(string.format(n.dis < 100 and "%.1f" or "%.0f", n.dis), 106, 128, 21, col, G.JL)
        G.text("ETE", 300, 128, 17, C.grey, G.JL)
        G.text(clock(D.gs > 5 and n.min or nil), 338, 128, 21, col, G.JL)
    end
end

local function off_scale(D)
    local C, n = G.C, D.nav
    if n.gps and n.valid and n.xtk and math.abs(D.hdef) >= 2.45 then
        G.rect(172, 88, 308, 112, C.black)
        G.text(string.format("XTK %.2f NM", math.abs(n.xtk)), CX, 100, 19, C.gps)
    end
end

local function plane()
    local C = G.C
    G.line(CX, CY + 17, CX, CY - 17, C.white, 4)
    G.line(CX - 17, CY + 3, CX + 17, CY + 3, C.white, 4)
    G.line(CX - 8, CY - 15, CX + 8, CY - 15, C.white, 3)
end

local function buttons(u, z, D)
    local C, F, n = G.C, u.field_by, D.nav
    Menu.data_field(u, z, F.hdg_bug, 100, 4, 180, 62, F.hdg_bug.text(), { label = "HDG", size = 24 })
    Menu.data_field(u, z, F.crs, 300, 4, 380, 62, F.crs.text(n.course),
        { label = F.crs.locked() and "DTK" or "CRS", size = 24, ink = n.gps and C.gps or C.nav })
    Menu.button(u, z, "cdi", 194, 4, 286, 44, "CDI", function() Sim.next_source() end, { size = 22 })
end

function H.draw(u, z, D, map)
    local C = G.C
    local nav = Adi.heading_source(u, D)
    G.clear(C.black)
    if nav.head then
        if map then Map.draw(D, nav.head) end
        rose(nav.head)
        if not map then
            bearings(D, nav)
            texts(D)
            course(D, nav)
            off_scale(D)
        end
        bugs(D, nav)
        plane()
        heading_box(nav)
    else
        G.text(u.align > 0 and "AHRS ALIGN" or "HEADING", CX, 366, 25, u.align > 0 and C.white or C.yellow)
        if u.align <= 0 then G.red_x(110, 90, 370, 330, 6) end
        if not map then texts(D) end
    end
    if map then
        if nav.head then Adi.lateral(D, nav, 134, 66, 346, 92) end
        local n = D.nav
        if n.id and not nav.head then G.text(n.id, 330, 118, 18, n.gps and C.gps or C.nav) end
        local f = u.field_by.range
        Menu.data_field(u, z, f, 40, 100, 118, 140, f.text(), { size = 20 })
    end
    if nav.head then Adi.vertical(D, 412, 442, 180, 38, C.black) end
    buttons(u, z, D)
end

return H
