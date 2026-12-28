--!strict
-- Teknivice, dans GTA VI : le mur de Ksam Ostranyt, ou un teknival.
-- F5 = monter les murs, les structures et les lumières devant soi, le son part et les gens viennent danser. Fin (END) = tout remballer.
-- Début (HOME) = écran noir, la teuf se monte sur un grand terrain, de nuit, et on arrive à pied.
-- Suppr (DELETE) = le menu : l'histoire, une partie (argent, public, police), le matos, le son, les réglages.
-- À la manette : LB + croix droite ouvre ce même menu, où tout se trouve.
-- Sans les modèles du mod (dossier mods/stream), F5 pose un petit mur avec les enceintes du jeu.
-- Sans musique à soi (dossier musique), le mur passe la radio du jeu.

local Fumee = require("teuf_fumee")
local Gens = require("teuf_gens")
local Histoire = require("teuf_histoire")
local Jeu = require("teuf_jeu")
local Ksam = require("teuf_ksam")
local Mode = require("teuf_mode")
local Paix = require("teuf_paix")
local Plan = require("teuf_plan")
local Radio = require("teuf_radio")
local Site = require("teuf_site")
local Sol = require("teuf_sol")
local Son = require("teuf_son")
local Sons = require("teuf_sons")
local T = require("teuf_textes").t
local Touches = require("teuf_touches")
local Tekni = require("teuf_tekni")
local Trip = require("teuf_trip")

-- ---- réglages ----
local BIG = { ksam = Ksam, tekni = Tekni } :: { [string]: any } -- les installations faites de nos modèles 3D
local PEOPLE = { small = 20, ksam = 30, tekni = 40 } -- multiplié par le réglage « Monde » du menu
local NIGHT = { from = 5, to = 20, hour = 23, minute = 30 } -- le teknival se vit de nuit : entre 5 h et 20 h, l'heure passe à 23 h 30
local TRAFFIC = 0.15 -- circulation autour de la teuf (1 = normale)
local WALL = {
    -- le premier que le jeu charge ; tailles mesurées en jeu : 0,75 x 2,14 m, 0,81 x 1,32 m, 0,69 x 1,35 m
    models = { "prop_am_speaker_07a", "prop_am_racing_speaker_01a", "prop_am_speaker_05a" },
    turn = math.pi, -- 0 si les enceintes tournent le dos aux danseurs
    width = 8, height = 4, max = 24, -- mètres, mètres, caissons
    ahead = 9, -- mètres entre le joueur et le mur
}
local EXTRAS = { -- autour du mur, facultatif
    { model = "prop_am_worklight_02a", ahead = 0.5, side = 6 },
    { model = "prop_am_worklight_02a", ahead = 0.5, side = -6 },
    { model = "prop_am_generator_01a", ahead = -4, side = 5 },
}
local FLOOR = {
    small = { near = 3.5, spacing = 1.9, width = 11 },
    ksam = { near = 3, spacing = 1.7, width = 10 },
    tekni = { near = 5, spacing = 2.1, width = 19 },
}
local SOUND = {
    small = { volume = 1.6, near = 9, far = 170 }, ksam = { volume = 1.8, near = 12, far = 230 }, tekni = { volume = 2, near = 16, far = 300 },
    lead = 0, -- millisecondes : plus grand si les lumières sont en retard sur le son
}
local CURTAIN = { close = 0.6, open = 3 } -- secondes, écran noir du voyage
local LEAVE_DISTANCE = 400 -- trop loin : tout est rangé
local QUIET_ROADS = {
    "VEHICLE::SET_VEHICLE_DENSITY_MULTIPLIER_THIS_FRAME", "VEHICLE::_SET_VEHICLE_DENSITY_MULTIPLIER_ON_ROADS_THIS_FRAME",
    "VEHICLE::SET_RANDOM_VEHICLE_DENSITY_MULTIPLIER_THIS_FRAME", "VEHICLE::SET_PARKED_VEHICLE_DENSITY_MULTIPLIER_THIS_FRAME",
}
local LOAD_TIMEOUT, CREATE_TIMEOUT = 25, 30
local MAX_IN_FLIGHT, CREATE_EVERY, WATCH_EVERY = 6, 0.12, 0.5

type Taille = "small" | "ksam" | "tekni"
type Job = {
    kind: "wall" | "piece" | "extra" | "ped", hash: string, at: Plan.Vec, heading: number, spot: Plan.Vec?, tries: number,
    ready: ((h: string) -> ())?,
    face: number?, -- pour la régie : le cap à garder
}
type Flight = { req: number, job: Job, since: number }
type Teuf = {
    phase: "loading" | "on", mode: Taille, models: { string },
    since: number,
    center: Plan.Vec, heading: number, player: Plan.Vec,
    wall_hash: string?,
    jobs: { Job }, flights: { Flight }, objects: { string }, dancers: { Gens.Dancer },
    walls: number, walls_left: number, people_told: boolean,
    next_create: number, next_watch: number,
    son: any, -- le DJ (teuf_son), ou la radio du jeu (teuf_radio)
    source: Plan.Vec, -- d'où sort le son
    rig: any, smoke: any,
    crew: { any }, -- les postes de la régie : le DJ, les lumières
    reperes: { [string]: Plan.Vec }, -- les endroits où l'histoire donne rendez-vous
    foule: number, -- combien de danseurs en tout
    waiting: { Job }?, -- en partie : les gens pas encore venus, ils arrivent quand le public monte
}

local clock = 0
local teuf: Teuf? = nil
local trip: any = nil -- voyage en cours vers le terrain
local dark = 0 -- écran noir du voyage, de 0 à 1
local mode: any = nil -- la partie en cours, créée plus bas
local histoire: any = nil -- pareil
local paix: any = nil -- pas de police ni de coups de feu à la teuf
local orphans: { Flight } = {} -- demandes encore en route quand la teuf a été remballée

local log, call, say = Jeu.log, Jeu.call, Jeu.say
local loaded, valid = Jeu.loaded, Jeu.valid

local function models_of(taille: Taille): { string }
    local names = table.clone(Gens.MODELES)
    if BIG[taille] then
        table.move(BIG[taille].model_names(), 1, 200, #names + 1, names)
    else
        table.move(WALL.models, 1, #WALL.models, #names + 1, names)
        for _, extra in EXTRAS do
            table.insert(names, extra.model)
        end
    end
    if #Sons.tracks == 0 then
        table.insert(names, Radio.POSTE)
    end
    if mode.scene then
        table.move(Histoire.modeles(), 1, 20, #names + 1, names)
    end
    local out = {}
    for _, name in names do
        table.insert(out, vise.mm3_64(name))
    end
    return out
end

local function request_models(t: Teuf)
    for _, hash in t.models do
        if valid(hash) and not loaded(hash) then
            call("STREAMING::REQUEST_MODEL", "u64,i32->", hash, 0)
        end
    end
end

local function release_models(t: Teuf)
    for _, hash in t.models do
        call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", hash)
    end
end

local ground = Sol.ground

-- ---- son ----
local function sound_tick(t: Teuf)
    if t.walls == 0 or t.walls_left > 0 then
        return
    end
    local x, y, z = call("CAMERA::GET_FINAL_RENDERED_CAM_COORD", "->v3")
    local _, _, yaw = call("CAMERA::GET_FINAL_RENDERED_CAM_ROT", "i32->v3", 2)
    if type(x) == "number" and type(yaw) == "number" then
        vise.audio.listener(x, y, z, yaw)
    end
    t.son:tick(t.source, mode:recul(SOUND[t.mode].far), mode:moment().genres)
end

-- ---- création des objets et des gens, quelques-uns à la fois ----
local function arrived(t: Teuf, job: Job, h: string)
    call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h, true, true)
    call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, true)
    if job.kind == "ped" then
        Gens.accueillir(t.dancers, h, job.spot :: Plan.Vec, job.face, clock)
        return
    end
    call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", h, job.at.x, job.at.y, job.at.z, false, false, false, 0)
    call("ENTITY::SET_ENTITY_HEADING", "h,f32->", h, job.heading)
    if job.kind == "extra" then
        call("OBJECT::PLACE_OBJECT_ON_GROUND_PROPERLY", "h,b,b->b", h, true, false)
    end
    call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, true)
    table.insert(t.objects, h)
    if job.ready then
        job.ready(h)
    end
end

local function settle(t: Teuf, job: Job, ok: boolean)
    if job.kind == "wall" then
        t.walls_left -= 1
        t.walls += if ok then 1 else 0
        if t.walls_left == 0 and t.walls == 0 then
            say("Teknivice", "Le mur n'a pas pu être posé")
        end
    end
end

local function create(job: Job): number
    local at = job.at
    if job.kind == "ped" then
        return call("VISE::_CREATE_PED_TRACKED", "u64,v3,f32->u32", job.hash, at.x, at.y, at.z, job.heading) or 0
    end
    return call("VISE::_CREATE_OBJECT_TRACKED", "u64,v3,b->u32", job.hash, at.x, at.y, at.z, false) or 0
end

-- État d'une demande : "wait", "ready" avec l'objet, ou "failed".
local function poll(f: Flight): (string, string?)
    local state, h = call("VISE::_CREATE_RESULT", "u32->i32,h", f.req)
    if state == 1 and clock - f.since < CREATE_TIMEOUT then
        return "wait", nil
    end
    call("VISE::_CREATE_RELEASE", "u32->", f.req)
    if state == 2 and h then
        return "ready", h
    end
    return "failed", nil
end

local function spawn_tick(t: Teuf)
    for i = #t.flights, 1, -1 do
        local f = t.flights[i]
        local state, h = poll(f)
        if state ~= "wait" then
            table.remove(t.flights, i)
            if state == "ready" then
                arrived(t, f.job, h :: string)
                settle(t, f.job, true)
            elseif f.job.tries < 2 then
                table.insert(t.jobs, f.job)
            else
                settle(t, f.job, false)
            end
        end
    end
    if #t.jobs > 0 and #t.flights < MAX_IN_FLIGHT and clock >= t.next_create then
        t.next_create = clock + CREATE_EVERY
        local job = table.remove(t.jobs, 1) :: Job
        job.tries += 1
        local req = create(job)
        if req ~= 0 then
            table.insert(t.flights, { req = req, job = job, since = clock })
        elseif job.tries < 2 then
            table.insert(t.jobs, job)
        else
            settle(t, job, false)
        end
    end
    if #t.jobs == 0 and #t.flights == 0 and not t.people_told then
        t.people_told = true
        log(string.format("%d %s, %d objets en tout, %d personnes", t.walls, if t.mode == "small" then "caissons" else "grand mur",
            #t.objects, #t.dancers))
        if not t.waiting then -- en partie, des gens arrivent encore
            release_models(t)
        end
    end
end

local function orphans_tick()
    for i = #orphans, 1, -1 do
        local state, h = poll(orphans[i])
        if state ~= "wait" then
            table.remove(orphans, i)
            if h then
                Jeu.delete_entity(h)
            end
        end
    end
end

-- ---- début et fin ----
local function plan_wall(t: Teuf, hash: string)
    local dims = Jeu.model_dims(hash)
    local cols, rows = Plan.grid(dims, WALL.width, WALL.height, mode:caissons() or WALL.max)
    for _, at in Plan.wall(t.center, t.heading, WALL.turn, dims, cols, rows) do
        table.insert(t.jobs, { kind = "wall", hash = hash, at = at, heading = t.heading + WALL.turn, tries = 0 })
        t.walls_left += 1
    end
    for _, extra in EXTRAS do
        local extra_hash = vise.mm3_64(extra.model)
        if loaded(extra_hash) then
            local x, y = Plan.offset(t.center.x, t.center.y, t.heading, extra.ahead, extra.side)
            table.insert(t.jobs, { kind = "extra", hash = extra_hash,
                at = { x = x, y = y, z = (ground(x, y, t.center.z)) }, heading = t.heading + WALL.turn, tries = 0 })
        end
    end
end

local function plan_big(t: Teuf)
    local big = BIG[t.mode]
    local pieces, rig, skipped, crew = big.build(t.center, t.heading, call, function(x, y, z)
        return (ground(x, y, z))
    end, mode:niveau())
    t.rig, t.crew = rig, crew
    t.reperes.dj, t.reperes.lumieres = crew[1] or t.reperes.dj, crew[2] or t.reperes.lumieres
    for _, p in pieces do
        t.reperes.groupe = if p.name == big.GROUPE then p.at else t.reperes.groupe
        local hash = vise.mm3_64(p.name)
        if loaded(hash) then
            table.insert(t.jobs, { kind = p.kind, hash = hash, at = p.at, heading = p.heading, tries = 0, ready = p.ready })
            t.walls_left += if p.kind == "wall" then 1 else 0
        else
            log("modèle pas chargé : " .. p.name)
        end
    end
    local spots = {}
    for _, p in big.MACHINES or {} do
        table.insert(spots, Site.world(t.center, t.heading, p))
    end
    t.smoke = if #spots > 0 then Fumee.new(call, spots) else nil
    log(string.format("teknival : %d objets à poser, %d murs ou accessoires laissés de côté à cause du terrain", #t.jobs, skipped))
end

local function plan_radio(t: Teuf)
    if t.son.brancher then
        table.insert(t.jobs, { kind = "piece", hash = vise.mm3_64(Radio.POSTE), at = t.source, heading = t.heading, tries = 0, ready = function(h)
            call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, false)
            t.son:brancher(h)
        end })
    end
end

local function plan_people(t: Teuf)
    local equipe, foule = Gens.prevoir({ center = t.center, heading = t.heading, player = t.player, postes = t.crew, piste = FLOOR[t.mode],
        combien = math.round(PEOPLE[t.mode] * mode.reglages:valeur("monde")) })
    if #foule == 0 then
        say("Teknivice", "Personne n'est venu : aucun modèle chargé")
    end
    t.foule = #foule
    table.move(equipe, 1, #equipe, #t.jobs + 1, t.jobs)
    local suite = t.waiting or t.jobs
    table.move(foule, 1, #foule, #suite + 1, suite)
end

-- En partie, la foule visible suit le public. Les gens ne repartent qu'à la fin.
local function people_tick(t: Teuf)
    local waiting = t.waiting
    if not waiting or t.walls == 0 or t.walls_left > 0 then
        return
    end
    local here = t.foule - #waiting
    for _ = here + 1, math.min(t.foule, mode:public()) do
        local job = table.remove(waiting, 1)
        if not job then
            break
        end
        table.insert(t.jobs, job)
    end
end

local function all_loaded(t: Teuf): boolean
    for _, hash in t.models do
        if valid(hash) and not loaded(hash) then
            return false
        end
    end
    return true
end

-- Le modèle du mur : le nôtre, ou la première enceinte du jeu qui a chargé.
local function wall_model(t: Teuf): string?
    for _, name in if BIG[t.mode] then { BIG[t.mode].key() } else WALL.models do
        if loaded(vise.mm3_64(name)) then
            return name
        end
    end
    return nil
end

local function loading_tick(t: Teuf)
    if clock < t.next_watch then
        return
    end
    t.next_watch = clock + 0.25
    if not all_loaded(t) and clock - t.since < LOAD_TIMEOUT then
        request_models(t)
        return
    end
    local name = wall_model(t)
    if not name then
        teuf = nil
        mode:finir("annule")
        release_models(t)
        say("Teknivice", "Les enceintes n'ont pas chargé, réessaie")
        return
    end
    log("mur en " .. name)
    t.phase = "on"
    if BIG[t.mode] then
        plan_big(t)
    else
        plan_wall(t, vise.mm3_64(name))
    end
    plan_radio(t)
    plan_people(t)
    if mode.scene then
        histoire:prevoir(t, ground)
    end
end

-- Le joueur et sa position, s'il peut poser le son maintenant.
local function ready_player(): (string?, Plan.Vec?)
    if teuf then
        say("Teknivice", "Le mur est déjà posé. Pour remballer : {remballer}")
        return nil, nil
    end
    local ped, at = Jeu.joueur()
    if not ped or not at then
        return nil, nil
    end
    if Jeu.en_voiture(ped) then
        say("Teknivice", "Descends de la voiture d'abord")
        return nil, nil
    end
    return ped, at
end

-- La nuit ne finit pas tant que ça tape.
local function keep_night()
    local moment = mode:moment()
    if moment.jour then
        return
    end
    local hour = call("CLOCK::GET_CLOCK_HOURS", "->i32")
    if type(hour) == "number" and hour >= NIGHT.from and hour < NIGHT.to then
        call("CLOCK::SET_CLOCK_TIME", "i32,i32,i32,b->", NIGHT.hour, NIGHT.minute, 0, false)
    end
end

-- Qui fait la musique : le DJ avec les morceaux du joueur, sinon la radio du jeu.
local function new_sound(size: Taille): any
    if #Sons.tracks == 0 then
        return Radio.new({ call = call, heure = vise.time.clock, reach = SOUND[size], station = mode:station() })
    end
    return Son.new({
        audio = vise.audio, heure = vise.time.clock, tracks = Sons.tracks, beats = Sons.beats, reach = SOUND[size],
        recents = mode:recents(), random = math.random, dire = function(titre)
            if not mode:coupure() then -- sans courant, personne n'entend le morceau
                say("Teknivice", titre)
            end
        end,
    })
end

-- L'installation qui sera posée ici, et où. Rend nil, et dit pourquoi, si le terrain ne va pas.
-- `at` : le joueur, ou le centre de la piste quand il arrive plus tard. `chosen` : terrain déjà choisi, pas de question de route.
local function survey(at: Plan.Vec, facing: number, chosen: boolean): (Taille, Plan.Vec?)
    local feet = at.z - 1
    local wanted = mode:installation()
    local big = BIG[wanted]
    local size: Taille = if big and valid(vise.mm3_64(big.key())) then wanted else "small"
    local x, y = Plan.offset(at.x, at.y, facing, if size ~= "small" then big.AHEAD else WALL.ahead, 0)
    local z = Sol.under_wall(x, y, facing, feet, if size ~= "small" then big.WIDTH else WALL.width)
    if not z or math.abs(z - feet) > Sol.SLOPE * 2 then
        say("Teknivice", "Trop en pente ici, trouve un coin plus plat")
        return size, nil
    end
    if (size ~= "small" or mode:active()) and not chosen and Sol.on_road(call, { x = x, y = y, z = z }, facing) then
        say("Teknivice", "T'es sur la route. Va te poser dans un champ")
        return size, nil
    end
    return size, { x = x, y = y, z = z }
end

local function launch(at: Plan.Vec, facing: number, chosen: boolean)
    local size, center = survey(at, facing, chosen)
    if not center then
        return
    end
    if size ~= "small" then
        keep_night()
    end
    local waiting = if mode:active() then {} else nil
    teuf = {
        phase = "loading", mode = size, models = models_of(size), since = clock, center = center, heading = facing + math.pi, player = at,
        jobs = {}, flights = {}, objects = {}, dancers = {}, walls = 0, walls_left = 0, people_told = false,
        next_create = 0, next_watch = 0, waiting = waiting, rig = nil, smoke = nil, crew = {}, foule = 0,
        reperes = { -- à défaut de régie ou de groupe posés : devant la piste, et derrière le mur
            dj = Site.world(center, facing + math.pi, { 1.2, 10, 0 }), lumieres = Site.world(center, facing + math.pi, { -1.3, 10, 0 }),
            groupe = Site.world(center, facing + math.pi, { 3, -4, 0 }),
        },
        source = { x = center.x, y = center.y, z = center.z + WALL.height / 2 }, son = new_sound(size),
    }
    request_models(teuf :: Teuf)
    mode:poser(center.x, center.y, if waiting then Sol.road_distance(call, center) else nil)
    say("Teknivice", if size ~= "small" then "On monte le son, recule un peu" else "On monte le mur")
end

local function start()
    local ped, at = ready_player()
    if ped and at then
        launch(at, call("ENTITY::GET_ENTITY_HEADING", "h->f32", ped) or 0, false)
    end
end

-- Avant de poser : le terrain va-t-il, et que valent les alentours ?
local function scout()
    local ped, at = ready_player()
    if not ped or not at then
        return
    end
    local _, center = survey(at, call("ENTITY::GET_ENTITY_HEADING", "h->f32", ped) or 0, false)
    if center then
        mode:reperer(center.x, center.y, Sol.road_distance(call, center))
    end
end

-- `walk_home` : les gens repartent à pied et le jeu s'en occupe, sinon ils disparaissent avec le reste.
local function stop(walk_home: boolean, fin: string)
    local t = teuf
    if not t then
        return
    end
    teuf = nil
    mode:finir(fin)
    t.son:stop()
    mode:retenir(t.son)
    if t.smoke then
        t.smoke:stop(true)
    end
    for _, h in t.objects do
        Jeu.delete_entity(h)
    end
    for _, d in t.dancers do
        if walk_home and d.state ~= "dead" then
            Gens.renvoyer(d)
        else
            Jeu.delete_entity(d.h)
        end
    end
    for _, f in t.flights do
        table.insert(orphans, f)
    end
    if not t.people_told or t.waiting then
        release_models(t)
    end
    log("remballé")
end

-- Rend vrai si le voyage est parti.
local function go(): boolean
    local ped, at = ready_player()
    if not ped or not at or trip then
        return false
    end
    say("Teknivice", "En route")
    trip = Trip.new(call, ped, at, clock)
    return true
end

-- Le tutoriel : la teuf de Ksam se monte sur son terrain pendant que le joueur arrive, face à lui.
-- Rend faux tant que le sol n'est pas chargé là-bas, ou si autre chose est déjà posé.
local function set_up(at: Plan.Vec, facing: number): boolean
    if teuf or trip then
        return teuf ~= nil
    end
    local z, found = ground(at.x, at.y, at.z)
    if not found then
        return false
    end
    call("CLOCK::SET_CLOCK_TIME", "i32,i32,i32,b->", NIGHT.hour, NIGHT.minute, 0, false)
    launch({ x = at.x, y = at.y, z = z + 1 }, facing, true)
    return teuf ~= nil
end

-- Les danseurs rentrent, l'équipe reste.
local function send_home()
    local t = teuf
    if not t then
        return
    end
    for i = #t.dancers, 1, -1 do
        if not t.dancers[i].face then
            Gens.renvoyer(table.remove(t.dancers, i) :: Gens.Dancer)
        end
    end
end

-- Rend vrai tant que la teuf n'existe pas encore.
local function trip_tick(): boolean
    local state = trip:tick(clock)
    if state == "found" then
        log(string.format("terrain à %.0f, %.0f, %.1f, dénivelé %.1f m", trip.best.x, trip.best.y, trip.best.z, trip.bump))
        launch({ x = trip.best.x, y = trip.best.y, z = trip.best.z + 1 }, trip.heading, true)
    elseif state == "arrived" then
        trip = nil
        say("Teknivice", "Suis le son")
        return false
    elseif state == "failed" then
        trip = nil
        say("Teknivice", "Pas de terrain plat là-bas, retour au départ")
        return true
    end
    if trip.state == "building" then
        if not teuf then -- modèles pas chargés, ou remballé en route
            trip:cancel()
            trip = nil
            say("Teknivice", "La teuf n'a pas pu se monter, retour au départ")
        elseif teuf.people_told then
            trip:built(clock)
        end
    end
    return teuf == nil
end

local function pack_up()
    if teuf then
        stop(true, "remballe")
        say("Teknivice", "Tout est remballé")
    end
end

local function menu_tick(dt: number)
    if Touches.demande("menu") and not trip then
        mode:menu(teuf ~= nil, teuf ~= nil and teuf.son.suivante ~= nil)
    end
    local choice = mode:tick(dt, teuf ~= nil and teuf.walls > 0 and teuf.walls_left == 0)
    if choice == "poser" then
        start()
    elseif choice == "reperer" then
        scout()
    elseif choice == "voyage" then
        go()
    elseif choice == "station" and teuf then
        teuf.son:suivante()
    elseif choice == "remballer" then
        pack_up()
    elseif choice == "coupee" then
        stop(true, "coupee")
    elseif choice and string.match(choice, "^histoire_") then
        histoire:choisir(choice)
    end
end

-- F5 et Début. Pendant l'histoire, c'est elle qui mène.
local function keys_tick()
    local poser, voyage = Touches.demande("poser"), Touches.demande("voyage")
    if (poser or voyage) and histoire:active() then
        say("Histoire", "Suis l'histoire, ou laisse-la tomber dans le menu : {menu}")
    elseif poser then
        start()
    elseif voyage then
        go()
    elseif Touches.demande("remballer") then
        pack_up()
    end
end

-- La première fois qu'on joue à la manette, dit comment ouvrir le menu. Une seule fois pour toutes,
-- et pas du tout si le joueur l'a déjà ouvert tout seul.
local ASTUCE = 2 -- secondes de manette avant de le dire
local pad_hint = vise.storage.get("astuce_manette") == true
local pad_since: number? = nil
local function hint_tick()
    Touches.tick(clock)
    if pad_hint or not Touches.manette() or not Jeu.joueur() then
        return
    end
    pad_since = pad_since or clock
    local trouve = mode:menu_ouvert()
    if trouve or clock - (pad_since :: number) > ASTUCE then
        pad_hint = true
        vise.storage.set("astuce_manette", true)
        if not trouve then
            say("Teknivice", "Le menu à la manette : {menu}")
        end
    end
end

local function too_far(t: Teuf): boolean
    local _, at = Jeu.joueur()
    return at ~= nil and (at.x - t.center.x) ^ 2 + (at.y - t.center.y) ^ 2 > LEAVE_DISTANCE ^ 2
end

mode = Mode.new(say, function(hour)
    call("CLOCK::SET_CLOCK_TIME", "i32,i32,i32,b->", hour, 0, 0, false)
end)
histoire = Histoire.new({
    mode = mode, partir = go, poser = set_up, vider = send_home, remballer = pack_up,
    en_route = function() return trip ~= nil end, teuf = function() return teuf end,
})
mode.histoire = histoire
paix = Paix.new(call, say)

vise.ui.on_hud(function()
    if not trip then
        mode:draw(teuf ~= nil)
        local objectif = histoire:a_ecrire()
        if objectif then
            vise.ui.draw_text(40, 220, objectif, 1, 0.8, 0.3, 1)
        end
    end
    if dark > 0 then
        vise.ui.draw_rect(0, 0, 8000, 8000, 0, 0, 0, dark, 0)
        vise.ui.draw_text(120, 120, T("Tu te gares, tu coupes les phares. Ça tape au loin..."), 1, 1, 1, dark)
    end
end)

vise.on_tick(function(dt: number)
    clock += dt
    dark = math.clamp(dark + (if trip then dt / CURTAIN.close else -dt / CURTAIN.open), 0, 1)
    local ped, at = Jeu.joueur()
    paix:tick(clock, teuf ~= nil or trip ~= nil or histoire:active(), ped, at, if teuf then teuf.center else nil)
    if trip and trip_tick() then
        return
    end
    hint_tick()
    keys_tick()
    menu_tick(dt)
    histoire:tick(dt, clock)
    orphans_tick()
    local t = teuf
    if not t then
        return
    end
    if t.phase == "loading" then
        loading_tick(t)
        return
    end
    if t.mode ~= "small" then
        for _, name in QUIET_ROADS do
            call(name, "f32->", TRAFFIC)
        end
    end
    people_tick(t)
    spawn_tick(t)
    sound_tick(t)
    if t.rig and t.walls > 0 then -- même si le son ne sort pas
        if mode:coupure() then
            t.rig:dark()
        else
            local song, ms = t.son:ecoute()
            t.rig.force = mode.reglages:valeur("lumieres")
            t.rig:tick(song, ms + SOUND.lead, mode.reglages:valeur("flashs"), mode:moment().energie)
        end
    end
    if t.smoke then
        t.smoke:tick(clock, mode:moment().fumee and not mode:coupure())
    end
    if clock >= t.next_watch then
        t.next_watch = clock + WATCH_EVERY
        Gens.surveiller(t.dancers, t.center, clock)
        if t.mode ~= "small" then
            keep_night()
        end
        if not trip and too_far(t) then
            stop(false, "abandon")
            say("Teknivice", "Trop loin du mur, tout est rangé")
        end
    end
end)

vise.on_unload(function(reason)
    if reason ~= "shutdown" then
        if trip then
            trip:cancel()
        end
        stop(false, "annule")
        orphans_tick()
    end
end)

log("prêt : F5 pose le mur, Fin remballe, Début emmène au teknival, Suppr ou LB + croix droite ouvre le menu")
