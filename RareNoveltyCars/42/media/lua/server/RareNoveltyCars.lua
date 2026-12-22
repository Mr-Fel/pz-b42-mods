--[[
  Rare Novelty Cars

  Scales the spawn chance of replica / novelty vehicles in every vehicle zone.
  Runs at OnLoadedMapZones: after every mod's spawn lists have loaded and after
  the save's sandbox settings are read, but before the game builds its vehicle
  spawn tables (it does that the first time a chunk needs a car).
  The original chances are remembered, so changing the setting never compounds.
]]

if isClient() then return end

local GROUPS = {
    movie = {
        "89batmobile",                          -- Batman (1989)
        "82firebirdKITT", "82firebirdKARR",     -- Knight Rider
        "81deloreanDMC12BTTF",                  -- Back to the Future
        "ECTO1", "ECTO1Burnt",                  -- Ghostbusters
        "86fordE150mm",                         -- Scooby-Doo
        "86fordE150dnd",                        -- Dumb and Dumber
        "86fordE150pd",                         -- Payday
        "83gmcG1500aTeam",                      -- The A-Team
        "67gt500e",                             -- Gone in 60 Seconds
        "73fordFalconPS", "73fordFalconPSlhd",  -- Mad Max
        "92jeepYJjp",                           -- Jurassic Park
        "82jeepJ10t",                           -- Twister
    },
    apoc = {
        "49powerWagonPA", "63Type2VanApocalypse", "79camaroAP",
    },
}

-- sandbox enum value -> multiplier (6 = never)
local MULT = { 1, 0.5, 0.2, 0.05, 0.01, 0 }
local DEFAULTS = { movie = 4, apoc = 1 }

local GROUP_OF = {}
for g, list in pairs(GROUPS) do
    for _, id in ipairs(list) do GROUP_OF["Base." .. id] = g end
end

RareNoveltyCars = RareNoveltyCars or {}
local RNC = RareNoveltyCars
RNC.orig = RNC.orig or {}   -- [zone][vehicleKey] = { entry = table, chance = number }

local function remember()
    for zoneName, zone in pairs(VehicleZoneDistribution) do
        if type(zone) == "table" and type(zone.vehicles) == "table" then
            for key, entry in pairs(zone.vehicles) do
                if GROUP_OF[key] and type(entry) == "table" then
                    RNC.orig[zoneName] = RNC.orig[zoneName] or {}
                    local o = RNC.orig[zoneName][key]
                    -- new or recreated entry: take it as the original
                    if not o or o.entry ~= entry then
                        RNC.orig[zoneName][key] = { entry = entry, chance = tonumber(entry.spawnChance) or 0 }
                    end
                end
            end
        end
    end
end

local function multiplier(group)
    local sv = SandboxVars and SandboxVars.RareNoveltyCars
    local key = (group == "movie") and "MovieCars" or "ApocalypseBuilds"
    local v = tonumber(sv and sv[key]) or DEFAULTS[group]
    return MULT[v] or 1, v
end

function RNC.apply()
    if type(VehicleZoneDistribution) ~= "table" then
        print("[RareNoveltyCars] VehicleZoneDistribution missing, doing nothing")
        return
    end
    remember()
    local m = {}
    for g in pairs(GROUPS) do m[g] = multiplier(g) end
    local scaled, removed = 0, 0
    for zoneName, list in pairs(RNC.orig) do
        local zone = VehicleZoneDistribution[zoneName]
        if type(zone) == "table" and type(zone.vehicles) == "table" then
            for key, o in pairs(list) do
                local f = m[GROUP_OF[key]] or 1
                if f <= 0 then
                    if zone.vehicles[key] ~= nil then removed = removed + 1 end
                    zone.vehicles[key] = nil
                else
                    o.entry.spawnChance = o.chance * f
                    zone.vehicles[key] = o.entry
                    if f ~= 1 then scaled = scaled + 1 end
                end
            end
        end
    end
    print(string.format("[RareNoveltyCars] movie cars x%s, apocalypse builds x%s: %d spawn entries scaled, %d removed",
        tostring(m.movie), tostring(m.apoc), scaled, removed))
end

if Events.OnLoadedMapZones then
    Events.OnLoadedMapZones.Add(RNC.apply)
else
    Events.OnInitWorld.Add(RNC.apply)
end
