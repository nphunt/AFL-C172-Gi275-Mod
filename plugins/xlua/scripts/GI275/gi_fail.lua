-- gi_fail.lua: failures, separate for every unit, so that another unit or a G5 can back it up.
-- Set in the setup window or through gi275/<unit>/fail (int array in the order of F.LIST).
-- X-Plane's own failures count too: "AHRS", "air data computer", "airspeed", "altimeter" and
-- "vertical speed" belong to the ADI, the magnetometer to both. The HSI has its own AHRS.
-- The array index is an interface: only add at the end.
local F = {}
local U

F.LIST = { { "ahrs", "AHRS" }, { "airdata", "Air data" }, { "mag", "Magnetometer" }, { "display", "Display" }, { "battery", "Battery" } }
-- what a unit has that can fail
F.HAS = {
    adi = { ahrs = true, airdata = true, mag = true, display = true, battery = true },
    hsi = { ahrs = true, mag = true, display = true, battery = true },
    eis = { display = true },
}

function F.init(util) U = util end
function F.new(u) u.fault, u.att_lost = {}, false end

function F.set(u, name, on)
    on = on and F.HAS[u.key][name] or false
    if (u.fault[name] or false) == on then return end
    u.fault[name], u.dirty = on, true
    U.log(u.name .. " " .. name .. (on and " failed" or " works again"))
end

-- what this unit may show: called before a unit is updated and before it is drawn
function F.flags(u, D)
    local f, adi = u.fault, u.key == "adi"
    D.att_ok = not f.ahrs and not (adi and D.f_ahrs == 6)
    D.hdg_ok = D.att_ok and not f.mag and D.f_mag ~= 6
    local air = not f.airdata and not (adi and D.f_adc == 6)
    D.ias_ok = air and not (adi and D.f_asi == 6)
    D.alt_ok = air and not (adi and D.f_alt == 6)
    D.vs_ok = air and not (adi and D.f_vvi == 6)
end

function F.messages(u, D, message)
    if u.st.mode ~= "on" or u.key == "eis" then return end
    message(u.st, "ahrs", "AHRS fault.", not D.att_ok)
    message(u.st, "mag", "Magnetometer fault.", u.fault.mag or D.f_mag == 6)
    message(u.st, "battery", "Battery fault.", u.fault.battery)
    if u.key == "adi" then message(u.st, "airdata", "Air data fault.", u.fault.airdata or D.f_adc == 6) end
end

return F
