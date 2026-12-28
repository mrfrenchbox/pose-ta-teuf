--!strict
-- Le mode histoire, chapitre 0 : ta première teuf, chez Ksam Ostranyt. L'infoline appelle, on roule jusqu'au point,
-- on finit à pied, puis l'équipe demande quatre coups de main qui apprennent le jeu. Voir docs/histoire.md.

local Deroule = require("teuf_deroule")
local Jeu = require("teuf_jeu")
local MissionFlow = require("mission_flow")
local Objectif = require("teuf_objectif")
local Plan = require("teuf_plan")
local PromptHub = require("prompt_hub")
local Regisseur = require("teuf_regisseur")
local Show = require("teuf_show")
local Site = require("teuf_site")
local T = require("teuf_textes").t
local Telephone = require("teuf_telephone")
local Touches = require("teuf_touches")
local Trip = require("teuf_trip")

local Histoire = {}
Histoire.__index = Histoire

type Dechet = { at: Plan.Vec, h: string? }
type Suite = { [string]: any }

local NOM = "Ksam Ostranyt"
local MONTE, PLEIN_FEU, MATIN = Deroule.MOMENTS[3], Deroule.MOMENTS[4], Deroule.MOMENTS[5]
local LIEU = { x = Trip.PLACE.x, y = Trip.PLACE.y, z = 10 }
local TERRAIN = { x = -4257, y = 5570, z = 108.2 } -- le rond plat de l'aérodrome, trouvé par le voyage le 29.12.2026
local PRES, LOIN = 260, 360 -- mètres du point : l'équipe monte, on peut se garer ; on est reparti
local RETENTE_POSE = 2 -- secondes entre deux essais de montage, le temps que le sol se charge
local PISTE = 16 -- mètres du mur : on y est
local PORTEE = 3.5 -- mètres pour agir
local FORT, BAS = 0, 0.55 -- éloignement du son, part de la portée du mur
local ATTENTE = { appel = 60, retente = 10, balade = 20, souffle = 12, regie = 150, matin = 20 } -- secondes
local APPEL = {
    { texte = "Salut, c'est l'infoline. Ce soir, ça tape.", duree = 4 },
    { texte = "Le point est sur ta carte. Gare-toi loin, finis à pied, au son.", duree = 5 },
    { texte = "Viens léger, repars propre. À tout à l'heure.", duree = 4 },
}
local MANQUE = "Ce soir, ça tape. Le point est sur ta carte. Gare-toi loin, finis à pied."
local PLUS_TARD = { { texte = "Rien ce soir. La prochaine, c'est peut-être la tienne.", duree = 5 } }
local CADEAU = "Merci pour le coup de main. On te laisse deux vieux caissons, et ce numéro. À toi de jouer."

-- Ce qui traîne au petit matin : modèle, mètres devant le mur, mètres à droite.
local DECHETS = {
    { "prop_am_rub_trash_02a", 5, -3 }, { "prop_am_rub_beer_pack_01a", 7, 2.5 }, { "prop_am_rub_litter_10a", 9, -1 },
    { "prop_am_rub_trash_02b", 11, 4 }, { "prop_am_rub_litter_06a", 12.5, -4 },
}

export type Outils = {
    mode: any,
    partir: () -> boolean, -- « Y aller tout de suite » : le voyage, sans la route ; faux si le joueur ne peut pas
    poser: (at: Plan.Vec, facing: number) -> boolean, -- monte la teuf ici, sans voyage ; faux si le sol n'est pas prêt
    en_route: () -> boolean,
    teuf: () -> any, -- la teuf posée, ou nil
    vider: () -> (), -- les danseurs rentrent chez eux
    remballer: () -> (),
}

function Histoire.modeles(): { string }
    local out = {}
    for _, d in DECHETS do
        table.insert(out, d[1] :: string)
    end
    return out
end

function Histoire.new(o: Outils): any
    local lu = vise.storage.get("histoire")
    local self = setmetatable({
        o = o, objectif = Objectif.new(Jeu.call), actions = {} :: { any }, dechets = {} :: { Dechet }, sur_place = false,
        chapitre = if type(lu) == "table" and type(lu.chapitre) == "number" then lu.chapitre else 0,
        regie = Regisseur.nouveau(), compte = nil :: number?, flow = nil :: any, telephone = nil :: any,
    }, Histoire)
    self.telephone = Telephone.new(Jeu.say, function() self:rappel() end)
    self.flow = MissionFlow.new("teuf_ksam", {
        on_transition = function() self:ranger() end,
        on_complete = function() self:reussir() end,
        on_fail = function(raison) self:abandonner(raison) end,
        on_abort = function(raison) self:abandonner(raison) end,
    })
    for nom, etape in self:etapes() do
        self.flow:state(nom, etape)
    end
    return self
end

function Histoire:active(): boolean
    return self.flow:is_running()
end

function Histoire:finie(): boolean
    return self.chapitre >= 1
end

-- Le bouton du jeu à cet endroit. Il s'en va à l'étape suivante.
function Histoire:action(nom: string, at: Plan.Vec, texte: string | () -> string, fait: () -> ())
    table.insert(self.actions, PromptHub.register({ id = "teuf_" .. nom, pos = { at.x, at.y, at.z + 1 }, range = PORTEE,
        text = if type(texte) == "function" then texte else T(texte), cooldown_s = 0.5, on_press = fait }))
end

function Histoire:ranger()
    for _, a in self.actions do
        a:remove()
    end
    self.actions = {}
    self.objectif:effacer()
end

local function proche(at: Plan.Vec, x: number, y: number, rayon: number): boolean
    return (at.x - x) ^ 2 + (at.y - y) ^ 2 < rayon ^ 2
end

local function secondes(ctx: any): number
    return ctx:elapsed_ms() / 1000
end

-- ---- la route ----
function Histoire:etapes_route(): Suite
    local o, objectif = self.o, self.objectif
    local arrive, prochain = false, 0 -- l'appel est fini ; prochain essai de départ
    return {
        appel = {
            on_enter = function()
                arrive = false
                self.telephone:appel("recu", APPEL, MANQUE, function() arrive = true end)
            end,
            on_tick = function(ctx)
                if arrive or secondes(ctx) > ATTENTE.appel then
                    ctx:transition("route")
                end
            end,
        },
        route = {
            on_enter = function()
                objectif:montrer("Rejoins le point, au nord", LIEU, true)
            end,
            on_tick = function(ctx)
                local _, at = Jeu.joueur()
                if at and proche(at, LIEU.x, LIEU.y, PRES) then
                    ctx:transition("garer")
                end
            end,
        },
        garer = {
            on_enter = function()
                prochain = 0
                objectif:montrer("Gare-toi et descends, tu finis à pied")
            end,
            -- La teuf se monte pendant qu'on arrive : on la trouve à pied, au son, sans téléportation.
            on_tick = function(ctx)
                local ped, at = Jeu.joueur()
                if not ped or not at then
                    return
                elseif not proche(at, LIEU.x, LIEU.y, LOIN) then
                    ctx:transition("route")
                elseif not o.teuf() then
                    if secondes(ctx) >= prochain then
                        prochain = secondes(ctx) + RETENTE_POSE
                        o.poser(TERRAIN, Plan.heading_to(at.x, at.y, TERRAIN.x, TERRAIN.y))
                    end
                else
                    self.sur_place = true
                    if not Jeu.en_voiture(ped) then
                        ctx:transition("son")
                    end
                end
            end,
        },
        montage = {
            on_tick = function(ctx)
                if o.en_route() then
                    return
                elseif o.teuf() then
                    self.sur_place = true
                    ctx:transition("son")
                else
                    ctx:fail("La teuf n'a pas pu se monter, réessaie")
                end
            end,
        },
        son = {
            on_enter = function()
                objectif:montrer("Suis le son", o.teuf().center)
            end,
            on_tick = function(ctx)
                local _, at = Jeu.joueur()
                local mur = o.teuf().center
                if at and proche(at, mur.x, mur.y, PISTE) then
                    ctx:transition("balade")
                end
            end,
        },
        balade = {
            on_enter = function()
                Jeu.say(NOM, "Bienvenue ! Balade-toi, on t'appelle si on a besoin")
            end,
            on_tick = function(ctx)
                if secondes(ctx) > ATTENTE.balade then
                    ctx:transition("groupe")
                end
            end,
        },
    }
end

-- ---- les coups de main ----
function Histoire:baisser()
    if self.flow:current_state() == "voisins" then
        self:scene().recul = BAS
        Jeu.say(NOM, "Voilà, on laisse passer la patrouille")
        self.flow:transition("patrouille")
    end
end

function Histoire:envoyer()
    local pos = self:temps()
    local verdict
    self.regie, verdict = Regisseur.envoyer(self.regie, pos)
    if verdict == "bien" then
        Touches.vibrer(Jeu.call, 500, 255)
        Jeu.say(NOM, if self.regie.bons >= Regisseur.BUT then "Propre ! T'as l'œil" else "Oui ! Encore, à la prochaine phrase")
    elseif verdict == "tot" then
        Jeu.say(NOM, "Trop tôt. Attends que la lumière tombe, et compte avec")
    end
end

-- Chaque temps du compte à rebours se sent dans la manette, de plus en plus fort.
function Histoire:compter(pos: number)
    local compte = Regisseur.decompte(pos)
    if compte and compte ~= self.compte then
        Touches.vibrer(Jeu.call, 90, 200 - compte * 30)
    end
    self.compte = compte
end

-- Où en est la musique, en temps.
function Histoire:temps(): number
    local song, ms = self.o.teuf().son:ecoute()
    return Show.moment(song, ms).pos
end

function Histoire:scene(): any
    return self.o.mode.scene
end

function Histoire:etapes_nuit(): Suite
    local o, objectif = self.o, self.objectif
    local groupe = Deroule.souci("groupe") :: Deroule.Souci
    return {
        groupe = {
            on_enter = function(ctx)
                local at = o.teuf().reperes.groupe
                self:scene().coupe = true
                Jeu.alerter()
                Jeu.say(NOM, groupe.alerte)
                objectif:montrer("Relance le groupe, derrière le mur", at)
                self:action("groupe", at, groupe.choix, function()
                    self:scene().coupe = false
                    Jeu.say(NOM, groupe.regle)
                    ctx:transition("souffle")
                end)
            end,
        },
        souffle = {
            on_tick = function(ctx)
                if secondes(ctx) > ATTENTE.souffle then
                    ctx:transition("voisins")
                end
            end,
        },
        voisins = {
            on_enter = function()
                local at = o.teuf().reperes.dj
                Jeu.alerter()
                Jeu.say(NOM, "Des voisins ont appelé, une patrouille tourne")
                objectif:montrer("Baisse le son à la régie, ou dans le menu : {menu}", at)
                self:action("son", at, "Baisser le son", function() self:baisser() end)
            end,
        },
        patrouille = {
            on_tick = function(ctx)
                if secondes(ctx) > ATTENTE.souffle then
                    self:scene().recul = FORT
                    Jeu.say(NOM, "Ça se calme, la police s'éloigne")
                    ctx:transition("lumieres")
                end
            end,
        },
        lumieres = {
            on_enter = function(ctx)
                local at = o.teuf().reperes.lumieres
                objectif:montrer("Prends la régie lumière, juste un morceau", at)
                self:action("lumieres", at, "Prendre les lumières", function() ctx:transition("regie") end)
            end,
        },
        regie = {
            on_enter = function()
                self.regie = Regisseur.nouveau()
                self:scene().moment = table.clone(PLEIN_FEU)
                objectif:montrer("La lumière tombe, tu comptes, et tu envoies tout au retour du kick", o.teuf().reperes.lumieres)
                self:action("envoi", o.teuf().reperes.lumieres, function()
                    return T(Regisseur.consigne(self.regie, self:temps()))
                end, function() self:envoyer() end)
            end,
            on_tick = function(ctx)
                local pos = self:temps()
                self:scene().moment.energie = Regisseur.energie(self.regie, pos)
                self:compter(pos)
                if self.regie.bons >= Regisseur.BUT then
                    ctx:transition("matin")
                elseif secondes(ctx) > ATTENTE.regie then
                    Jeu.say(NOM, "C'est déjà bien, pour une première")
                    ctx:transition("matin")
                end
            end,
        },
    }
end

-- ---- le petit matin ----
function Histoire:ramasser(d: Dechet)
    if d.h then
        Jeu.delete_entity(d.h)
    end
    table.remove(self.dechets, table.find(self.dechets, d))
    local reste = self.dechets[1]
    if reste then
        self.objectif:montrer("Ramasse ce qui traîne", reste.at)
    else
        self.flow:transition("demontage")
    end
end

function Histoire:etapes_matin(): Suite
    local o, objectif = self.o, self.objectif
    return {
        matin = {
            on_enter = function()
                self:scene().moment = MATIN
                o.mode:annoncer(MATIN)
            end,
            on_tick = function(ctx)
                if secondes(ctx) > ATTENTE.matin then
                    ctx:transition("ramassage")
                end
            end,
        },
        ramassage = {
            on_enter = function(ctx)
                self:scene().coupe = true
                o.vider()
                Jeu.say(NOM, "On coupe. Un coup de main pour ramasser ?")
                if #self.dechets == 0 then
                    ctx:transition("demontage")
                    return
                end
                objectif:montrer("Ramasse ce qui traîne", self.dechets[1].at)
                for i, d in self.dechets do
                    if d.h then
                        Jeu.call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", d.h, true)
                    end
                    local action
                    self:action("dechet" .. i, d.at, "Ramasser", function()
                        action:remove()
                        self:ramasser(d)
                    end)
                    action = self.actions[#self.actions]
                end
            end,
        },
        demontage = {
            on_enter = function(ctx)
                local t = o.teuf()
                local at = Site.world(t.center, t.heading, { 0, 1.5, 0 })
                Jeu.say(NOM, "Terrain propre, on reviendra")
                objectif:montrer("Remballe le mur avec l'équipe", at)
                self:action("mur", at, "Remballer", function() ctx:complete() end)
            end,
        },
    }
end

function Histoire:etapes(): Suite
    local out = {}
    for _, suite in { self:etapes_route(), self:etapes_nuit(), self:etapes_matin() } do
        for nom, etape in suite do
            out[nom] = etape
        end
    end
    return out
end

-- ---- début et fin ----
function Histoire:commencer(etape: string)
    self.o.mode.scene = { moment = MONTE, coupe = false, recul = FORT }
    self.sur_place, self.dechets = false, {}
    self.flow:start(etape)
    self.flow:context():guard_player_death(true, "On reprendra plus tard")
end

function Histoire:fermer()
    self:ranger()
    self.sur_place, self.dechets = false, {}
    self.o.mode.scene = nil
end

function Histoire:reussir()
    self.o.remballer()
    self:fermer()
    self.chapitre = math.max(1, self.chapitre)
    vise.storage.set("histoire", { chapitre = self.chapitre })
    self.o.mode:commencer()
    self.telephone:ecrire(CADEAU)
end

function Histoire:abandonner(raison: string)
    self:fermer()
    if not string.match(raison, "^script_") then -- le script se recharge : rien à dire
        Jeu.say("Histoire", raison)
    end
end

-- Le joueur appelle l'infoline de lui-même : c'est aussi une façon de commencer.
function Histoire:rappel()
    if self:active() then
        self.telephone:appel("donne", APPEL, nil, function() end)
    elseif self:finie() or self.o.teuf() or self.o.en_route() then
        self.telephone:appel("donne", PLUS_TARD, nil, function() end)
    else
        self.telephone:appel("donne", APPEL, nil, function() end)
        self:commencer("route")
    end
end

-- ---- branché au script principal ----
-- La teuf de l'histoire se monte : ajoute aux objets à poser ce qui traînera au matin, caché jusque-là.
function Histoire:prevoir(t: any, sol: (x: number, y: number, z: number) -> number)
    self.dechets = {}
    for _, d in DECHETS do
        local x, y = Plan.offset(t.center.x, t.center.y, t.heading, d[2] :: number, d[3] :: number)
        local dechet: Dechet = { at = { x = x, y = y, z = sol(x, y, t.center.z) }, h = nil }
        table.insert(self.dechets, dechet)
        local hash = vise.mm3_64(d[1] :: string)
        if Jeu.loaded(hash) then
            table.insert(t.jobs, { kind = "extra", hash = hash, at = dechet.at, heading = x % math.pi, tries = 0, ready = function(h)
                Jeu.call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", h, false, false, false)
                Jeu.call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, false)
                dechet.h = h
            end })
        end
    end
end

-- Les lignes du menu : le texte, et l'action.
function Histoire:lignes(): { { string } }
    if not self:active() then
        return { { if self:finie() then T("Revivre la teuf de Ksam") else T("Histoire : ta première teuf"), "histoire_debut" } }
    end
    local out, etape = {}, self.flow:current_state()
    if etape == "voisins" then
        table.insert(out, { T("Baisser le son"), "histoire_baisser" })
    elseif etape == "appel" or etape == "route" or etape == "garer" then
        table.insert(out, { T("Y aller tout de suite"), "histoire_direct" })
    end
    table.insert(out, { T("Réglages"), "reglages" })
    table.insert(out, { T("Laisser tomber pour ce soir"), "histoire_stop" })
    return out
end

function Histoire:choisir(choix: string)
    if choix == "histoire_debut" and not self:active() then
        Jeu.say("Histoire", "Ton téléphone sonne")
        self:commencer("appel")
    elseif choix == "histoire_baisser" then
        self:baisser()
    elseif choix == "histoire_direct" and self:active() and self.o.partir() then
        self.flow:transition("montage")
    elseif choix == "histoire_stop" then
        self:laisser("Pas de souci, l'infoline reste ouverte")
    end
end

-- On arrête là. L'équipe garde son mur : il disparaît avec elle.
function Histoire:laisser(raison: string)
    local posee = self.sur_place
    self.flow:abort(raison)
    if posee and self.o.teuf() then
        self.o.remballer()
    end
end

-- À chaque image.
function Histoire:tick(dt: number, now: number)
    PromptHub.tick(dt)
    self.objectif:tick(now, not self.o.mode.reglages:valeur("flashs"))
    if not self:active() then
        return
    elseif self.sur_place and not self.o.teuf() then
        self.flow:fail("L'équipe a remballé sans toi. Tu pourras revenir")
        return
    end
    self.flow:tick(dt)
end

-- La phrase de l'objectif, si le jeu ne l'affiche pas lui-même.
function Histoire:a_ecrire(): string?
    return self.objectif:a_ecrire()
end

return Histoire
