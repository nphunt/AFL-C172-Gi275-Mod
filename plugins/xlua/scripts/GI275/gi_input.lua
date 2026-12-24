-- gi_input.lua: touch gestures and both knobs of one unit (Pilot's Guide p. 4-8).
-- Touch areas come from the page as it was last drawn: { id, x0, y0, x1, y1,
-- tap = fn, hold = fn, drag = fn(x, y) }. Later entries lie on top.
local I = {}
local U, cfg, Sys, Menu, Sim
local SLOP = 8              -- a tap this close outside a button still counts

function I.init(util, config, sys, menu, sim) U, cfg, Sys, Menu, Sim = util, config, sys, menu, sim end

function I.new(u)
    u.inp = { turn = { small = 0, large = 0 }, shown = { small = 0, large = 0 }, push = 0, bar_t = 0, ccw = {} }
    u.page, u.field = 1, u.fields[1]
end

function I.reset(u)
    u.inp.touch, u.inp.push_t, u.pressed, u.mark = nil, nil, nil, nil
    u.inp.bar_t, u.page, u.field = 0, 1, u.fields[1]
    Menu.close(u)
end

local function find(u, x, y)
    local best, bd = nil, SLOP
    for i = #u.zones, 1, -1 do
        local z = u.zones[i]
        local dx, dy = math.max(z.x0 - x, 0, x - z.x1), math.max(z.y0 - y, 0, y - z.y1)
        local d = math.max(dx, dy)
        if d == 0 then return z end
        if d < bd then best, bd = z, d end
    end
    return best
end

-- touch -----------------------------------------------------------------------
function I.touch_down(u, x, y)
    if not Sys.is_on(u) then return end
    local z = find(u, x, y)
    u.inp.touch = { x = x, y = y, lx = x, ly = y, t = 0, zone = z }
    u.pressed = z and z.id
    u.mark = { x, y, 1.5 }
    if z and z.drag then z.drag(x, y) end
    u.dirty = true
end

function I.touch_move(u, x, y)
    local t = u.inp.touch
    if not t then return end
    t.lx, t.ly = x, y
    if t.done then return end
    if t.zone and t.zone.drag then t.zone.drag(x, y) u.dirty = true return end
    if math.abs(x - t.x) > cfg.tap_move or math.abs(y - t.y) > cfg.tap_move then
        t.moved, u.pressed, u.dirty = true, nil, true
    end
    if Menu.is_open(u) then
        if math.abs(x - t.x) >= 50 and Menu.scroll(u, x < t.x and 1 or -1) then t.x = x end
    elseif not u.st.countdown and t.y <= cfg.swipe_zone and y - t.y >= cfg.swipe_up then
        t.done = true
        Menu.open(u)
    end
end

function I.touch_up(u)
    local t = u.inp.touch
    u.inp.touch, u.pressed, u.dirty = nil, nil, true
    if t and not t.done and not t.moved and t.zone and t.zone.tap then t.zone.tap() end
end

function I.touch_cancel(u) u.inp.touch, u.pressed, u.dirty = nil, nil, true end

-- knobs -----------------------------------------------------------------------
local function change_page(u, n)
    local i = u.inp
    i.bar_t = 2.5
    u.startup = false
    if #u.pages < 2 then return end
    -- a fast counterclockwise turn jumps to the ADI page
    if n < 0 and u.adi_page then
        i.ccw[#i.ccw + 1] = { i.now or 0, -n }
        local sum = 0
        for _, e in ipairs(i.ccw) do if (i.now or 0) - e[1] <= 0.6 then sum = sum + e[2] end end
        if sum >= 4 then i.ccw = {} I.show_page(u, u.adi_page) return end
    end
    I.show_page(u, U.clamp(u.page + n, 1, #u.pages))
end

function I.show_page(u, n)
    local was = u.page
    u.page, u.dirty = n, true
    if n ~= was and u.on_page then u.on_page(u) end
end

function I.knob(u, which, n)
    local i = u.inp
    i.turn[which] = i.turn[which] + n / 20          -- 20 clicks per turn
    if not Sys.is_on(u) then return end
    u.dirty = true
    if u.st.countdown then u.dialog_sel = U.clamp((u.dialog_sel or 1) + n, 1, 2)
    elseif Menu.is_open(u) then Menu.knob(u, which, n)
    elseif which == "large" then change_page(u, n)
    elseif u.on_small then u.on_small(u, n)     -- pages with their own use for the small knob
    elseif u.field then u.field.turn(n) end
end

function I.push_down(u)
    local i = u.inp
    i.pushed = true
    if u.st.mode == "off" then Sys.power_on(u) u.dirty = true return end
    if Sys.is_on(u) then i.push_t = 0 end
end

function I.push_up(u)
    local i = u.inp
    local t = i.push_t
    i.pushed, i.push_t = false, nil
    if not t then return end
    u.dirty = true
    if u.st.countdown then
        if (u.dialog_sel or 1) == 1 then Sys.stay_on(u) else Sys.power_off(u) end
    elseif Menu.is_open(u) then Menu.push(u)
    elseif u.on_push then u.on_push(u)
    elseif u.field and u.field.sync then u.field.set(u.field.sync()) end
end

function I.push_cancel(u) u.inp.pushed, u.inp.push_t = false, nil end

-- every frame --------------------------------------------------------------------
function I.update(u, dt)
    local i = u.inp
    i.now = (i.now or 0) + dt
    while i.ccw[1] and i.now - i.ccw[1][1] > 0.6 do table.remove(i.ccw, 1) end
    local t = i.touch
    if t and not t.done and not t.moved then
        t.t = t.t + dt
        if t.t >= cfg.hold_s and t.zone and t.zone.hold then
            t.done, u.pressed, u.dirty = true, nil, true
            t.zone.hold()
        end
    end
    if i.push_t then
        i.push_t = i.push_t + dt
        if i.push_t >= cfg.hold_s and not u.st.countdown then
            i.push_t, u.dirty = nil, true
            if Menu.is_open(u) then Menu.close(u) else Menu.open(u) end
        end
    end
    if i.bar_t > 0 then
        i.bar_t = i.bar_t - dt
        if i.bar_t <= 0 then u.dirty = true end
    end
    if u.mark then
        u.mark[3] = u.mark[3] - dt
        if u.mark[3] <= 0 then u.mark, u.dirty = nil, true end
    end
    -- the 3D knobs follow in about a tenth of a second
    local k = math.min(1, dt * 18)
    for w, target in pairs(i.turn) do i.shown[w] = i.shown[w] + (target - i.shown[w]) * k end
    i.push = U.approach(i.push, i.pushed and 1 or 0, 12, dt)
end

function I.anim(u)
    local s = u.inp.shown
    return s.large % 1, s.small % 1, u.inp.push
end

return I
