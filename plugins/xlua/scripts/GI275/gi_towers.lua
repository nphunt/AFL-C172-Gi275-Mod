-- gi_towers.lua: the towers that stand up into our painted sky. X-Plane's own list of obstacles
-- (Resources/default data/DOF.DAT, the FAA's digital obstacle file) is read a piece per frame.
-- X-Plane draws everything in it that is higher than 70 ft; so do we.
local T = {}
local U, G
local PIECE = 128 * 1024                        -- bytes read per frame
local REACH, AGAIN = 0.35, 0.12                 -- degrees of latitude: how far around us, and when to look again
local FAR, MOST = 18500, 60                     -- meters, towers drawn at once
local MIN_AGL = 71
local DEG = 180 / math.pi

local file, failed, index, at, building, near, center, seen, wait

function T.init(util, gfx)
    U, G = util, gfx
    file, failed, index, at, building, near, center, seen, wait = nil, false, nil, 1, nil, {}, nil, {}, 0
end

function T.close()
    if file then file:close() file = nil end
    building, near, center, seen, wait = nil, {}, nil, {}, 0
end

local function digits(s, i, n)
    local v = 0
    for k = i, i + n - 1 do
        local b = s:byte(k)
        if not b or b < 48 or b > 57 then return nil end
        v = v * 10 + b - 48
    end
    return v
end

-- one piece: returns its corner cells (whole degrees) and adds what is close to us
local function take(s)
    local o, la0, la1, lo0, lo1 = 1, 99, -99, 999, -999
    local lat, lon = center[1], center[2]
    local narrow = math.max(0.1, math.cos(lat / DEG))
    while o <= #s do
        local e = s:find("\n", o, true) or #s + 1
        if e - o >= 94 and s:byte(o + 2) == 45 then
            local la, lo = digits(s, o + 35, 2), digits(s, o + 48, 3)
            if la and lo then
                local south, west = s:byte(o + 46) == 83, s:byte(o + 60) == 87
                local ca, co = south and -la - 1 or la, west and -lo - 1 or lo
                if ca < la0 then la0 = ca end
                if ca > la1 then la1 = ca end
                if co < lo0 then lo0 = co end
                if co > lo1 then lo1 = co end
                if math.abs(ca + 0.5 - lat) < 0.5 + REACH then
                    local am, as = digits(s, o + 38, 2), tonumber(s:sub(o + 41, o + 45))
                    local om, os = digits(s, o + 52, 2), tonumber(s:sub(o + 55, o + 59))
                    local agl, top = digits(s, o + 83, 5), tonumber(s:sub(o + 89, o + 93))
                    if am and as and om and os and agl and top and agl >= MIN_AGL then
                        la, lo = la + am / 60 + as / 3600, lo + om / 60 + os / 3600
                        if south then la = -la end
                        if west then lo = -lo end
                        if math.abs(la - lat) < REACH and math.abs(U.angdiff(lo, lon)) * narrow < REACH then
                            building[#building + 1] = { la, lo, top, agl }      -- degrees, feet
                        end
                    end
                end
            end
        end
        o = e + 1
    end
    return la0, la1, lo0, lo1
end

local function touches(b)
    local wide = REACH / math.max(0.1, math.cos(center[1] / DEG))
    return b[3] <= center[1] + REACH and b[4] + 1 >= center[1] - REACH and b[5] <= center[2] + wide and b[6] + 1 >= center[2] - wide
end

local function look(D)
    if not building then
        if center and math.abs(D.lat - center[1]) < AGAIN and math.abs(U.angdiff(D.lon, center[2])) * math.cos(D.lat / DEG) < AGAIN then return end
        if not file then
            local sys = XPLMGetSystemPath()
            local path = U.join(U.normalize_path(U.unwrap_string(type(sys) == "table" and sys.outSystemPath or sys)), "Resources/default data/DOF.DAT")
            local err
            file, err = io.open(path, "rb")
            if not file then error(err, 0) end
        end
        center, building = { D.lat, D.lon }, {}
        if not index or not index.done then index = {} file:seek("set", 0) end
        at = 1
    end
    if not index.done then                      -- the first time through: also note where each piece lies
        local from = file:seek()
        local s = file:read(PIECE)
        if s then
            s = s .. (file:read("*l") or "") .. "\n"
            local a, b, c, d = take(s)
            index[#index + 1] = { from, file:seek() - from, a, b, c, d }
            return
        end
        index.done = true
    else                                        -- later: only the pieces that touch our surroundings
        while index[at] and not touches(index[at]) do at = at + 1 end
        local b = index[at]
        if b then
            file:seek("set", b[1])
            take(file:read(b[2]) or "")
            at = at + 1
            return
        end
    end
    U.log(string.format("synthetic vision: %d towers around %.1f %.1f", #building, center[1], center[2]))
    near, building, wait = building, nil, 0
end

-- once per frame, never from a drawing callback
function T.update(D)
    if failed or not D.lat or not D.lon then return end
    local ok, err = pcall(look, D)
    if not ok then
        failed = true
        T.close()
        U.log("synthetic vision: no towers over the sky: " .. tostring(err))
        return
    end
    -- which ones could reach above the horizon: twice in a second is enough
    wait = wait - 1
    if wait > 0 then return end
    wait, seen = 15, {}
    local narrow = math.cos(D.lat / DEG)
    for _, t in ipairs(near) do
        if t[3] > D.alt - 300 then
            local n, e = (t[1] - D.lat) * 111120, U.angdiff(t[2], D.lon) * narrow * 111120
            local far = n * n + e * e
            if far < FAR * FAR then t.far = far seen[#seen + 1] = t end
        end
    end
    table.sort(seen, function(a, b) return a.far < b.far end)
    for i = #seen, MOST + 1, -1 do seen[i] = nil end
end

-- nose: true heading. edge(side): where our sky begins, degrees above the horizon, nil outside
-- the picture. spot: gi_svt's perspective. q: page position in the bank.
function T.draw(D, nose, edge, spot, q)
    local C, count = G.C, 0
    local narrow = math.cos(D.lat / DEG)
    for i = #seen, 1, -1 do                     -- the closest last
        local t = seen[i]
        local n, e = (t[1] - D.lat) * 111120, U.angdiff(t[2], D.lon) * narrow * 111120
        local far = math.max(30, math.sqrt(n * n + e * e))
        local side = U.angdiff(math.atan2(e, n) * DEG, nose)
        local low = edge(side)
        if low then
            local drop = far / 12742000 * DEG           -- the earth's curve
            local top = math.atan((t[3] - D.alt) * 0.3048 / far) * DEG - drop
            if top > low + 0.1 then
                local u, v = spot(side, top, D.pitch)
                local u0, v0 = spot(side, low, D.pitch)      -- down to the terrain's edge
                if u and u0 then
                    local w = U.clamp((v - v0) * 0.15, 2.5, 6)
                    local x, y = q(u, v)
                    local x1, y1 = q(u0 - w, v0)
                    local x2, y2 = q(u0 + w, v0)
                    local p = { x1, y1, x, y, x2, y2 }
                    G.poly(C.red, p)
                    G.loop(C.black, 1, p)
                    count = count + 1
                end
            end
        end
    end
    return count
end

return T
