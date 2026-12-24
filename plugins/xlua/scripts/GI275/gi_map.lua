-- gi_map.lua: the first map (Pilot's Guide p. 89-90): aircraft, range ring, active leg and
-- the waypoints that follow. No terrain, airspace or airports yet.
local M = {}
local G, U, opt
local CX, CY, RING = 240, 193, 150
M.RANGES = { 1, 2, 5, 10, 20, 40, 80, 160 }

function M.init(gfx, util, options) G, U, opt = gfx, util, options end
function M.range() return M.RANGES[U.clamp(U.round(opt.get("map_range")), 1, #M.RANGES)] end
function M.ring_shown() M.ring_t = 5 end        -- seconds; it fades unless set to always on

-- X-Plane's binding may hand numbers and strings back directly or in a table
local function plain(v)
    if type(v) == "table" then v = v[1] ~= nil and v[1] or v[0] end
    return v
end
local plan, plan_t = {}, -10

-- the flight plan, read twice a second: position and name of each waypoint
local function read_plan()
    local t = {}
    if not XPLMCountFMSFlightPlanEntries then return t end
    local n = plain(XPLMCountFMSFlightPlanEntries(0)) or 0
    t.dest = plain(XPLMGetDestinationFMSFlightPlanEntry(0)) or 0
    for i = math.max(0, t.dest - 1), math.min(n - 1, t.dest + 11) do
        local e = XPLMGetFMSFlightPlanEntryInfo(0, i)
        if type(e) ~= "table" then break end
        local lat, lon = tonumber(tostring(plain(e.outLat))), tonumber(tostring(plain(e.outLon)))
        if lat and lon and (lat ~= 0 or lon ~= 0) then
            t[#t + 1] = { i = i, lat = lat, lon = lon, id = tostring(plain(e.outID) or "") }
        end
    end
    return t
end

function M.update(dt)
    M.ring_t = math.max(0, (M.ring_t or 0) - dt)
    plan_t = plan_t + dt
    if plan_t < 0.5 and plan_t >= 0 then return end
    plan_t = 0
    local ok, t = pcall(read_plan)
    if ok then plan = t
    else
        plan = {}
        if not M.told then M.told = true U.log("map: cannot read the flight plan: " .. tostring(t)) end
    end
end
function M.plan() return plan end

local function waypoint(x, y, id, col)
    local C = G.C
    G.poly(C.black, { x, y + 8, x + 8, y, x, y - 8, x - 8, y })
    G.loop(col, 2, { x, y + 7, x + 7, y, x, y - 7, x - 7, y })
    if id and id ~= "" then G.text(id, x, y + 17, 16, col) end
end

function M.draw(D, head)
    local C = G.C
    local k = RING / M.range()                      -- page units per nautical mile
    local var = U.angdiff(D.true_psi, D.mag_psi)    -- true minus magnetic
    -- page position of a place, heading up on a flat map around the aircraft
    local q = G.turned(CX, CY, -(head + var))
    local function place(w)
        local e = U.angdiff(w.lon, D.lon) * 60 * math.cos(math.rad(D.lat))
        return q(e * k, (w.lat - D.lat) * 60 * k)
    end
    if M.ring_t > 0 or opt.get("map_ring") ~= 0 then G.circle(CX, CY, RING, C.white, 1.5) end
    local px, py, pi
    for _, w in ipairs(plan) do
        local x, y = place(w)
        if px and math.abs(px) + math.abs(py) < 20000 and math.abs(x) + math.abs(y) < 20000 then
            local active = w.i == plan.dest
            G.line(px, py, x, y, active and C.gps or C.white, active and 4 or 2.5)
        end
        px, py, pi = x, y, w.i
    end
    local drawn = false
    for _, w in ipairs(plan) do
        local x, y = place(w)
        if w.i >= plan.dest and (x - CX) ^ 2 + (y - CY) ^ 2 < 190 ^ 2 then
            waypoint(x, y, w.id, w.i == plan.dest and C.gps or C.white)
        end
        drawn = drawn or w.i == plan.dest
    end
    -- without a readable plan the GPS still gives the bearing and distance of the active point
    if not drawn and D.gps_wpt then
        local a = math.rad(D.gps_brg - head)
        local r = D.gps_dme * k
        local x, y = CX + r * math.sin(a), CY + r * math.cos(a)
        if r < 20000 then
            local b = math.rad(D.gps_dtk - head)
            G.line(x - 600 * math.sin(b), y - 600 * math.cos(b), x, y, C.gps, 4)
            if r < 190 then waypoint(x, y, D.gps_name, C.gps) end
        end
    end
end

return M
