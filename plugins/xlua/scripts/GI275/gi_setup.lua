-- gi_setup.lua: the setup window, and dragging the units in the cockpit.
-- Adapted from g5_setup.lua (see LICENSE).
local S = { drag_mode = false, selected = nil }
local U, G, units, Panel, Pick, Layout, Fail, Perf, Svt, opt
local win, frames, drag, failed, open = nil, {}, nil, false, false
local log = function() end

function S.init(util, gfx, unit_list, panel, pick, layout, fail, perf, svt, options)
    U, G, units, Panel, Pick, Layout, Fail, Perf, Svt, opt = util, gfx, unit_list, panel, pick, layout, fail, perf, svt, options
    log, S.selected, frames = util.log, unit_list[1], {}
end

function S.dragging(p) return drag ~= nil and drag.place == p end

local function places()
    return { units[1], units[2], units[3], Panel.plate }
end

-- the mouse on the front of a unit, measured from its centre
local function on_plane(x, y, p)
    local o, d = Pick.ray(x, y)
    if not o then return nil end
    local b = Panel.base(p)
    local t = (b[3] + p.box[5] - o[3]) / d[3]
    if not (t > 0) then return nil end
    return o[1] + t * d[1] - b[1], o[2] + t * d[2] - b[2]
end

local function drop()
    local p = drag and drag.place
    drag = nil
    if p then Panel.request("moved", p.key) end
end

local function guard(name, fn, fallback)
    return function(...)
        local ok, r = pcall(fn, ...)
        if ok then return r end
        log("setup: " .. name .. " error " .. tostring(r))
        drag = nil
        return fallback
    end
end

local on_draw = guard("frame", function(_, n)
    Pick.capture()
    local p = places()[n]
    local pts = Pick.outline(Panel.base(p), p.box)
    if not pts then return end
    local sel = p == S.selected
    XPLMLineLoopWithWidth(sel and XPLMMakeColor(0.1, 0.9, 1, 1) or XPLMMakeColor(1, 1, 1, 0.55), sel and 3 or 2, pts, 4)
end)

local on_mouse = guard("drag", function(_, x, y, mouse, n)
    if mouse == XPLMMouseStatus.xplm_MouseDown then
        local p = places()[n]
        S.selected = p
        local px, py = on_plane(x, y, p)
        if px then drag = { place = p, x = px, y = py } end
    elseif drag and mouse == XPLMMouseStatus.xplm_MouseDrag then
        local px, py = on_plane(x, y, drag.place)
        if px then Panel.move(drag.place, px - drag.x, py - drag.y, 0) end
    elseif mouse == XPLMMouseStatus.xplm_MouseUp then drop() end
    return 1
end, 1)

local on_wheel = guard("wheel", function(_, x, y, wheel, clicks, n)
    if wheel == 0 and clicks ~= 0 then
        S.selected = places()[n]
        Panel.move(S.selected, 0, 0, clicks * 0.001)
    end
    return true
end, true)

local on_cursor = guard("cursor", function() return XPLMCursorStatus.xplm_CursorFourArrows end, 0)

local function show(f, v)
    if f.shown ~= v then XPLMSetWindowIsVisible(f.win, v) f.shown = v end
end

local function update_frames()
    if not S.drag_mode then
        if drag then drop() end
        for _, f in pairs(frames) do show(f, false) end
        return
    end
    for n, p in ipairs(places()) do
        local f = frames[n]
        if not f then
            f = { shown = false }
            f.win = XPLMCreateWindowEx({
                left = 0, top = 1, right = 1, bottom = 0, visible = false,
                drawWindowFunc = on_draw, handleMouseClickFunc = on_mouse, handleRightClickFunc = function() return 1 end,
                handleMouseWheelFunc = on_wheel, handleCursorFunc = on_cursor, refcon = n,
                decorateAsFloatingWindow = XPLMWindowDecoration.xplm_WindowDecorationNone,
                layer = XPLMWindowLayer.xplm_WindowLayerFlightOverlay,
                contentType = XPLMWindowContentType.xplm_WindowContentTypePanelGraphics,
            })
            frames[n] = f
        end
        local g = Panel.is_shown(p) and Pick.camera_ok() and Pick.bounds(Panel.base(p), p.box)
        if g then XPLMSetWindowGeometry(f.win, g.l - 3, g.t + 3, g.r + 3, g.b - 3) end
        if g or not S.dragging(p) then show(f, g and true or false) end
    end
end

-- the window -------------------------------------------------------------------------
-- Drawn by us in the look of the instrument: black glass, grey keys, cyan for what is chosen.
-- W x H units, one unit = one screen point; origin at the lower left.
local W, H, HEAD, NAV = 640, 430, 44, 150
local X0, X1 = NAV + 20, W - 18
local PAGES = { "Layout", "Position", "Failures", "Synthetic vision" }
local page, zones, pressed, hover, grab = 1, {}, nil, nil, nil
local left, top = 0, 0

local function zone(id, x0, y0, x1, y1, fn)
    zones[#zones + 1] = { id = id, x0, y0, x1, y1, fn }
    local over = hover and XPLMGetElapsedTime() - hover[3] < 0.2 and hover[1] >= x0 and hover[1] <= x1 and hover[2] >= y0 and hover[2] <= y1
    return pressed == id, over
end

local function key(id, x0, y0, x1, y1, label, on, fn, o)
    local C = G.C
    o = o or {}
    local down, over = zone(id, x0, y0, x1, y1, fn)
    G.box(x0, y0, x1, y1, down and C.pressed or C.button, on and (o.col or C.cyan) or over and C.white or C.edge, on and 2 or 1)
    G.shine(x0, y0, x1, y1)
    if label then G.text(label, (x0 + x1) / 2, (y0 + y1) / 2, o.size or 14, on and (o.col or C.cyan) or C.white) end
end

local function switch(id, x, y, width, label, on, fn)
    local C = G.C
    local _, over = zone(id, x, y - 13, x + width, y + 13, fn)
    G.box(x, y - 9, x + 36, y + 9, on and C.pressed or C.black, on and C.cyan or over and C.white or C.edge, 1.5)
    G.disc(on and x + 26 or x + 10, y, 6, on and C.cyan or C.grey)
    G.text(label, x + 46, y, 14, over and C.white or C.grey, G.JL)
end

local function heading(s, y) G.text(s, X0, y, 17, G.C.white, G.JL) end
local function note(s, y) G.text(s, X0, y, 12.5, G.C.grey, G.JL, G.regular) end
local function flip(k) return function() opt.set(k, opt.get(k) ~= 0 and 0 or 1) end end

local draw_page = {}

draw_page[1] = function()
    local C, now, n = G.C, Layout.current(), 0
    heading("Panel layout", 366)
    local function card(id, name, on, ref)
        local x, y = X0 + n % 2 * 229, 350 - math.floor(n / 2) * 41
        n = n + 1
        key(id, x, y - 34, x + 223, y, name, on, function() Panel.request("layout", ref) end, { size = 13.5 })
    end
    for _, l in ipairs(Layout.LIST) do
        if Layout.rows or not Layout.needs_g5(l) then card(l.name .. "##layout", l.name, now == l, l.id) end
    end
    card("Custom##layout", "My own layout", now == nil, "custom")
    if not Layout.rows then note("The G5 mod is not loaded, so there are no layouts with a G5.", 290) end
    heading("Shown in the cockpit", 206)
    for i, u in ipairs(units) do
        local x = X0 + (i - 1) * 153
        key("##show" .. u.key, x, 98, x + 146, 190, nil, u.on, function() Panel.request("show", u.key) end)
        G.disc(x + 42, 144, 30, C.black)
        G.circle(x + 42, 144, 30, u.on and C.cyan or C.edge, 2, 40)
        G.text(u.name, x + 42, 144, 16, u.on and C.white or C.grey)
        G.text(u.on and "Shown" or "Hidden", x + 106, 144, 14, u.on and C.cyan or C.grey)
    end
    switch("Square frame in front of the panel", X0, 68, 300, "Square frame in front of the panel", Panel.square(),
        function() Panel.request("square") end)
    key("Hide all", X1 - 104, 52, X1, 84, "Hide all", false, function() Panel.request("none") end)
end

local AXES = { { "Left / right", "Left", "Right" }, { "Down / up", "Down", "Up" }, { "Into panel / to me", "Into panel", "To me" } }
draw_page[2] = function()
    local C, p = G.C, S.selected
    heading("Position", 366)
    for i, q in ipairs(places()) do
        local x = X0 + (i - 1) * 114
        key(q.name .. "##sel" .. q.key, x, 316, x + 108, 350, q == Panel.plate and "Breakers" or q.name, q == p, function() S.selected = q end)
    end
    switch("Move with the mouse", X0, 290, 300, "Move with the mouse", S.drag_mode, function() S.drag_mode = not S.drag_mode end)
    note(S.drag_mode and "Drag a framed unit in the cockpit. The wheel moves it closer or further." or "Or use the keys below. All steps are in millimeters.", 264)
    if S.drag_mode then note("Screens and knobs work again when you switch this off.", 246) end
    for axis, a in ipairs(AXES) do
        local y = 212 - (axis - 1) * 44
        G.text(a[1], X0, y, 14, C.white, G.JL)
        for i, k in ipairs({ { "\226\136\146 10", a[2] .. " 10", -10 }, { "\226\136\146 1", a[2] .. " 1", -1 }, { "+ 1", a[3] .. " 1", 1 }, { "+ 10", a[3] .. " 10", 10 } }) do
            local x = X0 + 142 + (i - 1) * 54 + (i > 2 and 90 or 0)
            key(k[2] .. "##" .. axis, x, y - 17, x + 48, y + 17, k[1], false, function()
                local d = { 0, 0, 0 }
                d[axis] = k[3] / 1000
                Panel.move(p, d[1], d[2], d[3])
                Panel.request("moved", p.key)
            end)
        end
        local mm = U.round((p.pos[axis] - p.home[axis]) * 1000)
        G.text(mm == 0 and "0" or string.format("%d", math.abs(mm)), X0 + 294, y + (mm == 0 and 0 or 6), 17, C.cyan)
        if mm ~= 0 then G.text(string.lower(mm < 0 and a[2] or a[3]), X0 + 294, y - 11, 11, C.grey) end
    end
    key("Reset " .. p.name .. "##home", X0, 40, X0 + 200, 74, "Back to its own place", false, function() Panel.request("home", p.key) end)
end

draw_page[3] = function()
    local C = G.C
    heading("Breakers and failures", 366)
    for i, u in ipairs(units) do
        local y = 350 - (i - 1) * 97
        G.box(X0, y - 90, X1, y, C.shade, C.line, 1)
        G.text(u.name, X0 + 14, y - 22, 17, C.white, G.JL)
        switch(u.name .. "##cb", X0 + 276, y - 22, 170, u.breaker_out and "Breaker pulled" or "Breaker in", not u.breaker_out,
            function() Panel.request("breaker", u.key) end)
        local x = X0 + 10
        for _, f in ipairs(Fail.LIST) do
            if Fail.HAS[u.key][f[1]] then
                local on, w = u.fault[f[1]] or false, f[1] == "mag" and 100 or 78
                key(f[2] .. "##fail_" .. u.key, x, y - 78, x + w, y - 46, f[2], on, function() Fail.set(u, f[1], not on) end, { col = C.red, size = 13 })
                x = x + w + 6
            end
        end
    end
    note("Red = failed. Failures end with the next flight.", 42)
end

draw_page[4] = function()
    local C = G.C
    heading("Synthetic vision on the ADI", 366)
    if not Svt.available() then note("Not available, see Log.txt.", 336) return end
    for i, o in ipairs({ { "svt", "On", "Synthetic vision" }, { "svt_headings", "Horizon headings", "Horizon headings" }, { "svt_signs", "Airport signs", "Airport signs" },
        { "svt_sky", "Our blue sky", "Solid blue sky" }, { "svt_towers", "Towers over the sky", "Towers over the sky" }, { "svt_slow", "15 per second", "Save power (15 per second)" } }) do
        switch(o[2] .. "##" .. o[1], X0 + (i - 1) % 2 * 218, 332 - math.floor((i - 1) / 2) * 38, 214, o[3], opt.get(o[1]) ~= 0, flip(o[1]))
    end
    note("Towers come from X-Plane's own list, which covers mainly the US.", 224)
    for i, o in ipairs({ { "svt_tint", "Brown over the terrain", "Less brown", "More brown", 10, 0, 80, "%.0f %%" },
        { "svt_trim", "Terrain height", "Terrain down", "Terrain up", -0.1, -10, 15, "%.1f\194\176" } }) do
        local y, now = 178 - (i - 1) * 50, opt.get(o[1])
        G.text(o[2], X0, y, 14, C.white, G.JL)
        key(o[3], X0 + 230, y - 17, X0 + 286, y + 17, i == 1 and "\226\136\146" or "Down", false, function() opt.set(o[1], U.clamp(now - o[5], o[6], o[7])) end)
        G.text(string.format(o[8], i == 1 and now or 6.3 - now), X0 + 326, y, 17, C.cyan)
        key(o[4], X0 + 366, y - 17, X0 + 422, y + 17, i == 1 and "+" or "Up", false, function() opt.set(o[1], U.clamp(now + o[5], o[6], o[7])) end)
    end
end

local function close()
    open, pressed, grab = false, nil, nil
    XPLMSetWindowIsVisible(win, false)
end

local function body()
    local C = G.C
    zones = {}
    G.box(0, 0, W, H, C.window, C.edge, 1.5)
    G.rect(2, 8, NAV, H - HEAD, C.nav_bar)
    G.line(0, H - HEAD, W, H - HEAD, C.dkgrey, 1)
    G.line(NAV, 2, NAV, H - HEAD, C.dkgrey, 1)
    G.text("GI 275", 18, H - HEAD / 2, 19, C.white, G.JL)
    G.text("Setup", 92, H - HEAD / 2, 15, C.cyan, G.JL)
    key("Close", W - 38, H - 36, W - 10, H - 8, nil, false, close)
    G.line(W - 29, H - 27, W - 19, H - 17, C.white, 2)
    G.line(W - 29, H - 17, W - 19, H - 27, C.white, 2)
    for i, name in ipairs(PAGES) do
        local y = H - HEAD - 12 - (i - 1) * 46
        local down, over = zone("page " .. i, 8, y - 38, NAV - 8, y, function() page = i end)
        if i == page or down or over then G.box(8, y - 38, NAV - 8, y, i == page and C.pressed or C.button) end
        if i == page then G.rect(8, y - 32, 11, y - 6, C.cyan) end
        G.text(name, 20, y - 19, 14, i == page and C.white or C.grey, G.JL)
    end
    G.text(Perf.text:match("^[^,]+") or "", 14, 32, 11, C.grey, G.JL, G.regular)
    G.text(Perf.text:match(", (.+)$") or "", 14, 16, 11, C.grey, G.JL, G.regular)
    draw_page[page]()
end

local function draw()
    local ok, err = pcall(G.at, left, top - H, 1, body)
    if not ok and not failed then failed = true log("setup: window error " .. tostring(err)) end
end

local function hit(x, y)
    for i = #zones, 1, -1 do
        local z = zones[i]
        if x >= z[1] and x <= z[3] and y >= z[2] and y <= z[4] then return z end
    end
end

-- the whole window stays on the screen
local function place_window(l, t)
    local b = XPLMGetScreenBoundsGlobal()
    left = U.round(U.clamp(l, b.outLeft, math.max(b.outLeft, b.outRight - W)))
    top = U.round(U.clamp(t, math.min(b.outTop, b.outBottom + H), b.outTop))
    if win then XPLMSetWindowGeometry(win, left, top, left + W, top - H) end
end

local on_click = guard("window", function(_, x, y, mouse)
    local px, py = x - left, y - (top - H)
    if mouse == XPLMMouseStatus.xplm_MouseDown then
        XPLMBringWindowToFront(win)
        local z = hit(px, py)
        pressed = z and z.id
        grab = not z and py > H - HEAD and { x - left, y - top } or nil
    elseif mouse == XPLMMouseStatus.xplm_MouseDrag then
        if grab then place_window(x - grab[1], y - grab[2]) end
    elseif mouse == XPLMMouseStatus.xplm_MouseUp then
        local z, was = hit(px, py), pressed
        pressed = nil
        if grab then
            grab = nil
            local l, t = Pick.screen_corner()
            opt.set("ui_x", left - l)
            opt.set("ui_y", t - top)
        elseif z and z.id == was then z[5]() end
    end
    return 1
end, 1)

local on_hover = guard("window cursor", function(_, x, y)
    hover = { x - left, y - (top - H), XPLMGetElapsedTime() }
    return hit(hover[1], hover[2]) and XPLMCursorStatus.xplm_CursorButton or XPLMCursorStatus.xplm_CursorArrow
end, 0)

function S.toggle()
    if open then close() return end
    local l, t = Pick.screen_corner()
    place_window(l + opt.get("ui_x"), t - opt.get("ui_y"))
    if not win then
        win = XPLMCreateWindowEx({
            left = left, top = top, right = left + W, bottom = top - H, visible = true,
            drawWindowFunc = draw, handleMouseClickFunc = on_click, handleRightClickFunc = function() return 1 end,
            handleMouseWheelFunc = function() return true end, handleCursorFunc = on_hover, refcon = 0,
            decorateAsFloatingWindow = XPLMWindowDecoration.xplm_WindowDecorationSelfDecorated,
            layer = XPLMWindowLayer.xplm_WindowLayerFloatingWindows,
            contentType = XPLMWindowContentType.xplm_WindowContentTypePanelGraphics,
        })
        if not win then log("setup: X-Plane did not open the window") return end
    end
    open = true
    XPLMSetWindowIsVisible(win, true)
    XPLMBringWindowToFront(win)
end

function S.open()
    if not open then S.toggle() end
    page = 2
end

-- once per frame, before gi_pick.lua
function S.update()
    -- closing the window ends mouse moving, so the knobs always come back
    if S.drag_mode and not (open and XPLMGetWindowIsVisible(win)) then S.drag_mode = false end
    Pick.paused = S.drag_mode
    local ok, err = pcall(update_frames)
    if not ok then
        log("setup: move error " .. tostring(err))
        drag, S.drag_mode = nil, false
    end
end

function S.disable()
    drag, S.drag_mode = nil, false
    for _, f in pairs(frames) do pcall(XPLMDestroyWindow, f.win) end
    frames = {}
    if win then pcall(XPLMDestroyWindow, win) end
    win, open, pressed, grab, hover, zones = nil, false, nil, nil, nil, {}
end

return S
