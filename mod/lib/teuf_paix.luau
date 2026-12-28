--!strict
-- La paix de la teuf : pas de police tant que ça tape, et on ne tire pas près de la piste.
-- On peut venir armé, mais l'arme reste rangée dans la zone. Tout revient comme avant à la fin.

local Plan = require("teuf_plan")

local Paix = {}
Paix.__index = Paix

type Call = (name: string, sig: string, ...any) -> ...any
type Say = (title: string, body: string) -> ()

Paix.ZONE = 150 -- mètres autour de la piste où l'on ne peut pas tirer
local CALME = 1 -- secondes entre deux remises à zéro de la police
local MAX_PAR_DEFAUT = 5 -- si le jeu ne dit pas son plafond de recherche

function Paix.new(call: Call, say: Say): any
    return setmetatable({ call = call, say = say, on = false, max = MAX_PAR_DEFAUT, prochain = 0, dedans = false, ped = nil }, Paix)
end

function Paix:allumer(ped: string)
    local max = self.call("PLAYER::GET_MAX_WANTED_LEVEL", "->i32")
    self.max = if type(max) == "number" and max > 0 then max else MAX_PAR_DEFAUT
    self.call("PLAYER::SET_MAX_WANTED_LEVEL", "i32->", 0)
    self.on, self.prochain = true, 0
end

function Paix:eteindre()
    self.call("PLAYER::SET_MAX_WANTED_LEVEL", "i32->", self.max)
    if self.ped then
        self.call("PLAYER::SET_POLICE_IGNORE_PLAYER", "h,b->", self.ped, false)
    end
    self.on, self.dedans, self.ped = false, false, nil
end

-- À chaque image. `active` : une teuf ou le tutoriel tourne. `piste` : le centre de la teuf, s'il y en a une.
function Paix:tick(now: number, active: boolean, ped: string?, at: Plan.Vec?, piste: Plan.Vec?)
    if not active or not ped then
        if self.on then
            self:eteindre()
        end
        return
    end
    if not self.on then
        self:allumer(ped)
    end
    self.ped = ped
    if now >= self.prochain then
        self.prochain = now + CALME
        self.call("PLAYER::SET_POLICE_IGNORE_PLAYER", "h,b->", ped, true)
        self.call("PLAYER::CLEAR_PLAYER_WANTED_LEVEL", "h->", ped)
    end
    local dedans = piste ~= nil and at ~= nil and (at.x - piste.x) ^ 2 + (at.y - piste.y) ^ 2 < Paix.ZONE ^ 2
    if dedans then
        self.call("PLAYER::DISABLE_PLAYER_FIRING", "h,b->", ped, true) -- à refaire à chaque image
        if not self.dedans then
            self.say("Teknivice", "Ici, les armes restent rangées : c'est la teuf")
        end
    end
    self.dedans = dedans
end

return Paix
