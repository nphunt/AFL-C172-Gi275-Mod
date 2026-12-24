-- gi_pages.lua: picks the page of a unit and lays menus and dialogs over it.
-- P.draw fills the touch areas, so what responds is always what is shown.
local P = {}
local G, Menu, Sys, Sim, cfg, Adi, Hsi, Eis

function P.init(gfx, menu, sys, sim, config, adi, hsi, eis)
    G, Menu, Sys, Sim, cfg, Adi, Hsi, Eis = gfx, menu, sys, sim, config, adi, hsi, eis
end

local function page(u, z, flash)
    local D = Sim.D
    if u.key == "adi" then Adi.draw(u, z, D, flash)
    elseif u.key == "hsi" then Hsi.draw(u, z, D, u.page == 2)
    elseif u.startup then Eis.startup(u, z)
    else Eis.draw(u, z, D, flash) end
end

function P.draw(u, flash)
    local C, st, z = G.C, u.st, {}
    G.recover()                     -- in case the last frame stopped half way
    if st.mode == "off" or u.fault.display then
        G.clear(C.black)
    elseif st.mode == "boot" then
        G.clear(C.black)
        G.text("GI 275", G.CX, 214, 48, C.white)
        G.text(u.name, G.CX, 164, 24, C.grey)
        G.text("Starting", G.CX, 70, 18, C.grey, nil, G.regular)
    else
        local kind = Menu.kind(u)
        if kind ~= "keypad" or st.countdown then page(u, z, flash) end
        Menu.status(u, flash)
        if u.inp.bar_t > 0 and #u.pages > 1 then Menu.page_bar(u) end
        if st.countdown then
            z = {}
            Menu.power_dialog(u, z)
        elseif kind then
            z = {}
            Menu.draw(u, z)
            -- fuel quantity and alerts stay in view above a half-screen menu
            if u.key == "eis" and not u.startup and kind ~= "keypad" then Eis.over_menu(u, z, flash) end
        end
        if u.mark and cfg.touch_mark ~= 0 then      -- where the last touch landed
            local x, y = u.mark[1], u.mark[2]
            G.line(x - 12, y, x + 12, y, C.yellow, 2)
            G.line(x, y - 12, x, y + 12, C.yellow, 2)
        end
    end
    u.zones = z
end

return P
