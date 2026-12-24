-- gi_svt.lua: synthetic vision behind the ADI. X-Plane draws the terrain, runways, obstacles
-- and airport signs; the horizon headings and the flight path marker are ours.
-- Rules from the Pilot's Guide (Rev. A p. 186-189): needs attitude, heading and a GPS position,
-- otherwise it goes away. Not included: terrain alerts and traffic.
local S = {}
local U, G, opt, PPD, Towers
local svt, failed, drawn = nil, false, false

-- terrain 1, runways 2, obstacles 4, airport signs 32
local BASE, SIGNS = 1 + 2 + 4, 32
-- the center of the rectangle is the aircraft symbol: pixel (512, 465)
local L, T, R, B = 32, 930, 992, 0
local CX, CY = 240, 193
local DEG = 180 / math.pi
local FPM_MIN_KT = 30

-- the skyline: terrain heights on rays around the aircraft, so that our sky can be painted
-- over X-Plane's without covering the hills
local STEP = 3                                  -- degrees between rays
local FAR = { 0.4, 0.8, 1.3, 2, 3, 4, 5.5, 7.5, 10, 14, 19, 26, 36, 50 }         -- km
local VIEW = 14                                 -- rays each side of the nose
local probe, no_probe, rays, turn, last = nil, false, {}, 0, nil
local H, painted = {}, false

function S.init(util, gfx, options, ppd, towers)
    U, G, opt, PPD, Towers = util, gfx, options, ppd, towers
    Towers.init(U, G)
    svt, failed, drawn, painted = nil, false, false, false
    probe, no_probe, rays, turn, last = nil, false, {}, 0, nil
    for _, k in ipairs({ "local_x", "local_y", "local_z", "elevation" }) do H[k] = U.find("sim/flightmodel/position/" .. k) end
end

function S.destroy()
    if probe then pcall(XPLMDestroyProbe, probe) probe = nil end
    rays, last = {}, nil
    Towers.close()
    if svt then pcall(XPLMDestroySVTDisplay, svt) svt = nil end
end

local function fail(what, err)
    failed = true
    U.log("synthetic vision off: " .. what .. ": " .. tostring(err))
end

function S.available() return XPLMCreateSVTDisplay ~= nil and not failed end

-- once per frame, never from a drawing callback. scale: pixels per degree of the pitch ladder
local start
function S.update(wanted, scale, D)
    start(wanted, scale)
    if svt and D and (opt.get("svt_sky") ~= 0 or opt.get("svt_tint") > 0) and not no_probe then
        local ok, err = pcall(S.look, D)
        if not ok then
            no_probe, rays = true, {}
            U.log("synthetic vision: terrain heights not available, X-Plane's own sky stays: " .. tostring(err))
        end
        if ok and opt.get("svt_sky") ~= 0 and opt.get("svt_towers") ~= 0 then Towers.update(D) end
    end
end

local function true_heading(D) return D.hdg + U.angdiff(D.true_psi, D.mag_psi) end

-- two rays per frame: first those never measured, then the oldest
function S.look(D)
    if not probe then
        probe = XPLMCreateProbe(0)
        if probe == nil then error("no probe", 0) end
    end
    local x, y, z = U.getf(H.local_x, 0), U.getf(H.local_y, 0), U.getf(H.local_z, 0)
    -- a new place, or X-Plane moved the origin of its coordinates
    if last and math.abs(x - last[1]) + math.abs(z - last[2]) > 3000 then rays = {} end
    last = { x, z }
    turn = turn + 1
    local mid = U.round(true_heading(D) / STEP)
    for _ = 1, 2 do
        local pick, age
        for i = -VIEW, VIEW do
            local k = (mid + i) % (360 / STEP)
            local a = rays[k] and rays[k].turn or -1
            if not age or a < age then pick, age = k, a end
        end
        local e, n = math.sin(pick * STEP / DEG), math.cos(pick * STEP / DEG)
        local ray = { turn = turn }
        for _, km in ipairs(FAR) do
            -- the heights come back as a second result, not in the table that goes in
            local hit, info = XPLMProbeTerrainXYZ(probe, x + e * km * 1000, y, z - n * km * 1000, {})
            if hit == 0 then
                if type(info.locationY) ~= "number" then error("no height", 0) end
                ray[#ray + 1] = { info.locationX, info.locationY, info.locationZ }
            end
        end
        rays[pick] = ray
    end
end

start = function(wanted, scale)
    if not wanted then S.destroy() drawn = false return end
    if svt or failed then return end
    if not (XPLMCreateSVTDisplay and XPLMSVTDisplayDrawIn) then fail("start", "this X-Plane or xLua does not have it") return end
    local ok, h = pcall(XPLMCreateSVTDisplay, { pilotIndex = 0, pixelsPerDegree = scale })
    if ok and h ~= nil then svt = h U.log("synthetic vision on") else fail("start", h) end
end

-- D holds this unit's failure flags (Fail.flags)
function S.active(u, D)
    return svt ~= nil and not failed and u.align <= 0 and D.att_ok and D.hdg_ok and D.alt_ok and D.gps_ok or false
end

-- X-Plane's picture sits svt_trim degrees too high on the display (6.3, measured on a cockpit
-- picture over flat land). So it is told an attitude that puts its horizon line exactly on
-- ours, at any pitch and bank; the heading makes up for the sideways part in a bank.
local function aim(D)
    local t, b = math.tan(opt.get("svt_trim") / DEG), D.roll / DEG
    local p = math.atan(math.tan(D.pitch / DEG) + t * math.cos(b))
    return p * DEG, D.roll, (D.hdg + math.atan(t * math.sin(b) * math.cos(p)) * DEG) % 360
end
S.aim = aim

-- over the blue and brown, which stay visible until the terrain has loaded
function S.draw(D)
    local pitch, roll, hdg = aim(D)
    local own = { pitchDeg = pitch, rollDeg = roll, headingMagDeg = hdg, magVarDeg = D.mag_var, indicatedAltFt = D.alt,
        baroSettingInHg = D.baro, hsiSource = D.src, hdefDots = D.hdef, vdefDots = D.vdef }
    G.clip(0, -39.5, G.W, G.H)
    local layers = BASE + (opt.get("svt_signs") ~= 0 and SIGNS or 0)
    local ok, err = pcall(XPLMSVTDisplayDrawIn, svt, layers, L, T, R, B, own)
    -- never a second time with only towers and signs: X-Plane fills the rest with its sky, ground included
    if ok then S.paint(D) end
    G.unclip()
    if not ok then fail("drawing", err) return end
    if not drawn then
        drawn = true
        U.log(string.format("synthetic vision drawn: pitch %.1f roll %.1f heading %.1f true %.1f variation %.1f altitude %.0f",
            D.pitch, D.roll, D.hdg, D.true_psi, D.mag_var, D.alt))
    end
end

-- Where a direction lies on the display before the bank is applied, page units right and up of
-- the aircraft symbol. X-Plane's view is a perspective: further out a degree takes more room.
-- side: degrees right of the nose, up: degrees above the horizon. nil behind the aircraft.
local function spot(side, up, pitch)
    local a, e, p = side / DEG, up / DEG, pitch / DEG
    local x, y, z = math.cos(e) * math.sin(a), math.sin(e), math.cos(e) * math.cos(a)
    local ahead = z * math.cos(p) + y * math.sin(p)
    if ahead < 0.2 then return nil end
    return x / ahead * DEG * PPD, (y * math.cos(p) - z * math.sin(p)) / ahead * DEG * PPD
end
S.spot = spot

-- height of the skyline on ray k, degrees above the horizon; nil if not measured yet
local function skyline(k, x, eye, z)
    local ray = rays[k % (360 / STEP)]
    if not ray then return nil end
    local top = 0
    for _, p in ipairs(ray) do
        local far = math.sqrt((p[1] - x) ^ 2 + (p[3] - z) ^ 2)
        if far > 50 then top = math.max(top, math.atan((p[2] - eye) / far) * DEG) end
    end
    return top
end

-- our sky above the skyline, a brown tint below it. A peak between two rays or two steps may
-- stand higher than measured: each column takes its neighbors' height too, and a little more.
function S.paint(D)
    local tint = opt.get("svt_tint") / 100
    if no_probe or not probe or opt.get("svt_sky") == 0 and tint <= 0 or math.abs(D.pitch) > 35 then return false end
    local x, z = U.getf(H.local_x, 0), U.getf(H.local_z, 0)
    -- X-Plane draws the terrain as seen from the indicated altitude
    local eye = U.getf(H.local_y, 0) + D.alt * 0.3048 - U.getf(H.elevation, 0)
    local nose = true_heading(D)
    local mid, tops = U.round(nose / STEP), {}
    for i = -VIEW, VIEW do
        tops[i] = skyline(mid + i, x, eye, z)
        if not tops[i] then return false end            -- X-Plane's sky for a moment
    end
    local q = G.turned(CX, CY, -D.roll)
    local cols, edges = {}, {}
    for i = 1 - VIEW, VIEW - 1 do
        local side = U.angdiff((mid + i) * STEP, nose)
        local top = math.max(tops[i - 1], tops[i], tops[i + 1])
        edges[i] = top + 0.15
        local u, v = spot(side, top + 0.15, D.pitch)
        local _, w = spot(side, top + 0.4, D.pitch)
        if u and w then cols[#cols + 1] = { u, v, w } end
    end
    if #cols < 2 then return false end
    table.insert(cols, 1, { -900, cols[1][2], cols[1][3] })
    cols[#cols + 1] = { 900, cols[#cols][2], cols[#cols][3] }
    local C = G.C
    for i = 1, #cols - 1 do
        local a, b = cols[i], cols[i + 1]
        if tint > 0 then G.poly(S.tint_color(tint), G.map(q, { a[1], -900, a[1], a[2], b[1], b[2], b[1], -900 })) end
        if opt.get("svt_sky") ~= 0 then
            G.poly(C.haze, G.map(q, { a[1], a[2], a[1], a[3], b[1], b[3], b[1], b[2] }))
            G.poly(C.sky, G.map(q, { a[1], a[3], a[1], 900, b[1] + 0.3, 900, b[1] + 0.3, b[3] }))
        end
    end
    if opt.get("svt_sky") ~= 0 and opt.get("svt_towers") ~= 0 then
        Towers.draw(D, nose, function(side)
            local i = (nose + side) / STEP - U.round(nose / STEP)
            local a = math.floor(i)
            local lo, hi = edges[a], edges[a + 1]
            return lo and hi and lo + (hi - lo) * (i - a)
        end, spot, q)
    end
    if not painted then
        painted = true
        local top = 0
        for _, t in pairs(tops) do top = math.max(top, t) end
        U.log(string.format("synthetic vision: own sky painted, highest terrain ahead %.1f deg, seen from %.0f ft", top, D.alt))
    end
    return true
end

local tint_was, tint_col
function S.tint_color(a)
    if tint_was ~= a then tint_was, tint_col = a, XPLMMakeColor(0x5C / 255, 0x37 / 255, 0x06 / 255, a) end
    return tint_col
end

-- the zero-pitch line's own compass: a tick every 10 degrees, a number every 30
function S.headings(D, q)
    if opt.get("svt_headings") == 0 then return end
    local C = G.C
    for k = math.ceil((D.hdg - 40) / 10), math.floor((D.hdg + 40) / 10) do
        local u, v = spot(k * 10 - D.hdg, 0, D.pitch)
        if u then
            local x, y = q(u, v)
            -- clear of the tapes, the boxes below them and the bank scale
            if x > 112 and x < 368 and y > 62 and y < 345 then
                local x1, y1 = q(u, v + 7)
                G.line(x, y, x1, y1, C.black, 4)
                G.line(x, y, x1, y1, C.white, 2)
                if k % 3 == 0 then
                    local s = string.format("%03d", (k * 10 - 1) % 360 + 1)
                    local tx, ty = q(u, v + 17)
                    G.text_rot(s, tx + 1, ty - 1, 16, C.black, -D.roll)
                    G.text_rot(s, tx, ty, 16, C.white, -D.roll)
                end
            end
        end
    end
end

-- where the aircraft is going: green circle with wings and a fin
function S.path(D, q)
    if D.gs < FPM_MIN_KT or not D.vs_ok then return end
    local climb = math.atan(D.vs / (D.gs * 101.2686)) * DEG             -- ft/min over ft/min
    local u, v = spot(U.clamp(U.angdiff(D.track, D.hdg), -60, 60), climb, D.pitch)
    if not u then return end
    local x, y = q(u, v)
    x, y = U.clamp(x, 122, 358), U.clamp(y, 100, 322)             -- waits at the edge, like the bugs
    local C = G.C
    for i = 1, 2 do
        local col, w = i == 1 and C.black or C.green, i == 1 and 5 or 2.5
        G.circle(x, y, 8, col, w, 20)
        G.line(x - 20, y, x - 8, y, col, w)
        G.line(x + 8, y, x + 20, y, col, w)
        G.line(x, y + 8, x, y + 17, col, w)
    end
end

return S
