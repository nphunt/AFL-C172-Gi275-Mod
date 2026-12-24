-- gi_sim.lua: one snapshot of X-Plane per frame, and the dials the pilot can set.
-- Setting a dial writes X-Plane's own value, so a G5 or the autopilot sees it too.
-- Navigation rules adapted from g5_sim.lua (Eric Xu / Laminar Research, see LICENSE).
local M = { D = {} }
local U
local H, CMD = {}, {}
local IND, RAD = "sim/cockpit2/gauges/indicators/", "sim/cockpit2/radios/indicators/"
local FAIL = "sim/operation/failures/"
local FLOATS = {
    pitch = IND .. "pitch_AHARS_deg_pilot", roll = IND .. "roll_AHARS_deg_pilot",
    hdg = IND .. "heading_AHARS_deg_mag_pilot", track = IND .. "ground_track_mag_pilot",
    ias = IND .. "airspeed_kts_pilot", ias_accel = IND .. "airspeed_acceleration_kts_sec_pilot",
    gs = IND .. "ground_speed_kt", alt = IND .. "altitude_ft_pilot", slip = IND .. "slip_deg",
    vs = "sim/flightmodel/position/vh_ind_fpm",
    mag_psi = "sim/flightmodel/position/mag_psi", true_psi = "sim/flightmodel/position/true_psi",
    mag_var = "sim/flightmodel/position/magnetic_variation",
    oat = "sim/cockpit2/temperature/outside_air_temp_degc",
    hdg_bug = "sim/cockpit2/autopilot/heading_dial_deg_mag_pilot",
    alt_bug = "sim/cockpit2/autopilot/altitude_dial_ft",
    crs = "sim/cockpit2/radios/actuators/hsi_obs_deg_mag_pilot",
    hdef = RAD .. "hsi_hdef_dots_pilot", vdef = RAD .. "hsi_vdef_dots_pilot",
    nav1_brg = RAD .. "nav1_bearing_deg_mag", nav2_brg = RAD .. "nav2_bearing_deg_mag",
    nav1_dme = RAD .. "nav1_dme_distance_nm", nav2_dme = RAD .. "nav2_dme_distance_nm",
    nav1_min = RAD .. "nav1_dme_time_min", nav2_min = RAD .. "nav2_dme_time_min",
    gps_brg = RAD .. "gps_bearing_deg_mag", gps_dme = RAD .. "gps_dme_distance_nm",
    gps_min = RAD .. "gps_dme_time_min", gps_xtk = RAD .. "gps_xtk",
    gps_dtk = "sim/cockpit/radios/gps_course_degtm",        -- magnetic, despite its name
}
local INTS = {
    src = "sim/cockpit2/radios/actuators/HSI_source_select_pilot",      -- 0 NAV1, 1 NAV2, 2 GPS
    fromto = RAD .. "hsi_flag_from_to_pilot",                           -- 0 none, 1 to, 2 from
    show_h = RAD .. "hsi_display_horizontal_pilot", show_v = RAD .. "hsi_display_vertical_pilot",
    nav1_type = RAD .. "nav1_type", nav2_type = RAD .. "nav2_type",
    nav1_gsf = RAD .. "nav1_flag_glideslope", nav2_gsf = RAD .. "nav2_flag_glideslope",
    nav1_ok = RAD .. "nav1_display_horizontal", nav2_ok = RAD .. "nav2_display_horizontal",
    nav1_has_dme = RAD .. "nav1_has_dme", nav2_has_dme = RAD .. "nav2_has_dme",
    nav1_freq = "sim/cockpit2/radios/actuators/nav1_frequency_hz",
    nav2_freq = "sim/cockpit2/radios/actuators/nav2_frequency_hz",
    gps_has_dme = RAD .. "gps_has_dme", gps_gp = "sim/cockpit/radios/gps_has_glideslope",
    gps_cdi = "sim/cockpit/radios/gps_cdi_sensitivity", gps_seq = "sim/cockpit/radios/gps_sequencing",
    f_ahrs = FAIL .. "rel_g_arthorz", f_mag = FAIL .. "rel_g_magmtr", f_adc = FAIL .. "rel_adc_comp",
    f_asi = FAIL .. "rel_g_asi", f_alt = FAIL .. "rel_g_alt", f_vvi = FAIL .. "rel_g_vvi",
    f_gps = FAIL .. "rel_gps", f_gps430 = FAIL .. "rel_g430_gps1",
    utc_h = "sim/cockpit2/clock_timer/zulu_time_hours", utc_m = "sim/cockpit2/clock_timer/zulu_time_minutes",
    utc_s = "sim/cockpit2/clock_timer/zulu_time_seconds",
}
local OTHER = {
    bus = "sim/cockpit2/electrical/bus_volts", battery = "sim/cockpit2/electrical/battery_on",
    ground = "sim/flightmodel/failures/onground_any", paused = "sim/time/paused",
    baro = "sim/cockpit2/gauges/actuators/barometer_setting_in_hg_pilot",
    lat = "sim/flightmodel/position/latitude", lon = "sim/flightmodel/position/longitude",
    gps_id = RAD .. "gps_nav_id", nav1_id = RAD .. "nav1_nav_id", nav2_id = RAD .. "nav2_nav_id",
}

function M.init(util)
    U = util
    for _, set in ipairs({ FLOATS, INTS, OTHER }) do
        for k, name in pairs(set) do H[k] = U.find(name) end
    end
    CMD[0] = U.find_cmd("sim/autopilot/hsi_select_nav_1")
    CMD[1] = U.find_cmd("sim/autopilot/hsi_select_nav_2")
    CMD[2] = U.find_cmd("sim/autopilot/hsi_select_gps")
end

local function bit(t, v) return math.floor(t / v) % 2 == 1 end

-- type bits: VOR 4, ILS 8, LOC 16, glideslope 32. Without a named station the
-- frequency decides: 108.10 to 111.95 with an odd tenth is a localizer.
function M.nav_flags(t, freq)
    if bit(t, 8) or bit(t, 16) then return true, bit(t, 32) end
    if bit(t, 4) then return false, false end
    return freq >= 10810 and freq <= 11195 and math.floor(freq / 10) % 2 == 1, false
end

local SCALE = { [0] = "OCN", "ENR", "TERM", "DPRT", "MAPR", "APR", "RNP AR", "LNAV",
    "LNAV+V", "L/VNAV", "LP", "LPV", "LP+V", "GLS" }

-- "NO GP": a GPS approach had a glidepath and lost it (own rule, as in the G5)
local gp_seen, gp_t = false, 0
local function no_gp(D, dt)
    local app = D.src == 2 and D.gps_cdi >= 5
    local now = app and (D.gps_gp ~= 0 or D.show_v ~= 0)
    if not app then gp_seen = false elseif now then gp_seen = true end
    local lost = gp_seen and not now and D.show_h ~= 0 and D.gps_seq ~= 2 and D.fromto ~= 2
    gp_t = lost and gp_t + dt or 0
    return gp_t >= 2
end

-- one navigation picture for all pages: what the needle belongs to
local function navigation(D, dt)
    D.gps_ok = D.f_gps ~= 6 and D.f_gps430 ~= 6
    D.gps_wpt = D.gps_ok and (D.gps_has_dme ~= 0 or D.gps_dme > 0)
    D.gps_name = D.gps_wpt and U.gets(H.gps_id, 24) or nil
    local n = {}
    D.nav = n
    if D.src == 2 then
        n.gps, n.label, n.name = true, "GPS", "GPS"
        n.obs = D.gps_seq == 1
        n.course = (n.obs or not D.gps_wpt) and D.crs or D.gps_dtk
        n.valid = D.gps_ok and D.show_h ~= 0
        n.phase = D.gps_ok and (SCALE[D.gps_cdi] or "ENR") or nil
        n.mode = D.gps_seq == 1 and "OBS" or D.gps_seq == 2 and "SUSP" or nil
        n.id = D.gps_name
        n.dis, n.min = D.gps_wpt and D.gps_dme or nil, D.gps_wpt and D.gps_min or nil
        n.no_vert = no_gp(D, dt) and "NO GP" or nil
        n.xtk = D.gps_xtk
    else
        no_gp(D, dt)
        local k = D.src == 1 and "nav2" or "nav1"
        local loc, gs = M.nav_flags(D[k .. "_type"], D[k .. "_freq"])
        n.second = D.src == 1
        n.loc = loc
        n.name = (loc and "LOC" or "VOR") .. (n.second and "2" or "1")
        n.label = n.name
        n.course = D.crs
        n.valid = D.show_h ~= 0
        n.id = n.valid and U.gets(H[k .. "_id"], 24) or nil
        if D[k .. "_has_dme"] ~= 0 then n.dis, n.min = D[k .. "_dme"], D[k .. "_min"] end
        n.no_vert = loc and D.show_v == 0 and (gs or D[k .. "_gsf"] ~= 0) and "NO GS" or nil
        n.bearing = n.valid and not loc and D[k .. "_brg"] or nil
    end
    if n.id == "" then n.id = nil end
    n.vert = n.valid and D.show_v ~= 0 and not n.no_vert
end

function M.read(dt)
    local D = M.D
    for k in pairs(FLOATS) do D[k] = U.getf(H[k], 0) end
    for k in pairs(INTS) do D[k] = U.geti(H[k], 0) end
    D.bus0 = U.getfa(H.bus, 0, 0)
    D.battery_on = U.getia(H.battery, 0, 0) ~= 0
    D.on_ground = U.geti(H.ground, 1) ~= 0
    D.paused = U.geti(H.paused, 0) ~= 0
    D.baro = U.getf(H.baro, 29.92)
    D.lat = H.lat and XPLMGetDatad(H.lat) or 0
    D.lon = H.lon and XPLMGetDatad(H.lon) or 0
    D.hdg, D.track, D.crs, D.gps_dtk = D.hdg % 360, D.track % 360, D.crs % 360, D.gps_dtk % 360
    D.ias = math.abs(D.ias)
    -- the HSI has its own sensors: X-Plane's AHRS failure must not freeze its heading
    if D.f_ahrs == 6 then D.hdg = D.mag_psi % 360 end
    navigation(D, D.paused and 0 or dt or 0)
    if M.std_prev and math.abs(D.baro - 29.92) > 0.004 then M.std_prev = nil end
    D.std = M.std_prev ~= nil
    return D
end

function M.next_source()
    U.cmd_once(CMD[(M.D.src + 1) % 3])
end

-- fields: what the small knob and the keypad change
local function field(key, label, unit, digits, dec, min, max, step, more)
    local f = { key = key, label = label, unit = unit, digits = digits, dec = dec, min = min, max = max, step = step }
    for k, v in pairs(more or {}) do f[k] = v end
    f.get = f.get or function() return M.D[key] or 0 end
    f.set = f.set or function(v)
        if f.locked and f.locked() then return end
        if f.wrap then v = v % 360 end
        v = U.clamp(v, f.min, f.max)
        U.setf(H[key], v)
        M.D[key] = v
    end
    f.turn = f.turn or function(n)
        local k = U.round(f.get() / step) + n
        f.set(k * step)
    end
    f.text = f.text or function(v)
        v = v or f.get()
        if f.wrap then v = U.round(v) % 360 if v == 0 then v = 360 end return string.format("%03d°", v) end
        return string.format("%." .. dec .. "f", v) .. unit
    end
    return f
end
M.new_field = field

M.fields = {
    -- pushing the knob goes to standard pressure and back
    baro = field("baro", "Baro", " IN", 4, 2, 28.0, 31.5, 0.01, { sync = function()
        local prev = M.std_prev
        if prev then M.std_prev = nil return prev end
        M.std_prev = M.D.baro
        return 29.92
    end }),
    alt_bug = field("alt_bug", "Altitude", " FT", 5, 0, 0, 20000, 100,
        { sync = function() return U.round(M.D.alt / 100) * 100 end }),
    hdg_bug = field("hdg_bug", "Heading", "", 3, 0, 0, 360, 1,
        { wrap = true, sync = function() return U.round(M.D.hdg) end }),
    -- the GPS sets its own course, except in OBS mode; a push centers a VOR
    crs = field("crs", "Course", "", 3, 0, 0, 360, 1, { wrap = true,
        locked = function() return M.D.nav ~= nil and M.D.nav.gps == true and not M.D.nav.obs end,
        sync = function() return M.D.nav and M.D.nav.bearing and U.round(M.D.nav.bearing) or M.D.crs end }),
}

return M
