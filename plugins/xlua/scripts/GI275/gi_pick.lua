-- gi_pick.lua: mouse on the GI 275s in the 3D cockpit.
-- X-Plane never reports clicks on an instance's screen (tested in Phase 0), so an
-- invisible window lies over each unit and the mouse ray is worked out here.
-- The camera code is from g5_pick.lua (Eric Xu / Laminar Research, see LICENSE):
-- it follows the drawn frame, which keeps clicks accurate in turbulence and climbs.
-- Limits: 3D cockpit view only, no VR controllers.
local P = {}
local U, cfg, units, Panel, Input, Perf
local log = function() end
local dr, enabled, held = {}, false, nil

local sin, cos, rad, tan = math.sin, math.cos, math.rad, math.tan

local function rot_x(v, a) local c, s = cos(a), sin(a); return { v[1], v[2] * c - v[3] * s, v[2] * s + v[3] * c } end
local function rot_y(v, a) local c, s = cos(a), sin(a); return { v[1] * c + v[3] * s, v[2], -v[1] * s + v[3] * c } end
local function rot_z(v, a) local c, s = cos(a), sin(a); return { v[1] * c - v[2] * s, v[1] * s + v[2] * c, v[3] } end

-- X-Plane heading/pitch/roll (deg) -> rotation of a vector from the rotated
-- frame into the parent frame; inverse undoes it. Same convention for the
-- pilot's head and for attached objects (heading CW, pitch up, roll right).
local function to_parent(v, psi, the, phi) return rot_y(rot_x(rot_z(v, -rad(phi)), rad(the)), -rad(psi)) end
local function to_child(v, psi, the, phi) return rot_z(rot_x(rot_y(v, rad(psi)), -rad(the)), rad(phi)) end

local function sub(a, b) return { a[1] - b[1], a[2] - b[2], a[3] - b[3] } end
local function add(a, b) return { a[1] + b[1], a[2] + b[2], a[3] + b[3] } end
local function cross(a, b) return { a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1] } end
local function dot(a, b) return a[1] * b[1] + a[2] * b[2] + a[3] * b[3] end

local function find(name)
    local h = XPLMFindDataRef(name)
    if h == nil then log("pick: dataref not found: " .. name) end
    return h
end


local cam = { ok = false }
local proj_m = {}

-- The camera of the last frame drawn (CG frame), read in a window's draw
-- callback: pos, axes, projection, t (XPLMGetElapsedTime, s).
local drawn = { t = nil }
-- Older than this (no window drawn for a while): the head and the flight loop.
local DRAWN_MAX_AGE_S = 0.25
-- A drawn camera this far from the pilot's head is not the cockpit's (a G-load
-- or head-tracking move is centimetres).
local DRAWN_MAX_OFF_M = 0.5
-- Older than DRAWN_MAX_AGE_S but younger than this: the head plus the last
-- drawn offset from it (windows that step aside stop the readings, and a jump
-- back to the head would move the outline).
local DRAWN_HOLD_S = 2
-- panel: largest time difference between the drawn view and the aircraft position
local LAG_MAX_S = 0.25
-- Added for the GI 275: the aircraft's last positions. The drawn view belongs to one
-- of them, and picking it leaves the real head movement alone. Taking out everything
-- along the velocity (below, the G5's way) also removes the fore-aft part of a shake:
-- up to 8 mm on the screen in the climb test. That stays as the fallback.
local HISTORY_MIN_MS, HISTORY_MAX_OFF_M = 10, 0.06
local past = {}
local function note_position()
    if not (dr.lx and dr.ly and dr.lz) then return end
    local getd = XPLMGetDatad or XPLMGetDataf
    local x, y, z = getd(dr.lx), getd(dr.ly), getd(dr.lz)
    local a = past[1]
    if a and a[1] == x and a[2] == y and a[3] == z then return end
    table.insert(past, 1, { x, y, z })
    past[5] = nil
end
-- the aircraft matrix and the head agree about the eye to within this, or its position is not used
local EYE_MAX_OFF_M = 0.06
local noted = nil
local trace = { history = 0, raw = 0, lag = 0, speed = 0, shift = 0, view = "none", tilt = 0, turn = 0, eye = -1 }     -- for the click log

local inside_view, hit_any

local function num(x) return tonumber(tostring(x)) or 0 end

local function now() return XPLMGetElapsedTime and num(XPLMGetElapsedTime()) or nil end

local function bounds()
    local b = XPLMGetScreenBoundsGlobal()
    if type(b) == "table" then
        return num(b.outLeft or b[1]), num(b.outTop or b[2]), num(b.outRight or b[3]), num(b.outBottom or b[4])
    end
    return 0, 0, 0, 0
end

-- mouse in global boxels, or nil
local function mouse_xy()
    if not XPLMGetMouseLocationGlobal then return nil end
    local m = XPLMGetMouseLocationGlobal()
    if type(m) ~= "table" then return nil end
    return num(m.outX or m[1]), num(m.outY or m[2])
end

-- The screen bounds taken for the 3D view fit X-Plane's window: false when they
-- do not (more than 2 % apart in shape: a multi-monitor or an odd windowed /
-- high-DPI layout, where the mouse ray would miss the unit).
local view_fits = nil

-- The projection X-Plane really used for the last 3D frame. It includes the
-- mouse-wheel zoom, which field_of_view_deg does not (zoomed 72.5 deg showed
-- as 38 deg). OpenGL column-major. All of the screen part is kept, { xx, xy, yx, yy, x0, y0 }:
-- a monitor offset that rolls the picture mixes across and up. nil if not readable.
local function read_projection()
    local m = proj_m
    local ok = dr.proj and XPLMGetDatavf(dr.proj, m, 0, 16) == 16
        and m[1] and m[6] and m[11] and m[11] < 0 and math.abs(m[1] * m[6] - m[2] * m[5]) > 0.0025
    if not ok then return nil end
    return { m[1], m[5], m[2], m[6], -m[9], -m[10] }
end

-- The view X-Plane really drew with, as the camera's axes in the aircraft frame.
-- XPRealistic (and multi-monitor set-ups) tilt the picture with X-Plane's monitor
-- offsets, field_of_view_roll / vertical / horizontal_deg. The view angles below may
-- not contain them, the matrices do. m is column-major, eye = m * point.
local MIN_COS = cos(rad(35))            -- further from the view angles than this: not the cockpit's view
local view_m = {}
local function read_view(h, ref, turn)
    local m = view_m
    if not h or XPLMGetDatavf(h, m, 0, 16) ~= 16 then return nil end
    for k = 1, 16 do if not m[k] or m[k] ~= m[k] then return nil end end
    local rows = { { m[1], m[5], m[9] }, { m[2], m[6], m[10] }, { m[3], m[7], m[11] } }
    for k = 1, 3 do
        if math.abs(dot(rows[k], rows[k]) - 1) > 0.02 or math.abs(dot(rows[k], rows[k % 3 + 1])) > 0.02 then return nil end
    end
    local eye = {}
    for k = 1, 3 do eye[k] = -(rows[1][k] * m[13] + rows[2][k] * m[14] + rows[3][k] * m[15]) end
    if turn then for k = 1, 3 do rows[k] = turn(rows[k]) end end
    for k = 1, 3 do if dot(rows[k], ref[k]) < MIN_COS then return nil end end
    return rows, eye
end

-- panel: the 3D cockpit, also while a camera plugin runs it under another view
-- number (1000 .. 1003 are the 2D panel and the forward views without a cockpit)
function inside_view()
    local vt = XPLMGetDatai(dr.view_type)
    if vt == 1026 then return true end
    return dr.external ~= nil and XPLMGetDatai(dr.external) == 0 and (vt < 1000 or vt > 1003) and vt ~= 1023 and vt ~= 1024
end

local function update_camera()
    cam.ok = false
    if not inside_view() then return end          -- 3D cockpit only
    if dr.vr and XPLMGetDatai(dr.vr) ~= 0 then return end
    local l, t, r, b = bounds()
    if r - l < 10 or t - b < 10 then return end
    local ww, wh = XPLMGetDatai(dr.win_w), XPLMGetDatai(dr.win_h)
    local fits = not (ww > 0 and wh > 0) or math.abs((r - l) / (t - b) / (ww / wh) - 1) <= 0.02
    if fits ~= view_fits then
        view_fits = fits
        log(string.format("pick: screen %.0f x %.0f, X-Plane window %.0f x %.0f px: %s", r - l, t - b, ww, wh,
            fits and "3D clicks on" or "not the same shape, 3D clicks off (the popup and the commands still work)"))
    end
    if not fits then return end
    local aspect = (ww > 0 and wh > 0) and (ww / wh) or ((r - l) / (t - b))
    cam.l, cam.t, cam.r, cam.b = l, t, r, b
    cam.p = read_projection()
    if not cam.p then
        local h = 1 / tan(rad(XPLMGetDataf(dr.fov) * 0.5))
        -- frustum shift, 1 = one screen width
        cam.p = { h, 0, 0, h * aspect, XPLMGetDataf(dr.fov_hr) * 2, XPLMGetDataf(dr.fov_vr) * 2 }
    end
    -- the reading from the last drawn frame, when it is fresh
    local tn = now()
    if drawn.t and tn and tn >= drawn.t and tn - drawn.t <= DRAWN_MAX_AGE_S then
        cam.pos, cam.ax_r, cam.ax_u, cam.ax_b = drawn.pos, drawn.ax_r, drawn.ax_u, drawn.ax_b
        cam.p = drawn.p or cam.p
        cam.ok = true
        return
    end
    -- position: the pilot's head in the aircraft frame (without the G-loaded
    -- camera's movement), plus the last drawn offset for a while
    cam.pos = { XPLMGetDataf(dr.hx), XPLMGetDataf(dr.hy), XPLMGetDataf(dr.hz) }
    if drawn.off and tn and tn >= drawn.t and tn - drawn.t <= DRAWN_HOLD_S then
        cam.pos = add(cam.pos, drawn.off)
    end
    -- orientation: the camera X-Plane really rendered (world view angles, which
    -- include the aircraft attitude), brought into the aircraft frame. The head
    -- angles alone were off by ~25 px at large head yaw with the aircraft pitched.
    local vh, vp, vr = XPLMGetDataf(dr.vhdg), XPLMGetDataf(dr.vpitch), XPLMGetDataf(dr.vroll)
    local ah, ap, ar = XPLMGetDataf(dr.apsi), XPLMGetDataf(dr.athe), XPLMGetDataf(dr.aphi)
    local function axis(v) return to_child(to_parent(v, vh, vp, vr), ah, ap, ar) end
    cam.ax_r, cam.ax_u, cam.ax_b = axis({ 1, 0, 0 }), axis({ 0, 1, 0 }), axis({ 0, 0, 1 })
    cam.ok = true
end

-- In a window's draw callback: the camera of the frame on screen. The view
-- angles and the attitude of the same frame give the axes, and the projection
-- of the same frame goes with them (a zoom in progress). Position: view_x/y/z
-- minus local_x/y/z turned into the aircraft frame (the head moved by the
-- G-loaded camera, head tracking, a view change on its way); the pilot's head
-- (exact) when that is within twice the float step of view_x/y/z (millimetres
-- far from the local origin) or not the cockpit camera.
local function capture_camera()
    if not inside_view() then return end
    note_position()
    local t = now()
    if not t then return end
    local vh, vp, vr = XPLMGetDataf(dr.vhdg), XPLMGetDataf(dr.vpitch), XPLMGetDataf(dr.vroll)
    local ah, ap, ar = XPLMGetDataf(dr.apsi), XPLMGetDataf(dr.athe), XPLMGetDataf(dr.aphi)
    local function axis(v) return to_child(to_parent(v, vh, vp, vr), ah, ap, ar) end
    local head = { XPLMGetDataf(dr.hx), XPLMGetDataf(dr.hy), XPLMGetDataf(dr.hz) }
    local pos = head
    if dr.vx and dr.vy and dr.vz and dr.lx and dr.ly and dr.lz then
        local vx, vy, vz = XPLMGetDataf(dr.vx), XPLMGetDataf(dr.vy), XPLMGetDataf(dr.vz)
        -- local_x/y/z as doubles (a float drops millimetres)
        local getd = XPLMGetDatad or XPLMGetDataf
        local p = to_child({ vx - getd(dr.lx), vy - getd(dr.ly), vz - getd(dr.lz) }, ah, ap, ar)
        local off = sub(p, head)
        -- panel: the drawn view and the aircraft position can belong to different
        -- frames. At 70 kt that is 0.3 - 1.2 m, which moved the click areas off the
        -- controls in flight. That error lies along the velocity: take it out.
        trace.raw, trace.lag, trace.speed = math.sqrt(dot(off, off)), 0, 0
        if dr.vel_x and dr.vel_y and dr.vel_z then
            local v = to_child({ XPLMGetDataf(dr.vel_x), XPLMGetDataf(dr.vel_y), XPLMGetDataf(dr.vel_z) }, ah, ap, ar)
            local vv = dot(v, v)
            local best, bd = nil, HISTORY_MAX_OFF_M
            trace.history = 0
            if vv > HISTORY_MIN_MS * HISTORY_MIN_MS then
                for _, q in ipairs(past) do
                    local e = sub(to_child({ vx - q[1], vy - q[2], vz - q[3] }, ah, ap, ar), head)
                    local len = math.sqrt(dot(e, e))
                    if len < bd then best, bd = e, len end
                end
            end
            if best then
                off, p = best, add(head, best)
                trace.history, trace.speed = 1, math.sqrt(vv)
            elseif vv > 0.1 then
                local lag = math.max(-LAG_MAX_S, math.min(LAG_MAX_S, dot(off, v) / vv))
                off = { off[1] - lag * v[1], off[2] - lag * v[2], off[3] - lag * v[3] }
                p = add(head, off)
                trace.lag, trace.speed = lag, math.sqrt(vv)
            end
        end
        local d = math.sqrt(dot(off, off))
        trace.shift = d
        local step = math.max(math.abs(vx), math.abs(vy), math.abs(vz)) / 8388608      -- 2^-23
        if d > 2 * step and d <= DRAWN_MAX_OFF_M then
            pos = p
            if not drawn.moved then
                drawn.moved = true
                log(string.format("pick: camera from the drawn view (%.0f mm from the pilot's head)", d * 1000))
            end
        end
    end
    -- the aircraft's own matrix first: the view and the attitude in it are of one frame
    local ax = { axis({ 1, 0, 0 }), axis({ 0, 1, 0 }), axis({ 0, 0, 1 }) }
    local rows, eye = read_view(dr.m_acf, ax)
    trace.view, trace.eye = "acf", -1
    if rows then
        -- its position too, unless its origin is not the one the head is measured from
        local e = sub(eye, pos)
        local len = math.sqrt(dot(e, e))
        trace.eye = len
        if len <= EYE_MAX_OFF_M then pos = eye end
    else
        rows, trace.view = read_view(dr.m_world, ax, function(v) return to_child(v, ah, ap, ar) end), "world"
        if not rows then rows, trace.view = ax, "angles" end
    end
    trace.tilt = math.deg(math.acos(math.max(-1, math.min(1, dot(rows[2], ax[2])))))
    trace.turn = math.deg(math.acos(math.max(-1, math.min(1, dot(rows[3], ax[3])))))
    if noted ~= trace.view then
        noted = trace.view
        log("pick: view from " .. (noted == "acf" and "X-Plane's aircraft matrix" or noted == "world" and "X-Plane's world matrix" or "the view angles"))
    end
    drawn.off = sub(pos, head)
    drawn.pos, drawn.t = pos, t
    drawn.ax_r, drawn.ax_u, drawn.ax_b = rows[1], rows[2], rows[3]
    drawn.p = read_projection()
    -- the clicks that come before the next flight loop
    if cam.ok then
        cam.pos, cam.ax_r, cam.ax_u, cam.ax_b = drawn.pos, drawn.ax_r, drawn.ax_u, drawn.ax_b
        cam.p = drawn.p or cam.p
    end
end

-- CG-frame vector -> camera frame (x right, y up, z toward the viewer)
local function cam_local(v)
    return { dot(v, cam.ax_r), dot(v, cam.ax_u), dot(v, cam.ax_b) }
end

-- CG-frame point -> global boxels, or nil if behind the camera
local function project(p)
    local c = cam_local(sub(p, cam.pos))
    if c[3] > -1e-4 then return nil end
    local a, b, m = c[1] / -c[3], c[2] / -c[3], cam.p
    local nx, ny = m[1] * a + m[2] * b + m[5], m[3] * a + m[4] * b + m[6]
    return cam.l + (nx * 0.5 + 0.5) * (cam.r - cam.l), cam.b + (ny * 0.5 + 0.5) * (cam.t - cam.b)
end

-- global boxels -> ray (origin, dir) in the CG frame
local function mouse_ray(x, y, c)
    c = c or cam
    local m = c.p
    local nx = ((x - c.l) / (c.r - c.l)) * 2 - 1 - m[5]
    local ny = ((y - c.b) / (c.t - c.b)) * 2 - 1 - m[6]
    local q = m[1] * m[4] - m[2] * m[3]
    local a, b = (nx * m[4] - ny * m[2]) / q, (ny * m[1] - nx * m[3]) / q
    local d = {}
    for k = 1, 3 do d[k] = a * c.ax_r[k] + b * c.ax_u[k] - c.ax_b[k] end
    return c.pos, d
end

-- A touch keeps the view it began with: the finger is the mouse, and a shaking head
-- must not turn a tap into a swipe.
local function freeze()
    return { pos = cam.pos, ax_r = cam.ax_r, ax_u = cam.ax_u, ax_b = cam.ax_b, p = cam.p, l = cam.l, r = cam.r, b = cam.b, t = cam.t }
end

-- 2D convex hull (monotone chain), counter-clockwise, of points { x, y }
local function hull2d(pts)
    table.sort(pts, function(a, b) return a[1] < b[1] or (a[1] == b[1] and a[2] < b[2]) end)
    if #pts < 3 then return pts end
    local function turn(o, a, b) return (a[1] - o[1]) * (b[2] - o[2]) - (a[2] - o[2]) * (b[1] - o[1]) end
    local h = {}
    for i = 1, #pts do
        while #h >= 2 and turn(h[#h - 1], h[#h], pts[i]) <= 0 do h[#h] = nil end
        h[#h + 1] = pts[i]
    end
    local lower = #h + 1
    for i = #pts - 1, 1, -1 do
        while #h >= lower and turn(h[#h - 1], h[#h], pts[i]) <= 0 do h[#h] = nil end
        h[#h + 1] = pts[i]
    end
    h[#h] = nil
    return h
end

-- inside a counter-clockwise convex polygon, or less than pad boxels outside
-- it (the window is back before a quick click right at the edge)
local function in_hull(h, x, y, pad)
    if #h < 3 then return false end
    for i = 1, #h do
        local a, b = h[i], h[i % #h + 1]
        local ex, ey = b[1] - a[1], b[2] - a[2]
        if ex * (y - a[2]) - ey * (x - a[1]) < -pad * math.sqrt(ex * ex + ey * ey) then return false end
    end
    return true
end


-----------------------------------------------------------------------------
-- The unit's shape (metres from the centre of its front face; tools/make_gi275.py)
-----------------------------------------------------------------------------
local HALF, ROUND, DEPTH = 0.0413, 0.0403, 0.013
local KX, KY = -0.03175, -0.03175           -- knob axis
local SMALL, LARGE = { 0.0236, 0.0383 }, { 0.0106, 0.0236 }
local SMALL_R, LARGE_R = 0.0051, 0.0075
local GLASS_Z, LCD_Y, LCD_W, LCD_H = -0.002, 0.003525, 0.072, 0.06495

-- the ray in the unit's own frame meets the plane z = pz
local function at_plane(o, d, pz)
    local t = (pz - o[3]) / d[3]
    if not (t > 0) then return nil end
    return o[1] + t * d[1], o[2] + t * d[2]
end

-- shortest distance from the ray to a piece of the knob's axis
local function axis_dist(o, d, z)
    local best, dd = math.huge, dot(d, d)
    for k = 0, 8 do
        local v = { KX - o[1], KY - o[2], z[1] + (z[2] - z[1]) * k / 8 - o[3] }
        local t = dot(v, d) / dd
        if t > 0 then
            local e = { v[1] - t * d[1], v[2] - t * d[2], v[3] - t * d[3] }
            best = math.min(best, dot(e, e))
        end
    end
    return math.sqrt(best)
end

-- the mouse is on the visible side of the large knob (not its front, where the
-- small knob sits), and the small knob itself is not in the way
local function on_large_side(o, d, ds)
    if ds <= SMALL_R then return false end
    local ox, oy = o[1] - KX, o[2] - KY
    local a, b = d[1] * d[1] + d[2] * d[2], ox * d[1] + oy * d[2]
    local q = b * b - a * (ox * ox + oy * oy - LARGE_R * LARGE_R)
    if a < 1e-12 or q < 0 then return false end
    local z = o[3] + (-b - math.sqrt(q)) / a * d[3]
    return z >= LARGE[1] and z <= 0.0252
end

-- position on the screen in page units (480 x 433), also outside its edge
local function glass_xy(o, d)
    local x, y = at_plane(o, d, GLASS_Z)
    if not x then return nil end
    return (x / LCD_W + 0.5) * 480, ((y - LCD_Y) / LCD_H + 0.5) * 433
end

local function on_glass(gx, gy)
    return gx and gy >= 0 and (gx - 240) ^ 2 + (gy - 193) ^ 2 <= 240 ^ 2
end

local function local_ray(u, x, y, c)
    local o, d = mouse_ray(x, y, c)
    return sub(o, Panel.base(u)), d
end

-- What is under the mouse: unit, part ("small", "large", "glass", "bezel"), x, y.
-- Knobs stick out over the unit below, so they are looked for on every unit
-- first. The large knob's ring reaches over the glass and gives way to it there.
local function hit(x, y)
    if not cam.ok then return nil end
    local bu, bp, bx, by, br, bd = nil, nil, nil, nil, 99, math.huge
    for _, u in ipairs(units) do
        if Panel.is_shown(u) then
            local o, d = local_ray(u, x, y)
            local ds, dl = axis_dist(o, d, SMALL), axis_dist(o, d, LARGE)
            local gx, gy = glass_xy(o, d)
            local part, rank, dist = nil, 99, math.min(ds, dl)
            if on_large_side(o, d, ds) then part, rank = "large", 1
            elseif ds <= cfg.click_small_mm / 1000 and ds <= dl + 0.0005 then part, rank = "small", 1
            elseif dl <= LARGE_R then part, rank = "large", 1
            elseif on_glass(gx, gy) then part, rank = "glass", 2
            elseif dist <= cfg.click_large_mm / 1000 then part, rank = "large", 3
            else
                local px, py = at_plane(o, d, 0)
                local on = px and px * px + py * py <= ROUND * ROUND
                if px and Panel.square() then on = math.abs(px) <= HALF and math.abs(py) <= HALF end
                if on then part, rank = "bezel", 4 end
            end
            if part and (rank < br or rank == br and dist < bd) then
                bu, bp, bx, by, br, bd = u, part, gx, gy, rank, dist
            end
        end
    end
    return bu, bp, bx, by
end
P.hit = hit

-- right of the knob's axis on the screen: clockwise
local function side(u, x)
    local b = Panel.base(u)
    local kx = project({ b[1] + KX, b[2] + KY, b[3] + LARGE[2] })
    return (not kx or x >= kx) and 1 or -1
end

-----------------------------------------------------------------------------
-- Window callbacks
-----------------------------------------------------------------------------
local function guard(name, fn, fallback)
    return function(...)
        local t0 = Perf.now()
        local ok, r = pcall(fn, ...)
        Perf.add("window", t0)
        if ok then return r end
        log("pick: " .. name .. " error " .. tostring(r))
        P.release()
        return fallback
    end
end

function P.release()
    local h = held
    held = nil
    if not h then return end
    if h.part == "glass" then Input.touch_cancel(h.u) elseif h.pushed then Input.push_cancel(h.u) end
end

local function down(x, y)
    P.release()
    local u, part, gx, gy = hit(x, y)
    if P.on_event then P.on_event(u, part or "miss", gx, gy) end
    if not u then return end
    held = { u = u, part = part, x = x, turned = 0, cam = freeze() }
    if part == "glass" then Input.touch_down(u, gx, gy)
    elseif part == "small" then held.pushed = true Input.push_down(u) end
end

local function move(x, y)
    local h = held
    if not h then return end
    if h.part == "glass" then
        local gx, gy = glass_xy(local_ray(h.u, x, y, h.cam))
        if gx then Input.touch_move(h.u, gx, gy) end
    elseif h.part ~= "bezel" then       -- dragging sideways turns the knob
        local n = (x - h.x) / cfg.drag_px_per_click
        n = n >= 0 and math.floor(n) or math.ceil(n)
        if n ~= h.turned then
            if h.pushed then h.pushed = false Input.push_cancel(h.u) end
            Input.knob(h.u, h.part, n - h.turned)
            h.turned, h.dragged = n, true
        end
    end
end

local function up(x, y)
    move(x, y)
    local h = held
    held = nil
    if not h then return end
    if h.part == "glass" then Input.touch_up(h.u)
    elseif h.pushed then Input.push_up(h.u)
    elseif h.part == "large" and not h.dragged then Input.knob(h.u, "large", side(h.u, h.x)) end
end

local on_click = guard("click", function(_, x, y, mouse)
    if mouse == XPLMMouseStatus.xplm_MouseDown then down(x, y)
    elseif mouse == XPLMMouseStatus.xplm_MouseDrag then move(x, y)
    elseif mouse == XPLMMouseStatus.xplm_MouseUp then up(x, y) end
    return 1
end, 1)

local on_wheel = guard("wheel", function(_, x, y, wheel, clicks)
    local u, part = hit(x, y)
    if u and wheel == 0 and clicks ~= 0 and (part == "small" or part == "large") then
        if P.on_event then P.on_event(u, "wheel " .. part, clicks, 0) end
        Input.knob(u, part, math.max(-10, math.min(10, clicks)))
    end
    return true
end, true)

local on_cursor = guard("cursor", function(_, x, y)
    local u, part = hit(x, y)
    local C = XPLMCursorStatus
    if part == "small" then return C.xplm_CursorButton
    elseif part == "large" then return side(u, x) > 0 and C.xplm_CursorRotateLargeRight or C.xplm_CursorRotateLargeLeft
    elseif part == "glass" then return C.xplm_CursorHandle end
    return C.xplm_CursorDefault
end, 0)

local draw_err = false
local function on_draw()        -- invisible: only reads the camera of this frame
    local ok, err = pcall(capture_camera)
    if not ok and not draw_err then draw_err = true log("pick: camera error " .. tostring(err)) end
end

-----------------------------------------------------------------------------
-- Public
-----------------------------------------------------------------------------
function P.init(util, config, unit_list, panel, input, perf)
    U, cfg, units, Panel, Input, Perf = util, config, unit_list, panel, input, perf
    log = U.log
end

function P.enable()
    dr.view_type = find("sim/graphics/view/view_type")
    dr.vr = XPLMFindDataRef("sim/graphics/VR/enabled")
    dr.external = XPLMFindDataRef("sim/graphics/view/view_is_external")
    dr.vel_x = XPLMFindDataRef("sim/flightmodel/position/local_vx")
    dr.vel_y = XPLMFindDataRef("sim/flightmodel/position/local_vy")
    dr.vel_z = XPLMFindDataRef("sim/flightmodel/position/local_vz")
    dr.win_w = find("sim/graphics/view/window_width")
    dr.win_h = find("sim/graphics/view/window_height")
    dr.fov = find("sim/graphics/view/field_of_view_deg")
    dr.fov_hr = find("sim/graphics/view/field_of_view_horizontal_ratio")
    dr.fov_vr = find("sim/graphics/view/field_of_view_vertical_ratio")
    dr.m_acf = XPLMFindDataRef("sim/graphics/view/acf_matrix")
    dr.m_world = XPLMFindDataRef("sim/graphics/view/world_matrix")
    dr.off_roll = XPLMFindDataRef("sim/graphics/view/field_of_view_roll_deg")
    dr.off_v = XPLMFindDataRef("sim/graphics/view/field_of_view_vertical_deg")
    dr.off_h = XPLMFindDataRef("sim/graphics/view/field_of_view_horizontal_deg")
    dr.proj = find("sim/graphics/view/projection_matrix_3d")
    dr.vhdg = find("sim/graphics/view/view_heading")
    dr.vpitch = find("sim/graphics/view/view_pitch")
    dr.vroll = find("sim/graphics/view/view_roll")
    dr.apsi = find("sim/flightmodel/position/psi")
    dr.athe = find("sim/flightmodel/position/theta")
    dr.aphi = find("sim/flightmodel/position/phi")
    dr.hx = find("sim/graphics/view/pilots_head_x")
    dr.hy = find("sim/graphics/view/pilots_head_y")
    dr.hz = find("sim/graphics/view/pilots_head_z")
    -- the drawn camera (optional: without them the pilot's head is used)
    dr.vx = XPLMFindDataRef("sim/graphics/view/view_x")
    dr.vy = XPLMFindDataRef("sim/graphics/view/view_y")
    dr.vz = XPLMFindDataRef("sim/graphics/view/view_z")
    dr.lx = XPLMFindDataRef("sim/flightmodel/position/local_x")
    dr.ly = XPLMFindDataRef("sim/flightmodel/position/local_y")
    dr.lz = XPLMFindDataRef("sim/flightmodel/position/local_z")
    for _, u in ipairs(units) do
        u.win = XPLMCreateWindowEx({
            left = 0, top = 1, right = 1, bottom = 0, visible = false,
            drawWindowFunc = on_draw, handleMouseClickFunc = on_click,
            handleCursorFunc = on_cursor, handleMouseWheelFunc = on_wheel, refcon = u.n,
            decorateAsFloatingWindow = XPLMWindowDecoration.xplm_WindowDecorationNone,
            layer = XPLMWindowLayer.xplm_WindowLayerFlightOverlay,
        })
        u.win_shown, u.win_over = false, false
    end
    enabled = true
end

local function show(u, v)
    if u.win_shown ~= v then XPLMSetWindowIsVisible(u.win, v) u.win_shown = v end
end

-- the unit's outline: its front section, and the knobs with their click zones
local outline = {}             -- one for the round, one for the square version
local corners
local function ring(z)
    for i = 0, 15 do corners[#corners + 1] = { ROUND * cos(i * math.pi / 8), ROUND * sin(i * math.pi / 8), z } end
end
local function box(cx, cy, r, z)
    for i = 0, 3 do corners[#corners + 1] = { cx + (i % 2 * 2 - 1) * r, cy + (i < 2 and -r or r), z } end
end

local MOVE_MAX_PX = 15
-- once per frame: lay each window over its unit
function P.update()
    if not enabled then return end
    local square = Panel.square()
    corners = outline[square]
    if not corners then
        corners = {}
        outline[square] = corners
        if square then box(0, 0, HALF, 0) box(0, 0, HALF, -DEPTH) else ring(0) ring(-DEPTH) end
        box(KX, KY, cfg.click_large_mm / 1000, LARGE[1])
        box(KX, KY, cfg.click_small_mm / 1000, SMALL[2])
    end
    if held and not Panel.is_shown(held.u) then P.release() end
    note_position()
    update_camera()
    if P.paused then                -- the units are being moved
        P.release()
        for _, u in ipairs(units) do show(u, false) u.win_over = false end
        return
    end
    if held then return end         -- the windows stay put during a click
    local mx, my = mouse_xy()
    for _, u in ipairs(units) do
        local pts, l, r, b, t = nil, math.huge, -math.huge, math.huge, -math.huge
        if cam.ok and Panel.is_shown(u) then
            local c = Panel.base(u)
            pts = {}
            for _, v in ipairs(corners) do
                local x, y = project(add(c, v))
                if not x then pts = nil break end
                pts[#pts + 1] = { x, y }
                l, r, b, t = math.min(l, x), math.max(r, x), math.min(b, y), math.max(t, y)
            end
        end
        local over = false
        if pts and r > cam.l and l < cam.r and t > cam.b and b < cam.t then
            l, b = math.max(math.floor(l) - 1, cam.l), math.max(math.floor(b) - 1, cam.b)
            r, t = math.min(math.ceil(r) + 1, cam.r), math.min(math.ceil(t) + 1, cam.t)
            -- laid out with the last frame's view: allow for as much movement again
            local cx, cy = (l + r) / 2, (b + t) / 2
            local pad = u.win_x and math.min(MOVE_MAX_PX, 2 * math.max(math.abs(cx - u.win_x), math.abs(cy - u.win_y))) or 0
            u.win_x, u.win_y = cx, cy
            local p = math.ceil(pad)
            l, r, b, t = math.max(l - p, cam.l), math.min(r + p, cam.r), math.max(b - p, cam.b), math.min(t + p, cam.t)
            XPLMSetWindowGeometry(u.win, l, t, r, b)
            local inside = mx and mx >= l and mx <= r and my >= b and my <= t
            over = inside and in_hull(hull2d(pts), mx, my, 3 + pad) or false
            -- off the outline the window steps aside for whatever is behind it
            show(u, not inside or over)
            if over and not u.win_over then XPLMBringWindowToFront(u.win) end
        else
            show(u, false)
        end
        u.win_over = over
    end
end

function P.disable()
    P.release()
    for _, u in ipairs(units) do
        if u.win then pcall(XPLMDestroyWindow, u.win) u.win = nil end
    end
    enabled = false
end

-- for the breakers and the setup window
function P.camera_ok() return cam.ok end
function P.ray(x, y) if cam.ok then return mouse_ray(x, y) end end
function P.capture() capture_camera() end
function P.screen_corner() local l, t = bounds() return l, t end

-- the corners of a flat box { left, right, bottom, top, z } around a point, on the screen
function P.outline(c, b)
    local pts = {}
    for _, q in ipairs({ { b[1], b[3] }, { b[2], b[3] }, { b[2], b[4] }, { b[1], b[4] } }) do
        local x, y = project({ c[1] + q[1], c[2] + q[2], c[3] + b[5] })
        if not x then return nil end
        pts[#pts + 1] = { x = x, y = y }
    end
    return pts
end

function P.bounds(c, b)
    local pts = P.outline(c, b)
    if not pts then return nil end
    local l, r, bt, t = math.huge, -math.huge, math.huge, -math.huge
    for _, q in ipairs(pts) do l, r, bt, t = math.min(l, q.x), math.max(r, q.x), math.min(bt, q.y), math.max(t, q.y) end
    if r <= cam.l or l >= cam.r or t <= cam.b or bt >= cam.t then return nil end
    return { l = math.floor(l), r = math.ceil(r), b = math.floor(bt), t = math.ceil(t) }
end

-- for touch_log.csv
P.TRACE = "camera_ok,speed_ms,raw_offset_mm,lag_ms,camera_shift_mm,history,view,tilt_deg,turn_deg,eye_mm,offset_roll,offset_v,offset_h,skew,pitch,bank,mouse_x,mouse_y"
function P.trace()
    local function get(h) return h and XPLMGetDataf(h) or 0 end
    local mx, my = mouse_xy()
    return string.format("%d,%.1f,%.0f,%.1f,%.1f,%d,%s,%.2f,%.2f,%.1f,%.2f,%.2f,%.2f,%.4f,%.1f,%.1f,%.0f,%.0f", cam.ok and 1 or 0, trace.speed,
        trace.raw * 1000, trace.lag * 1000, trace.shift * 1000, trace.history, trace.view, trace.tilt, trace.turn, trace.eye * 1000,
        get(dr.off_roll), get(dr.off_v), get(dr.off_h), cam.p and cam.p[2] or 0, get(dr.athe), get(dr.aphi), mx or -1, my or -1)
end

return P
