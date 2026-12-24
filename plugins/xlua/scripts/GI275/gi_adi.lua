-- gi_adi.lua: primary ADI page. Layout and rules from the Pilot's Guide p. 33-41, 50.
-- Page units; the display is a circle of radius 240 around (240, 193), flat at y = 0.
local A = {}
local G, U, cfg, Menu, opt, Svt
local CX, CY = 240, 193
local PPD = 9.3                 -- page units per degree of pitch
local KT, FT = 3.9, 0.46        -- per knot, per foot
local LO, HI = 98, 324          -- ends of both tapes

A.PPD = PPD
function A.init(gfx, util, config, menu, options, svt) G, U, cfg, Menu, opt, Svt = gfx, util, config, menu, options, svt end

-- the round edge at height y, measured inward
local function left_edge(y) return CX - math.sqrt(math.max(0, 238 * 238 - (y - CY) ^ 2)) end
local function right_edge(y) return 2 * CX - left_edge(y) end

-- altitude alerting (p. 50) --------------------------------------------------------
local al = { state = "far", flash = 0 }
A.alert = al
function A.update(dt, D)
    al.flash = math.max(0, al.flash - dt)
    if D.alt_bug ~= al.bug then al.bug, al.state, al.flash = D.alt_bug, "far", 0 end
    local off, was = math.abs(D.alt - D.alt_bug), al.state
    if al.state == "far" and off <= 1000 then al.state = "near" end
    if (al.state == "near" or al.state == "left") and off <= 200 then al.state = "at" end
    if al.state == "at" and off > 200 then al.state = "left" end
    if al.state == "near" and off > 1000 then al.state = "far" end
    if al.state ~= was then al.flash = al.state == "far" and 0 or 5 end
end

-- attitude -------------------------------------------------------------------------
local function attitude(D, terrain)
    local C = G.C
    -- the world turns against the bank: right bank tilts it counterclockwise
    local q = G.turned(CX, CY, -D.roll)
    -- X-Plane's terrain is a perspective view; the ladder follows it, or the two drift apart
    local function up(p) return (p - D.pitch) * PPD end
    if terrain then up = function(p) return math.tan(math.rad(p - D.pitch)) * 180 / math.pi * PPD end end
    -- the same blue and brown with and without terrain, which X-Plane draws over them
    local h = U.clamp(math.abs(D.pitch) < 85 and up(0) or D.pitch > 0 and -3000 or 3000, -3000, 3000)
    G.clear(C.sky)
    G.poly(C.ground, G.map(q, { -900, h - 3720, -900, h, 900, h, 900, h - 3720 }))
    if terrain then Svt.draw(D) end
    -- white over a dark edge, or it gets lost against snow and cloud
    local function mark(x0, y0, x1, y1)
        if terrain then G.line(x0, y0, x1, y1, C.black, 4) end
        G.line(x0, y0, x1, y1, C.white, 2)
    end
    if math.abs(D.pitch) < 60 or not terrain then
        local x0, y0 = q(-900, up(0))
        local x1, y1 = q(900, up(0))
        mark(x0, y0, x1, y1)
    end
    -- pitch marks: every 2.5 degrees to 20, then every 5
    for k = math.ceil((D.pitch - 12) / 2.5), math.floor((D.pitch + 14.5) / 2.5) do
        local p = k * 2.5
        if p ~= 0 and math.abs(p) <= 90 and (math.abs(p) <= 20 or p % 5 == 0) then
            local w = p % 10 == 0 and 46 or p % 5 == 0 and 24 or 13
            local v = up(p)
            local x0, y0 = q(-w, v)
            local x1, y1 = q(w, v)
            mark(x0, y0, x1, y1)
            if p % 10 == 0 then
                for s = -1, 1, 2 do
                    local x, y = q(s * (w + 20), v)
                    if terrain then G.text_rot(math.abs(p), x + 1, y - 1, 21, C.black, -D.roll) end
                    G.text_rot(math.abs(p), x, y, 21, C.white, -D.roll)
                end
            end
        end
    end
end

-- two styles (p. 33). Fixed: the scale turns with the horizon. Sky: the pointer does.
local function roll_scale(D)
    local C = G.C
    local sky = cfg.roll_pointer_sky ~= 0
    local scale, point = sky and 0 or -D.roll, sky and -D.roll or 0
    for _, a in ipairs({ 10, 20, 30, not sky and 60 or nil }) do
        for s = -1, 1, 2 do
            local q = G.turned(CX, CY, scale + s * a)
            local x0, y0 = q(0, 206)
            local x1, y1 = q(0, a >= 30 and 230 or 220)
            G.line(x0, y0, x1, y1, C.white, 2.5)
        end
    end
    for s = -1, 1, 2 do
        G.loop(C.white, 1.5, G.map(G.turned(CX, CY, scale + s * 45), { 0, 206, -7, 219, 7, 219 }))
    end
    G.poly(C.white, G.map(G.turned(CX, CY, scale), { 0, 206, -11, 228, 11, 228 }))
    -- pointer, slip/skid bar under it
    local q = G.turned(CX, CY, point)
    G.poly(C.white, G.map(q, { 0, 204, -11, 184, 11, 184 }))
    local x = -U.clamp(D.slip, -8, 8) * 3.5
    G.poly(C.white, G.map(q, { x - 11, 181, x + 11, 181, x + 14, 174, x - 14, 174 }))
end

local function aircraft()
    local C = G.C
    for s = -1, 1, 2 do
        G.poly(C.yellow, { CX, CY, CX + s * 96, CY - 40, CX + s * 66, CY - 40 })
        G.poly(C.wing, { CX, CY, CX + s * 66, CY - 40, CX + s * 48, CY - 40 })
        G.loop(C.black, 1, { CX, CY, CX + s * 96, CY - 40, CX + s * 48, CY - 40 })
        G.box(CX + s * 106, CY - 5, CX + s * 140, CY + 5, C.yellow, C.black, 1)
    end
end

-- one rolling digit wheel; v counts steps, name(i) is the text of step i
local function drum(x0, x1, y0, y1, v, pitch, size, col, name)
    G.clip(x0, y0, x1, y1)
    local i = math.floor(v)
    for k = i - 1, i + 2 do G.text(name(k), (x0 + x1) / 2, CY + (k - v) * pitch, size, col) end
    G.unclip()
end

-- airspeed ---------------------------------------------------------------------------
local function tape_back(inner, edge)
    local t = {}
    for y = LO, HI, (HI - LO) / 12 do t[#t + 1] = edge(y) t[#t + 1] = y end
    t[#t + 1], t[#t + 2] = inner, HI
    t[#t + 1], t[#t + 2] = inner, LO
    -- a round outline is convex together with a straight inner side
    G.poly(G.C.tape, t)
end

local function speed_strip(ias, v0, v1, col, in0, in1)
    local y0 = math.max(LO, CY + (v0 - ias) * KT)
    local y1 = math.min(HI, CY + (v1 - ias) * KT)
    while y0 < y1 - 0.01 do
        local y = math.min(y1, y0 + 14)
        G.poly(col, { left_edge(y0) + in0, y0, left_edge(y) + in0, y, left_edge(y) + in1, y, left_edge(y0) + in1, y0 })
        y0 = y
    end
end

local REFS = { { "vr", "R" }, { "vx", "X" }, { "vy", "Y" }, { "vg", "G" } }

local function airspeed(D)
    local C, v = G.C, D.ias
    tape_back(104, left_edge)
    if not D.ias_ok then
        G.red_x(24, 120, 100, 266)
        G.text("IAS", 62, 193, 24, C.yellow)
        return
    end
    speed_strip(v, cfg.vs1, cfg.vno, C.green, 1, 13)
    speed_strip(v, cfg.vso, cfg.vfe, C.white, 1, 7)
    speed_strip(v, cfg.vno, cfg.vne, C.yellow, 1, 13)
    speed_strip(v, cfg.vne, cfg.vne + 100, C.red, 1, 13)
    speed_strip(v, 20, cfg.vso, C.red, 1, 13)
    G.clip(0, LO, 104, HI)
    for k = math.max(4, math.ceil((v - 26) / 5)), math.floor((v + 36) / 5) do
        local y = CY + (k * 5 - v) * KT
        if y > LO and y < HI then
            local x = left_edge(y)
            G.line(x + 2, y, x + (k % 2 == 0 and 20 or 13), y, C.white, 1.5)
            if k % 2 == 0 then G.text(k * 5, 98, y, 21, C.white, G.JR) end
        end
    end
    if opt.get("vspeeds") ~= 0 then
        for _, r in ipairs(REFS) do
            local y = CY + (cfg[r[1]] - v) * KT
            if y > LO + 6 and y < HI - 6 then
                local x = left_edge(y) + 14
                G.poly(C.cyan, { x, y, x + 8, y + 7, x + 8, y - 7 })
                G.text(r[2], x + 16, y, 17, C.cyan)
            end
        end
    end
    G.unclip()
    local to = v + D.ias_accel * 6
    if v >= 20 and math.abs(to - v) >= 1 then
        speed_strip(v, math.min(v, to), math.max(v, to), C.magenta, 14, 18)
    end
    -- the pointer: yellow digits when the trend crosses Vne, red box above it
    local over = v >= cfg.vne
    local box, ink = over and C.red or C.black, not over and to >= cfg.vne and v >= 20 and C.yellow or C.white
    G.poly(box, { 4, CY, 22, CY + 18, 22, CY - 18 })
    G.rect(22, CY - 18, 74, CY + 18, box)
    G.rect(74, CY - 30, 100, CY + 30, box)
    G.loop(C.white, 1.5, { 4, CY, 22, CY + 18, 74, CY + 18, 74, CY + 30, 100, CY + 30, 100, CY - 30, 74, CY - 30, 74, CY - 18, 22, CY - 18 })
    if v < 20 then
        G.text("---", 62, CY, 30, C.white)
    else
        G.text(math.floor(v / 10), 73, CY, 31, ink, G.JR)
        drum(75, 99, CY - 28, CY + 28, v, 27, 31, ink, function(i) return i % 10 end)
    end
end

-- altitude -----------------------------------------------------------------------------
local function alt_label(a, x, y, size, col)        -- 3400 as a large 3 and a small 4
    local h = U.round(math.abs(a) / 100)
    local big, small = math.floor(h / 10), h % 10
    G.text(small, x, y - 1, size * 0.8, col, G.JR)
    if big > 0 or a < 0 then G.text((a < 0 and "-" or "") .. (big > 0 and big or ""), x - size * 0.47, y, size, col, G.JR) end
end

local function altitude(D)
    local C, a = G.C, D.alt
    tape_back(376, right_edge)
    if not D.alt_ok then
        G.red_x(380, 120, 456, 266)
        G.text("ALT", 418, 193, 24, C.yellow)
        return
    end
    for k = math.ceil((a - 206) / 50), math.floor((a + 284) / 50) do
        local y = CY + (k * 50 - a) * FT
        if y > LO and y < HI then
            local x = right_edge(y)
            G.line(x - (k % 2 == 0 and 18 or 11), y, x - 1, y, C.white, 1.5)
            if k % 2 == 0 and y > LO + 8 and y < HI - 8 then alt_label(k * 50, x - 23, y, 22, C.white) end
        end
    end
    -- 6 second trend along the edge
    if D.vs_ok and math.abs(D.vs) >= 100 then
        local y0, y1 = CY, U.clamp(CY + D.vs / 10 * FT, LO, HI)
        local t = {}
        for i = 0, 8 do local y = y0 + (y1 - y0) * i / 8 t[#t + 1] = right_edge(y) - 21 t[#t + 1] = y end
        G.strip(C.magenta, 3, t)
    end
    -- selected altitude bug, parked at the end of the tape when out of range
    local y = U.clamp(CY + (D.alt_bug - a) * FT, LO + 12, HI - 12)
    local x, col = right_edge(y), al.state == "left" and C.yellow or C.cyan
    G.poly(col, { x - 12, y + 12, x, y + 12, x, y, x - 6, y })
    G.poly(col, { x - 12, y - 12, x, y - 12, x, y, x - 6, y })
    -- the pointer with its rolling tens
    G.poly(C.black, { 476, CY, 460, CY + 18, 460, CY - 18 })
    G.rect(372, CY - 18, 424, CY + 18, C.black)
    G.rect(424, CY - 32, 460, CY + 32, C.black)
    G.loop(C.white, 1.5, { 476, CY, 460, CY + 18, 460, CY + 32, 424, CY + 32, 424, CY + 18, 372, CY + 18, 372, CY - 18, 424, CY - 18,
        424, CY - 32, 460, CY - 32, 460, CY - 18 })
    local m = math.abs(a)
    local h = math.floor(m / 100)
    G.text(h % 10, 423, CY - 1, 25, C.white, G.JR)
    if h >= 10 or a < 0 then G.text((a < 0 and "-" or "") .. (h >= 10 and math.floor(h / 10) or ""), 408, CY, 31, C.white, G.JR) end
    drum(425, 459, CY - 30, CY + 30, m / 20 * (a < 0 and -1 or 1), 25, 25, C.white,
        function(i) return string.format("%02d", (math.abs(i) % 5) * 20) end)
end

local function vertical_speed(D)
    local C = G.C
    G.box(368, 137, 424, 163, C.dkgrey, C.white, 1.5)
    if not D.vs_ok then G.red_x(370, 139, 422, 161, 3) return end
    local k = U.round(D.vs / 100) / 10
    G.text(string.format("%.1f", math.abs(k)), 420, 150, 20, C.white, G.JR)
    if k ~= 0 then
        local s = k > 0 and 1 or -1
        G.line(378, 150 - 8 * s, 378, 150 + 2 * s, C.white, 2.5)
        G.poly(C.white, { 378, 150 + 9 * s, 372, 150 + 1 * s, 384, 150 + 1 * s })
    end
end

-- heading strip --------------------------------------------------------------------------
local CARD = { [0] = "N", [9] = "E", [18] = "S", [27] = "W" }
local function heading(D, nav)
    local C, K = G.C, 2.77
    G.rect(0, -4, 480, 54, C.rose)        -- a little past the edge, or a line of ground shows there
    if not nav.head then
        G.red_x(150, 4, 330, 50)
        G.text("HDG", CX, 27, 24, C.yellow)
        return
    end
    local h = nav.head
    for k = math.ceil((h - 70) / 5), math.floor((h + 70) / 5) do
        local x = CX + (k * 5 - h) * K
        G.line(x, 53, x, k % 2 == 0 and 38 or 44, C.white, 2)
        if k % 6 == 0 and math.abs(x - CX) < 150 then       -- whole numbers only at the round edge
            local n = (k / 2) % 36
            G.text(CARD[n] or n, x, 24, 21, C.white)
        end
    end
    local d = U.clamp(U.angdiff(D.hdg_bug, h), -62, 62)
    local x = CX + d * K
    G.poly(C.cyan, { x - 12, 42, x - 12, 54, x - 6, 54, x, 47 })
    G.poly(C.cyan, { x + 12, 42, x + 12, 54, x + 6, 54, x, 47 })
    local col = nav.track and C.gps or C.white
    G.poly(col, { CX, 48, CX - 8, 36, CX + 8, 36 })
    G.box(nav.track and 184 or 204, 5, 276, 36, C.black, C.white, 1.5)
    if nav.track then G.text("TRK", 189, 20, 16, C.white, G.JL) end
    G.text(string.format("%03d°", (U.round(h) - 1) % 360 + 1), 273, 20, 25, col, G.JR)
end

-- deviations, shared with the HSI pages --------------------------------------------------
-- hdef > 0: the course lies to the right. The bar turns its sense over by itself when
-- flying away from the course by more than 107 degrees (p. 41).
function A.lateral(D, nav, x0, y0, x1, y1)
    local C, n = G.C, D.nav
    local col = n.gps and C.gps or C.nav
    local cy = (y0 + y1) / 2
    G.box(x0, y0, x1, y1, C.shade, C.white, 1.5)
    G.text(n.mode or n.label, (x0 + 186) / 2 + 1, cy, 16, col)
    G.line(186, y0, 186, y1, C.white, 1.5)
    for _, k in ipairs({ -2, -1, 1, 2 }) do G.circle(CX + k * 21, cy, 4, C.white, 1.5, 12) end
    G.line(CX, y0, CX, y1, C.white, 1.5)
    if n.phase and x1 - 296 > 40 then G.text(n.phase, (296 + x1) / 2, cy, 14, col) end
    if not n.valid then return end
    local rev = nav.head and math.abs(U.angdiff(n.course, nav.head)) > 107 and -1 or 1
    local x = CX + U.clamp(D.hdef, -2.4, 2.4) * 21 * rev
    local up = (D.fromto == 2 and -1 or 1) * rev
    if D.fromto == 0 then G.poly(col, { x, cy + 9, x + 8, cy, x, cy - 9, x - 8, cy })
    else G.poly(col, { x, cy + 9 * up, x - 9, cy - 8 * up, x + 9, cy - 8 * up }) end
end

-- vdef > 0: the aircraft is above the path, so the diamond is low
function A.vertical(D, x0, x1, cy, dot, fill)
    local C, n = G.C, D.nav
    if not (n.vert or n.no_vert) then return end
    local cx, h = (x0 + x1) / 2, dot * 2.6
    G.box(x0, cy - h, x1, cy + h + 26, fill or C.shade, C.white, 1.5)
    G.line(x0, cy + h, x1, cy + h, C.white, 1.5)
    local col = n.gps and C.gps or C.nav
    G.text("G", cx, cy + h + 13, 19, col)
    if n.no_vert then
        for i = 1, #n.no_vert do
            G.text(n.no_vert:sub(i, i), cx, cy + (3 - i) * 21, 19, C.yellow)
        end
        return
    end
    for _, k in ipairs({ -2, -1, 1, 2 }) do G.circle(cx, cy + k * dot, 4.5, C.white, 1.5, 12) end
    G.line(x0, cy, x1, cy, C.white, 1.5)
    local y = cy - U.clamp(D.vdef, -2.4, 2.4) * dot
    G.poly(col, { cx, y + 10, cx + 10, y, cx, y - 10, cx - 10, y })
end

-- which heading a page may use: heading, GPS track (magnetometer failed) or none
function A.heading_source(u, D)
    if u.align > 0 then return {} end
    if D.hdg_ok then return { head = D.hdg } end
    if D.att_ok and D.gps_ok and D.gs > 5 then return { head = D.track, track = true } end
    return {}
end

-- the page -------------------------------------------------------------------------------
local function data_field(u, z, f, x0, y0, x1, y1, text, o)
    Menu.data_field(u, z, f, x0, y0, x1, y1, text, o)
end

function A.draw(u, z, D, flash)
    local C = G.C
    local ready = u.align <= 0
    if ready and D.att_ok then
        local terrain = Svt.active(u, D)
        local q = G.turned(CX, CY, -D.roll)
        attitude(D, terrain)
        if terrain then Svt.headings(D, q) end
        roll_scale(D)
        aircraft()
        if terrain then Svt.path(D, q) end
    else
        G.clear(C.black)
        if not ready then
            G.text("AHRS ALIGN", CX, 236, 26, C.white)
            G.text("KEEP WINGS LEVEL", CX, 204, 18, C.white)
        else
            G.red_x(120, 70, 360, 380, 6)
            G.box(168, 212, 312, 246, C.black)
            G.text("ATTITUDE", CX, 229, 26, C.yellow)
        end
    end
    airspeed(D)
    altitude(D)
    vertical_speed(D)
    local nav = A.heading_source(u, D)
    heading(D, nav)
    if opt.get("adi_dev") ~= 0 then
        A.lateral(D, nav, 134, 60, 346, 86)
        A.vertical(D, 340, 362, 194, 34)
    end
    if D.gps_ok then
        G.box(134, 90, 176, 122, C.black, C.edge, 1.5)
        G.text("GS", 155, 114, 13, C.white)
        G.text(U.round(D.gs), 155, 100, 17, C.white)
    end
    -- fields
    local F = u.field_by
    local bug = { border = true }
    if al.flash > 0 and not flash then bug.hide = true
    elseif al.state == "near" then bug.fill, bug.ink = C.white, C.black
    elseif al.state == "left" then bug.fill, bug.ink = C.black, C.yellow end
    data_field(u, z, F.alt_bug, 318, 327, 408, 363, string.format("%d", U.round(D.alt_bug)), bug)
    data_field(u, z, F.baro, 350, 56, 430, 92, A.baro_text(D))
    data_field(u, z, F.hdg_bug, 50, 56, 130, 92, F.hdg_bug.text())
end

function A.baro_text(D) return D.std and "STD" or string.format("%.2f", D.baro) end

return A
