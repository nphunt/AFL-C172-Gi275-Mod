-- gi_gfx.lua: drawing in page units over XPLMPanelGraphics.
-- Shortened from g5_gfx.lua (Eric Xu / Laminar Research, see LICENSE).
-- Pages are 480 x 433 units, origin at the lower left, y up. The display is a circle
-- of radius 240 around (240, 193), cut flat at y = 0. In the 1024 x 1024 device one
-- unit is 2 px and the page's lower-left corner is at pixel (32, 79).
local G = { W = 480, H = 433, CX = 240, CY = 193, R = 240, PX = 1024, C = {} }
local S, OX, OY = 2, 32, 79
G.S = S
local CAP = 0.71                -- height of a capital letter / font size (Roboto)

function G.init()
    local C = G.C
    local function hex(name, h, a)
        C[name] = XPLMMakeColor(tonumber(h:sub(1, 2), 16) / 255, tonumber(h:sub(3, 4), 16) / 255,
            tonumber(h:sub(5, 6), 16) / 255, a or 1)
    end
    hex("black", "000000") hex("white", "FFFFFF") hex("grey", "A8B0B8") hex("dkgrey", "4A5258")
    hex("bg", "0B1420") hex("panel", "14191E", 0.96) hex("button", "262C32") hex("pressed", "0E5A6A")
    hex("edge", "6A747C") hex("cyan", "40D8F0") hex("green", "50D040") hex("yellow", "F0E000")
    hex("red", "F01000") hex("line", "2A4A66")
    hex("magenta", "D060E0") hex("amber", "F0C020") hex("blue", "58B8E8") hex("vac", "3458C0")
    hex("sky", "0647FB") hex("ground", "5C3706")          -- the owner's choice, also under the terrain view
    hex("window", "0A0D10", 0.96) hex("nav_bar", "000000", 0.55)      -- setup window
    hex("haze", "0647FB", 0.5)          -- soft edge of the sky over the terrain view
    hex("nav", "30E628") hex("gps", "F00EF0")      -- needles and texts by source, ADI and HSI
    hex("tape", "10161C", 0.55) hex("rose", "23282C") hex("shade", "000000", 0.72) hex("ring", "70787E")
    hex("shine", "FFFFFF", 0.05) hex("wing", "B09000") hex("map", "1A2226")
    local J = XPLMJustification_t
    G.JL, G.JC, G.JR = J.xplm_JustLeft, J.xplm_JustCenter, J.xplm_JustRight
    G.bold = XPLMCreateFont(XPLMCharSet_t.xplm_CharSetUnicode)
    XPLMFontAddFace(G.bold, "Resources/fonts/Roboto-Bold.ttf")
    G.regular = XPLMCreateFont(XPLMCharSet_t.xplm_CharSetUnicode)
    XPLMFontAddFace(G.regular, "Resources/fonts/Roboto-Regular.ttf")
end

function G.destroy()
    for _, k in ipairs({ "bold", "regular" }) do
        if G[k] then pcall(XPLMDestroyFont, G[k]) G[k] = nil end
    end
end

local function verts(flat)
    local v = {}
    for i = 1, #flat / 2 do v[i] = { x = OX + flat[2 * i - 1] * S, y = OY + flat[2 * i] * S } end
    return v, #v
end

function G.poly(col, flat)              -- convex, any winding
    local v, n = verts(flat)
    XPLMPolygon(col, v, n)
end

function G.rect(x0, y0, x1, y1, col) G.poly(col, { x0, y0, x0, y1, x1, y1, x1, y0 }) end

function G.clear(col)                   -- the whole device, also outside the display
    local p = G.PX
    XPLMPolygon(col, { { x = 0, y = 0 }, { x = 0, y = p }, { x = p, y = p }, { x = p, y = 0 } }, 4)
end

function G.loop(col, w, flat)
    local v, n = verts(flat)
    XPLMLineLoopWithWidth(col, w * S, v, n)
end

function G.strip(col, w, flat)
    local v, n = verts(flat)
    XPLMLineStripWithWidth(col, w * S, v, n)
end

function G.line(x0, y0, x1, y1, col, w)
    local v, n = verts({ x0, y0, x1, y1 })
    XPLMLinesWithWidth(col, (w or 1) * S, v, n)
end

-- rounded corners, as on the real unit
local function rounded(x0, y0, x1, y1)
    local r = math.min(6, (y1 - y0) / 4, (x1 - x0) / 4)
    local a, b = r * 0.29, r           -- each corner in two steps
    return { x0, y0 + b, x0, y1 - b, x0 + a, y1 - a, x0 + b, y1, x1 - b, y1, x1 - a, y1 - a,
        x1, y1 - b, x1, y0 + b, x1 - a, y0 + a, x1 - b, y0, x0 + b, y0, x0 + a, y0 + a }
end

function G.box(x0, y0, x1, y1, fill, edge, w)
    local p = rounded(x0, y0, x1, y1)
    if fill then G.poly(fill, p) end
    if edge then G.loop(edge, w or 1, p) end
end

-- the light upper half of buttons and value boxes
function G.shine(x0, y0, x1, y1)
    local h = y1 - y0
    for i = 1, 4 do G.rect(x0 + 4, y1 - h * 0.11 * i - 2, x1 - 4, y1 - 2, G.C.shine) end
end

-- compass degrees, 0 = up, clockwise
function G.arc_points(cx, cy, r, a0, a1, n)
    local t = {}
    for i = 0, n do
        local a = math.rad(a0 + (a1 - a0) * i / n)
        t[#t + 1] = cx + r * math.sin(a)
        t[#t + 1] = cy + r * math.cos(a)
    end
    return t
end

function G.disc(cx, cy, r, col)
    local t = G.arc_points(cx, cy, r, 0, 360 - 360 / 20, 19)
    G.poly(col, t)
end

-- y = middle of the capital letters
function G.text(s, x, y, size, col, just, font)
    XPLMFontDrawString(font or G.bold, col, size * S, OX + x * S, OY + (y - size * CAP / 2) * S,
        tostring(s), just or G.JC)
end

-- text turned clockwise about its own middle
local turned_now, clipped = false, false
function G.text_rot(s, x, y, size, col, deg, font)
    XPLMTransformPush()
    turned_now = true
    XPLMTransformRotate(OX + x * S, OY + y * S, -deg)
    G.text(s, x, y, size, col, nil, font)
    XPLMTransformPop()
    turned_now = false
end

-- rectangular clip; never inside a rotation. One level is enough here.
function G.clip(x0, y0, x1, y1)
    XPLMScissorPush()
    clipped = true
    XPLMScissorSet(math.floor(OX + x0 * S), math.floor(OY + y1 * S), math.floor(OX + x1 * S), math.floor(OY + y0 * S))
end
function G.unclip() if clipped then clipped = false XPLMScissorPop() end end

-- fn draws somewhere else, in a window: lower-left corner and screen points per unit
function G.at(x, y, scale, fn)
    local s, ox, oy = S, OX, OY
    S, OX, OY = scale, x, y
    local ok, err = pcall(fn)
    if not ok then G.recover() end
    S, OX, OY = s, ox, oy
    if not ok then error(err, 0) end
end

-- after a drawing error: undo what the failed frame left behind
function G.recover()
    G.unclip()
    if turned_now then turned_now = false XPLMTransformPop() end
end

function G.circle(cx, cy, r, col, w, n)
    n = n or 60
    G.loop(col, w or 1, G.arc_points(cx, cy, r, 0, 360 - 360 / n, n - 1))
end

function G.arc(cx, cy, r, a0, a1, col, w)
    G.strip(col, w, G.arc_points(cx, cy, r, a0, a1, math.max(2, math.ceil(math.abs(a1 - a0) / 6))))
end

-- a function that turns (right, up) from a center into page points, clockwise degrees
function G.turned(cx, cy, deg)
    local a = math.rad(deg)
    local s, c = math.sin(a), math.cos(a)
    return function(u, v) return cx + u * c + v * s, cy - u * s + v * c end
end

-- the same for a list { u, v, u, v, ... }
function G.map(q, flat)
    local t = {}
    for i = 1, #flat, 2 do t[i], t[i + 1] = q(flat[i], flat[i + 1]) end
    return t
end

-- failed instrument
function G.red_x(x0, y0, x1, y1, w)
    G.line(x0, y0, x1, y1, G.C.red, w or 5)
    G.line(x0, y1, x1, y0, G.C.red, w or 5)
end

-- half the width of the round display at height y
function G.half_width(y)
    local d = y - G.CY
    return d * d < G.R * G.R and math.sqrt(G.R * G.R - d * d) or 0
end

return G
