-- gi_breakers.lua: the three circuit breakers on a small plate, right of the avionics
-- master. Adapted from g5_breakers.lua. A pulled breaker takes the aircraft's power from
-- that GI 275 only.
local B = {}
local U, units, Panel, Pick
local win, win_shown, last_t = nil, false, nil
-- button centres on the plate, their front, click radius (m); tools/make_gi275.py, PLATE
local BY, FRONT, CLICK = { 0.019, -0.003, -0.025 }, 0.0072, 0.0095

function B.init(util, unit_list, panel, pick) U, units, Panel, Pick = util, unit_list, panel, pick end

function B.anim() return { units[1].breaker_pos, units[2].breaker_pos, units[3].breaker_pos } end

local function hit(x, y)
    if not Panel.is_shown(Panel.plate) then return nil end
    local o, d = Pick.ray(x, y)
    if not o then return nil end
    local b = Panel.base(Panel.plate)
    for n, u in ipairs(units) do
        local t = (b[3] + FRONT + u.breaker_pos * 0.006 - o[3]) / d[3]
        local dx, dy = o[1] + t * d[1] - b[1], o[2] + t * d[2] - b[2] - BY[n]
        if t > 0 and dx * dx + dy * dy <= CLICK * CLICK then return u end
    end
end
B.hit = hit

function B.enable()
    for _, u in ipairs(units) do u.breaker_pos = u.breaker_out and 1 or 0 end
    win, win_shown = XPLMCreateWindowEx({
        left = 0, top = 1, right = 1, bottom = 0, visible = false,
        drawWindowFunc = function() pcall(Pick.capture) end,
        handleMouseClickFunc = function(_, x, y, mouse)
            if mouse == XPLMMouseStatus.xplm_MouseDown then
                local ok, u = pcall(hit, x, y)
                if ok and u then Panel.request("breaker", u.key) end
            end
            return 1
        end,
        handleCursorFunc = function(_, x, y)
            local ok, u = pcall(hit, x, y)
            return ok and u and XPLMCursorStatus.xplm_CursorButton or XPLMCursorStatus.xplm_CursorDefault
        end,
        decorateAsFloatingWindow = XPLMWindowDecoration.xplm_WindowDecorationNone,
        layer = XPLMWindowLayer.xplm_WindowLayerFlightOverlay,
    }), false
end

-- once per frame, after the camera of gi_pick.lua is up to date
function B.update()
    if not win then return end
    local t = XPLMGetElapsedTime()
    local step = last_t and U.clamp(t - last_t, 0, 0.1) / 0.12 or 1
    last_t = t
    for _, u in ipairs(units) do
        u.breaker_pos = U.clamp((u.breaker_out and 1 or 0), u.breaker_pos - step, u.breaker_pos + step)
    end
    local g = not Pick.paused and Panel.is_shown(Panel.plate) and Pick.camera_ok()
        and Pick.bounds(Panel.base(Panel.plate), { -CLICK, CLICK, BY[3] - CLICK, BY[1] + CLICK, FRONT })
    if g then XPLMSetWindowGeometry(win, g.l, g.t, g.r, g.b) end
    if win_shown ~= (g and true or false) then win_shown = not win_shown XPLMSetWindowIsVisible(win, win_shown) end
end

function B.disable()
    if win then pcall(XPLMDestroyWindow, win) win = nil end
    last_t = nil
end

return B
