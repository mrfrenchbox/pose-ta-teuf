local T = require("vise_test")
local Histoire = require("teuf_histoire")
local Mode = require("teuf_mode")
local PhoneComms = require("phone_comms")
local PromptHub = require("prompt_hub")
local Show = require("teuf_show")
local Touches = require("teuf_touches")
local Trip = require("teuf_trip")

-- Un faux jeu : le joueur est où on le met, et appuie sur le bouton affiché quand on le demande.
local boutons, appui, suivant = {}, false, 0
PromptHub.hooks.prompt_at = function(x, y, z, texte)
    suivant += 1
    boutons[suivant] = { x = x, y = y, z = z, texte = texte }
    return suivant, nil
end
PromptHub.hooks.prompt_exists = function(id) return boutons[id] ~= nil end
PromptHub.hooks.prompt_set_text = function(id, texte) boutons[id].texte = texte; return true, nil end
PromptHub.hooks.prompt_remove = function(id) boutons[id] = nil; return true, nil end
PromptHub.hooks.prompt_pressed = function() return appui end

local MUR = { x = Trip.PLACE.x, y = Trip.PLACE.y, z = 5 }
local mode, histoire, teuf, voyage, now, ms, vides, posee

local function placer(x, y, voiture)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", x, y, 5)
    T.fake("PED::IS_PED_IN_ANY_VEHICLE", "b", voiture == true)
end

local function avancer(secondes)
    for _ = 1, math.ceil(secondes / 0.1) do
        now += 0.1; ms += 100
        histoire:tick(0.1, now)
        T.wait(100)
    end
end

local function bouton()
    local _, b = next(boutons)
    return b
end

local function appuyer()
    appui = true
    histoire:tick(0.1, now)
    appui = false
    avancer(0.3)
end

local function nouvelle_teuf()
    return {
        center = MUR, heading = 0, jobs = {}, son = { ecoute = function() return Show.song(nil), ms end },
        reperes = { groupe = { x = MUR.x + 7, y = MUR.y - 9, z = 5 }, dj = { x = MUR.x + 1, y = MUR.y + 15, z = 5 },
            lumieres = { x = MUR.x - 1.3, y = MUR.y + 16, z = 5 } },
    }
end

local function monde()
    T.reset()
    T.fake("PLAYER::PLAYER_PED_ID", "h", 1)
    T.fake("ENTITY::DOES_ENTITY_EXIST", "b", true)
    T.fake("STREAMING::HAS_MODEL_LOADED", "b", true)
    T.fake("VISE::_SHOW_OBJECTIVE", "u32", 9)
    placer(0, 0, true)
    vise.storage.set("histoire", nil)
    vise.storage.set("partie", nil)
    vise.storage.set("joue", nil)
    boutons, teuf, voyage, now, ms, vides, posee = {}, nil, false, 0, 0, 0, nil
    mode = Mode.new(function() end)
    histoire = Histoire.new({
        mode = mode, partir = function() voyage = true; return true end, en_route = function() return voyage end,
        poser = function(at, facing) posee = { at = at, facing = facing }; teuf = nouvelle_teuf(); return true end,
        teuf = function() return teuf end, vider = function() vides += 1 end, remballer = function() teuf = nil end,
    })
    mode.histoire = histoire
end

-- La teuf est montée, le joueur est déposé au loin.
local function arriver()
    teuf = nouvelle_teuf()
    histoire:prevoir(teuf, function() return 5 end)
    for i, job in teuf.jobs do job.ready("dechet" .. i) end
    voyage = false
end

T.test("l'appel, la route, on se gare, on descend", function()
    monde()
    histoire:choisir("histoire_debut")
    T.equal(histoire.flow:current_state(), "appel")
    T.equal(mode:installation(), "ksam")
    avancer(1)
    T.truthy(PhoneComms.find("teuf_infoline"):answer())
    avancer(16)
    T.equal(histoire.flow:current_state(), "route")
    T.assert_called("MAP::BLIP_ADD_FOR_COORDS")
    placer(MUR.x + 200, MUR.y, true); avancer(1)
    T.equal(histoire.flow:current_state(), "garer")
    T.truthy(posee, "la teuf se monte pendant qu'on arrive")
    T.equal(voyage, false)
    T.truthy(posee.facing > 0, "le mur regarde le joueur, qui arrive par l'est")
    placer(MUR.x + 900, MUR.y, true); avancer(0.5)
    T.equal(histoire.flow:current_state(), "route")
    placer(MUR.x + 200, MUR.y, false); avancer(0.5)
    T.equal(voyage, false, "pas de téléportation : on finit à pied")
    T.equal(histoire.flow:current_state(), "son")
end)

T.test("si le sol n'est pas encore chargé, l'équipe réessaie", function()
    monde()
    local essais = 0
    histoire.o.poser = function() essais += 1; if essais < 3 then return false end; teuf = nouvelle_teuf(); return true end
    histoire:choisir("histoire_debut")
    avancer(1); PhoneComms.find("teuf_infoline"):answer(); avancer(16)
    placer(MUR.x + 200, MUR.y, false); avancer(5)
    T.equal(essais, 3)
    T.equal(histoire.flow:current_state(), "son")
end)

T.test("on suit le son jusqu'à la piste, puis le groupe cale", function()
    arriver(); placer(MUR.x, MUR.y + 75); avancer(1)
    T.equal(histoire.flow:current_state(), "son")
    T.equal(mode:coupure(), false)
    placer(MUR.x, MUR.y + 12); avancer(21)
    T.equal(histoire.flow:current_state(), "groupe")
    T.equal(mode:coupure(), true)
    avancer(0.5)
    T.equal(bouton(), nil) -- trop loin du groupe
    placer(MUR.x + 7, MUR.y - 8); avancer(0.5)
    T.equal(bouton().texte, "Relancer le groupe")
    appuyer()
    T.equal(mode:coupure(), false)
end)

T.test("les voisins appellent : on baisse à la régie, puis ça remonte", function()
    avancer(13)
    T.equal(histoire.flow:current_state(), "voisins")
    placer(MUR.x + 1, MUR.y + 14); avancer(0.5)
    appuyer()
    T.truthy(mode:recul(100) > 50)
    avancer(13)
    T.equal(mode:recul(100), 0)
    T.equal(histoire.flow:current_state(), "lumieres")
end)

T.test("trois bons envois à la régie lumière, et le jour se lève", function()
    placer(MUR.x - 1.3, MUR.y + 15); avancer(0.5)
    T.equal(bouton().texte, "Prendre les lumières")
    appuyer()
    T.equal(histoire.flow:current_state(), "regie")
    local creux = false
    for _ = 1, 600 do
        if histoire.flow:current_state() ~= "regie" then break end
        creux = creux or mode:moment().energie < 0.3
        local b = bouton()
        if b and b.texte == "Envoie !" then appuyer() else avancer(0.1) end
    end
    T.truthy(creux)
    T.assert_not_called("PAD::SET_CONTROL_SHAKE") -- au clavier, rien ne vibre
    T.equal(histoire.flow:current_state(), "matin")
    T.equal(mode:moment().jour, true)
end)

T.test("on ramasse tout, on remballe, et on repart avec deux vieux caissons", function()
    avancer(21)
    T.equal(histoire.flow:current_state(), "ramassage")
    T.equal(vides, 1)
    T.equal(mode:coupure(), true)
    T.equal(#histoire.dechets, 5)
    for _ = 1, 5 do
        local d = histoire.dechets[1]
        placer(d.at.x, d.at.y); avancer(1)
        T.equal(bouton().texte, "Ramasser")
        appuyer(); avancer(1)
    end
    T.equal(histoire.flow:current_state(), "demontage")
    placer(MUR.x, MUR.y + 2); avancer(0.5)
    local avant = T.log_count("Merci pour le coup de main")
    appuyer()
    T.equal(T.log_count("Merci pour le coup de main"), avant) -- le SMS suffit, pas de message en double
    T.equal(teuf, nil); T.equal(histoire:active(), false); T.equal(bouton(), nil)
    T.equal(vise.storage.get("histoire").chapitre, 1)
    T.equal(mode:active(), true)
    T.equal(mode:caissons(), 2)
    T.truthy(string.find(histoire:lignes()[1][1], "Revivre"))
end)

T.test("si la teuf disparaît, l'histoire s'arrête proprement et peut recommencer", function()
    monde()
    histoire:choisir("histoire_debut"); avancer(0.5)
    histoire:choisir("histoire_direct"); avancer(0.5)
    arriver(); avancer(0.5)
    T.equal(histoire.flow:current_state(), "son")
    teuf = nil; avancer(0.5)
    T.equal(histoire:active(), false); T.equal(mode.scene, nil)
    T.equal(mode:installation(), "ksam") -- le mode libre d'avant
    histoire:choisir("histoire_debut")
    T.equal(histoire:active(), true)
    histoire:choisir("histoire_stop")
    T.equal(histoire:active(), false)
end)

T.test("si le voyage rate, on le dit et on sort", function()
    monde()
    histoire:choisir("histoire_debut")
    histoire:choisir("histoire_direct"); avancer(0.3)
    voyage = false; avancer(0.3)
    T.equal(histoire:active(), false)
end)

T.test("mourir en route arrête l'histoire", function()
    monde()
    histoire:choisir("histoire_debut"); avancer(0.3)
    T.fake("ENTITY::IS_ENTITY_DEAD", "b", true); avancer(0.5)
    T.equal(histoire:active(), false)
end)

T.test("le menu propose l'histoire en premier, et laisse la partie en pause pendant qu'on la joue", function()
    monde()
    mode:commencer()
    T.fake("VISE::_SET_TEXT_LABEL", "b", true)
    T.fake("HUD::_CREATE_LOCALIZED_TEXT", "u64", 5)
    mode:menu(false, false)
    T.equal(mode:rangs()[1], "histoire_debut")
    mode:menu(false, false)
    histoire:choisir("histoire_debut")
    T.equal(mode:active(), false)
    mode:menu(false, false)
    T.equal(mode:rangs()[1], "histoire_direct")
    T.equal(table.find(mode:rangs(), "poser"), nil)
    histoire:choisir("histoire_stop")
    T.equal(mode:active(), true)
end)

T.test("à la manette, on sent le compte à rebours et l'envoi", function()
    monde()
    T.pad_axis("LY", 1); T.wait(50); Touches.tick(1e6); T.pad_axis("LY", 0)
    histoire:commencer("route"); teuf = nouvelle_teuf(); histoire.sur_place = true
    histoire.flow:transition("regie")
    placer(MUR.x - 1.3, MUR.y + 15)
    local avant = T.call_count("PAD::SET_CONTROL_SHAKE")
    for _ = 1, 200 do
        local b = bouton()
        if histoire.regie.bons == 1 then break end
        if b and b.texte == "Envoie !" and ms > 5000 then appuyer() else avancer(0.1) end
    end
    T.equal(histoire.regie.bons, 1)
    T.equal(T.call_count("PAD::SET_CONTROL_SHAKE") - avant, 5) -- quatre temps, puis l'envoi
    histoire:choisir("histoire_stop")
end)
