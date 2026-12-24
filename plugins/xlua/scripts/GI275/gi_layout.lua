-- gi_layout.lua: which units are in the panel, together with the G5 mod when it is loaded.
-- The two scripts only meet in the G5's dataref laminar/g5/places (g5_panel.lua): six rows
-- of four integers: screen (1 PFD, 2 HSI, 0 empty), shown, x and y in mm.
local L = {}
local U, units, Panel
local ref, look_t = nil, 0
local seen = {}                 -- row -> what it was last frame
local HALF, G5 = 0.0413, { -0.0435, 0.0435, -0.0435, 0.0481 }      -- faces, m
local OVER, SETTLE_S = 0.005, 0.7

L.rows = nil                    -- row 0..5 -> { row, unit, shown, x, y }; nil without the G5 mod
L.LIST = {
    { id = "all", name = "All GI 275", gi = { adi = true, hsi = true, eis = true }, g5 = {} },
    { id = "g5s", name = "G5s + GI 275 EIS", gi = { eis = true }, g5 = { [0] = true, true } },
    { id = "pfd", name = "G5 PFD + GI 275 HSI, EIS", gi = { hsi = true, eis = true }, g5 = { [0] = true } },
    { id = "adi", name = "GI 275 ADI + G5 HSI + EIS", gi = { adi = true, eis = true }, g5 = { [1] = true } },
}

function L.init(util, unit_list, panel)
    U, units, Panel = util, unit_list, panel
    ref, look_t, seen, L.rows = nil, 0, {}, nil
    for _, u in ipairs(units) do u.hid = {} end         -- row -> screen of the G5s this unit covers
end

function L.needs_g5(l) return next(l.g5) ~= nil end

-- the G5's side ---------------------------------------------------------------------
local buf = {}
local function read_rows()
    local ok, n = pcall(XPLMGetDatavi, ref, buf, 0, 24)
    if not ok or type(n) ~= "number" or n < 8 then return nil end
    local t = {}
    for i = 0, math.floor(n / 4) - 1 do
        local s = buf[4 * i + 1]
        if s == 1 or s == 2 then
            t[i] = { row = i, unit = s, shown = buf[4 * i + 2] ~= 0, x = buf[4 * i + 3] / 1000, y = buf[4 * i + 4] / 1000 }
        end
    end
    return t
end

local function look(dt)
    look_t = look_t - dt
    -- either script may load first or be loaded again
    if look_t <= 0 then look_t = 2 ref = XPLMFindDataRef("laminar/g5/places") end
    if ref and not XPLMIsDataRefGood(ref) then ref = nil end
    L.rows = ref and read_rows() or nil
end

local function set_g5(r, on)
    if r.shown == on then return end
    pcall(XPLMSetDatavi, ref, { on and 1 or 0 }, r.row * 4 + 1, 1)
    r.shown = on
    seen[r.row] = { shown = on, x = r.x, y = r.y }       -- our own doing, not the pilot's
end

-- positions --------------------------------------------------------------------------
local function over_g5(u, r)
    return math.min(u.pos[1] + HALF, r.x + G5[2]) - math.max(u.pos[1] - HALF, r.x + G5[1]) > OVER
        and math.min(u.pos[2] + HALF, r.y + G5[4]) - math.max(u.pos[2] - HALF, r.y + G5[3]) > OVER
end

local function over_gi(a, b)
    return 2 * HALF - math.abs(a.pos[1] - b.pos[1]) > OVER and 2 * HALF - math.abs(a.pos[2] - b.pos[2]) > OVER
end

local function covered(r)
    for _, u in ipairs(units) do if u.on and over_g5(u, r) then return true end end
    for _, q in pairs(L.rows) do            -- another G5, a copy for example
        if q ~= r and q.shown and G5[2] - G5[1] - math.abs(q.x - r.x) > OVER and G5[4] - G5[3] - math.abs(q.y - r.y) > OVER then return true end
    end
    return false
end

-- bring back the G5s this unit hid, where nothing covers them any more
local function release(u)
    if not L.rows then return end                   -- when the G5 mod is back
    for row, screen in pairs(u.hid) do
        local r = L.rows[row]
        if not r or r.unit ~= screen or r.shown then u.hid[row] = nil
        elseif not covered(r) then u.hid[row] = nil set_g5(r, true) end
    end
    if not u.on then u.hid = {} end
end

local function off(u)
    u.on = false
    release(u)
end

-- a unit that was just shown or moved gets its position to itself
local function claim(u)
    for _, v in ipairs(units) do
        if v ~= u and v.on and over_gi(u, v) then off(v) end
    end
    for _, r in pairs(L.rows or {}) do
        if r.shown and over_g5(u, r) then
            u.hid[r.row] = r.unit
            set_g5(r, false)
        end
    end
end

function L.show(u, on)
    if on then u.on = true claim(u) else off(u) end
end

function L.moved(u)
    if u.on then claim(u) release(u) end
end

-- once per frame, before the units are drawn
function L.update(dt)
    look(dt)
    if not L.rows then seen = {} return end
    if not Panel.can_show() then return end
    for i = 0, 5 do
        local r, s = L.rows[i], seen[i]
        if r then
            local t = s and s.moving
            if s and (math.abs(r.x - s.x) > 0.0004 or math.abs(r.y - s.y) > 0.0004) then t = SETTLE_S
            elseif t then t = t - dt end
            local now = { shown = r.shown, x = r.x, y = r.y, moving = t and t > 0 and t or nil }
            seen[i] = now
            if r.shown and not now.moving then
                local pilot = s and (not s.shown or t ~= nil)        -- turned on or dragged here by the pilot
                for _, u in ipairs(units) do
                    if u.on and r.shown and not Panel.dragging(u) and over_g5(u, r) then
                        if pilot then u.hid[i] = nil off(u) else claim(u) end
                        Panel.changed()
                    end
                end
            end
        else seen[i] = nil end
    end
    for _, u in ipairs(units) do if not u.on and next(u.hid) then release(u) end end
end

-- layouts ------------------------------------------------------------------------------
local function at_home(u) return math.abs(u.pos[1] - u.home[1]) < 0.001 and math.abs(u.pos[2] - u.home[2]) < 0.001 end

function L.current()
    for _, l in ipairs(L.LIST) do
        local same = L.rows ~= nil or not L.needs_g5(l)
        for _, u in ipairs(units) do
            if u.on ~= (l.gi[u.key] or false) or u.on and not at_home(u) then same = false end
        end
        for i = 0, 1 do
            local r = L.rows and L.rows[i]
            if r and r.shown ~= (l.g5[i] or false) then same = false end
        end
        if same then return l end
    end
end

local function any_on()
    for _, u in ipairs(units) do if u.on then return true end end
end

local function arrange(gi, g5)          -- gi: key -> position or nil
    for _, u in ipairs(units) do if not gi[u.key] then off(u) end end
    for _, u in ipairs(units) do
        if gi[u.key] then
            u.on, u.pos = true, { unpack(gi[u.key]) }
            release(u)
        end
    end
    for _, u in ipairs(units) do if u.on then claim(u) end end
    for i = 0, 1 do
        local r = L.rows and L.rows[i]
        if r then set_g5(r, g5[i] and not covered(r) or false) end
    end
end

-- false: nothing to go back to
function L.pick(id)
    if id == "custom" then
        if L.current() == nil and any_on() then return false end
        local c = Panel.custom
        if not c then return false end
        arrange(c.gi, c.g5)
        return true
    end
    for _, l in ipairs(L.LIST) do
        if l.id == id and (L.rows or not L.needs_g5(l)) then
            if not L.current() and any_on() then        -- keep the pilot's own arrangement
                local c = { gi = {}, g5 = {} }
                for _, u in ipairs(units) do if u.on then c.gi[u.key] = { unpack(u.pos) } end end
                for i = 0, 1 do c.g5[i] = L.rows and L.rows[i] and L.rows[i].shown or false end
                Panel.custom = c
            end
            local gi = {}
            for _, u in ipairs(units) do if l.gi[u.key] then gi[u.key] = u.home end end
            arrange(gi, l.g5)
            return true
        end
    end
    return false
end

return L
