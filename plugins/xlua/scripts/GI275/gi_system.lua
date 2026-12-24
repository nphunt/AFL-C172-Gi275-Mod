-- gi_system.lua: power, backup battery, backlight and messages of one unit.
-- Rules from the GI 275 Pilot's Guide p. 9-12; numbers in config.ini.
local Sys = {}
local U, cfg

function Sys.init(util, config) U, cfg = util, config end

function Sys.new(u)
    u.st = { mode = "off", ext = false, ext_prev = false, boot_t = 0, countdown = nil, latched = false,
        batt = 100, auto = true, level = 0.7, ambient = 1, msgs = {}, msg_new = false }
end

-- on and usable: a dead display takes no touches and no knobs
function Sys.is_on(u) return u.st.mode == "on" and not u.fault.display end

local function has_battery(u) return u.battery and not u.fault.battery end
local function can_run(u) return u.st.ext or (has_battery(u) and u.st.batt > 0) end

function Sys.power_on(u)
    local st = u.st
    if st.mode ~= "off" or not can_run(u) then return false end
    st.mode, st.boot_t, st.countdown = "boot", 0, nil
    st.latched = not st.ext         -- switched on without aircraft power: just runs on the battery
    return true
end

function Sys.power_off(u)
    local st = u.st
    st.mode, st.countdown, st.latched, st.msgs, st.msg_new = "off", nil, false, {}, false
    if u.on_power_off then u.on_power_off(u) end
end

-- "Stay On": the unit then has to be switched off by hand
function Sys.stay_on(u) u.st.countdown, u.st.latched = nil, true end

function Sys.message(st, id, text, on)
    if on and not st.msgs[id] then st.msg_new = true end
    st.msgs[id] = on and text or nil
end

function Sys.update(u, dt, D)
    local st = u.st
    st.ext = not u.breaker_out and D.battery_on and D.bus0 >= cfg.power_min_volts
    if st.ext and not st.ext_prev then Sys.power_on(u) end      -- comes up with aircraft power
    st.ext_prev = st.ext
    if st.mode ~= "off" then
        if st.ext then
            st.countdown, st.latched = nil, false
        elseif not can_run(u) then
            Sys.power_off(u)
        elseif not st.latched then
            if st.countdown == nil then
                if D.on_ground then st.countdown = cfg.power_lost_countdown_s else st.latched = true end
            else
                st.countdown = st.countdown - dt
                if st.countdown <= 0 then Sys.power_off(u) end
            end
        end
    end
    if st.mode == "boot" then
        st.boot_t = st.boot_t + dt
        if st.boot_t >= cfg.boot_s then st.mode = "on" end
    end
    if has_battery(u) and not D.paused then
        if st.ext then st.batt = math.min(100, st.batt + dt / 60 / cfg.battery_charge_min * 100)
        elseif st.mode ~= "off" then st.batt = math.max(0, st.batt - dt / 60 / cfg.battery_min * 100) end
    end
    st.on_battery = st.mode ~= "off" and not st.ext
    if st.mode == "on" then
        Sys.message(st, "ext", "External power lost.", st.on_battery)
        Sys.message(st, "low", "Battery low.", st.on_battery and st.batt < 20)
    end
end

function Sys.minutes(u) return has_battery(u) and u.st.batt / 100 * cfg.battery_min or 0 end

-- X-Plane asks for the share of the screen's full brightness. Same law as the G5:
-- every 40 % less is ten times dimmer. Auto follows X-Plane's own readable level.
function Sys.brightness(u, ambient)
    local st = u.st
    st.ambient = tonumber(ambient) or 1
    local lo = 10 ^ (-2.5 * 0.95)
    if st.auto then
        local r = U.clamp(st.ambient, lo, 1)
        st.level = U.clamp(1 + math.log(r) / math.log(10) / 2.5, 0.05, 1)
        return r
    end
    return 10 ^ (-2.5 * (1 - U.clamp(st.level, 0.05, 1)))
end

return Sys
