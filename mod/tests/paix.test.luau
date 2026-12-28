local T = require("vise_test")
local Paix = require("teuf_paix")

-- Un faux jeu : note chaque appel, et répond 5 au plafond de recherche.
local appels, dits
local function call(name, _sig, ...)
    table.insert(appels, { name, ... })
    if name == "PLAYER::GET_MAX_WANTED_LEVEL" then
        return 5
    end
    return nil
end
local function say(_titre, texte) table.insert(dits, texte) end
local function nombre(name)
    local n = 0
    for _, a in appels do
        if a[1] == name then n += 1 end
    end
    return n
end
local function dernier(name)
    for i = #appels, 1, -1 do
        if appels[i][1] == name then return appels[i] end
    end
    return nil
end

local PISTE = { x = 0, y = 0, z = 0 }

T.test("pendant la teuf, la police laisse le joueur tranquille, puis tout revient", function()
    appels, dits = {}, {}
    local paix = Paix.new(call, say)
    paix:tick(0, true, "ped", { x = 500, y = 0, z = 0 }, PISTE)
    T.equal(dernier("PLAYER::SET_MAX_WANTED_LEVEL")[2], 0)
    T.equal(dernier("PLAYER::SET_POLICE_IGNORE_PLAYER")[3], true)
    T.equal(nombre("PLAYER::CLEAR_PLAYER_WANTED_LEVEL"), 1)
    paix:tick(0.5, true, "ped", { x = 500, y = 0, z = 0 }, PISTE)
    T.equal(nombre("PLAYER::CLEAR_PLAYER_WANTED_LEVEL"), 1, "une fois par seconde, pas à chaque image")
    paix:tick(1.2, true, "ped", { x = 500, y = 0, z = 0 }, PISTE)
    T.equal(nombre("PLAYER::CLEAR_PLAYER_WANTED_LEVEL"), 2)
    paix:tick(2, false, "ped", nil, nil)
    T.equal(dernier("PLAYER::SET_MAX_WANTED_LEVEL")[2], 5, "le plafond d'avant revient")
    T.equal(dernier("PLAYER::SET_POLICE_IGNORE_PLAYER")[3], false)
end)

T.test("près de la piste, on ne tire pas ; loin, si", function()
    appels, dits = {}, {}
    local paix = Paix.new(call, say)
    paix:tick(0, true, "ped", { x = Paix.ZONE + 10, y = 0, z = 0 }, PISTE)
    T.equal(nombre("PLAYER::DISABLE_PLAYER_FIRING"), 0)
    paix:tick(0.1, true, "ped", { x = 20, y = 0, z = 0 }, PISTE)
    paix:tick(0.2, true, "ped", { x = 20, y = 0, z = 0 }, PISTE)
    T.equal(nombre("PLAYER::DISABLE_PLAYER_FIRING"), 2, "à chaque image dans la zone")
    T.equal(#dits, 1, "le message ne s'affiche qu'en entrant")
    paix:tick(0.3, true, "ped", { x = Paix.ZONE + 10, y = 0, z = 0 }, PISTE)
    T.equal(nombre("PLAYER::DISABLE_PLAYER_FIRING"), 2)
end)

T.test("sur la route du tutoriel, pas encore de piste : pas de police, mais on peut tirer", function()
    appels, dits = {}, {}
    local paix = Paix.new(call, say)
    paix:tick(0, true, "ped", { x = 0, y = 0, z = 0 }, nil)
    T.equal(dernier("PLAYER::SET_MAX_WANTED_LEVEL")[2], 0)
    T.equal(nombre("PLAYER::DISABLE_PLAYER_FIRING"), 0)
end)
