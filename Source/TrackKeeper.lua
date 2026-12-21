-- Track Keeper : garde la recherche active, même après la mort.
--
-- Le jeu coupe la recherche (herbes, minerais, pistages du chasseur...) à
-- chaque mort. L'addon retient la dernière recherche lancée à pied par le
-- personnage, de métier ou de classe, ou la déduit de ses métiers, et la
-- relance dès qu'il revit. Il surveille aussi la
-- minicarte : quand plus rien n'est recherché, il relance la recherche.
--
-- Un lancement attend que le personnage soit hors combat et qu'il bouge : à
-- l'arrêt, il mange, boit ou cueille, et un sort l'interromprait.
--
-- Alternance (/tk alterner) : selon les conditions cochées (monture, forme
-- de voyage, capacité de déplacement, course à pied), l'addon passe d'une recherche à
-- l'autre toutes les quelques secondes. Le jeu n'en garde qu'une à la
-- fois ; l'alternance les montre à tour de rôle. Ensuite, la recherche gardée revient.
local ADDON_NAME = ...

local GetTime, IsPlayerSpell, ipairs, pairs, format = GetTime, IsPlayerSpell, ipairs, pairs, string.format

local french = GetLocale() == "frFR"
local function T(fr, en)
    return french and fr or en
end

local TITLE = "|cff80c0ffTrack Keeper|r"
local BUTTON_NAME = "TrackKeeperButton"

-- ---------------------------------------------------------------------------
-- Données (numéros de sort de WoW Forever 1.60.1)

local HERBS, MINERALS, TREASURE, FISH = 2383, 2580, 2481, 43308

-- Choix automatique : la première que le personnage connaît.
local AUTO_ORDER = { HERBS, MINERALS, TREASURE }

-- Recherches de métier et de race : toujours montrées dans les options, même
-- non apprises.
local PROFESSION = { [HERBS] = true, [MINERALS] = true, [TREASURE] = true, [FISH] = true }

-- Recherches que l'addon retient, relance et propose (menu, options, /tk),
-- dans cet ordre : métiers et race, puis classe. Le pistage des humanoïdes
-- du druide (5225) n'y est pas : il ne marche qu'en forme de félin.
local CHOICES = {
    HERBS, MINERALS, TREASURE, FISH,
    1494, 19883, 19884, 19885, 19880, 19878, 19882, 19879, -- chasseur : bêtes, humanoïdes, morts-vivants, camouflés, élémentaires, démons, géants, draconiens
    5500, -- démoniste : détection des démons
    5502, -- paladin : détection des morts-vivants
}
local CHOOSABLE = {}
for _, id in ipairs(CHOICES) do
    CHOOSABLE[id] = true
end

-- D'où vient chaque recherche, pour les infobulles.
local HUNTER_SOURCE = T("Chasseur (classe)", "Hunter (class)")
local SOURCE_OF = {
    [HERBS] = T("Herboristerie (métier)", "Herbalism (profession)"),
    [MINERALS] = T("Minage (métier)", "Mining (profession)"),
    [TREASURE] = T("Nain (capacité raciale)", "Dwarf (racial ability)"),
    [FISH] = T("Pêche (métier secondaire)", "Fishing (secondary skill)"),
    [1494] = HUNTER_SOURCE, [19883] = HUNTER_SOURCE, [19884] = HUNTER_SOURCE, [19885] = HUNTER_SOURCE,
    [19880] = HUNTER_SOURCE, [19878] = HUNTER_SOURCE, [19882] = HUNTER_SOURCE, [19879] = HUNTER_SOURCE,
    [5500] = T("Démoniste (classe)", "Warlock (class)"),
    [5502] = T("Paladin (classe)", "Paladin (class)"),
}

-- Mots acceptés par /tk : le premier sort de la liste que le personnage
-- connaît (« demons » : chasseur ou démoniste).
local KEYWORDS = {
    herbes = { HERBS }, herbs = { HERBS },
    minerais = { MINERALS }, minerals = { MINERALS }, mine = { MINERALS },
    tresors = { TREASURE }, ["trésors"] = { TREASURE }, treasure = { TREASURE },
    poissons = { FISH }, fish = { FISH },
    betes = { 1494 }, ["bêtes"] = { 1494 }, beasts = { 1494 },
    humanoides = { 19883 }, ["humanoïdes"] = { 19883 }, humanoids = { 19883 },
    ["morts-vivants"] = { 19884, 5502 }, undead = { 19884, 5502 },
    camoufles = { 19885 }, ["camouflés"] = { 19885 }, invisibles = { 19885 }, hidden = { 19885 },
    elementaires = { 19880 }, ["élémentaires"] = { 19880 }, elementals = { 19880 },
    demons = { 19878, 5500 }, ["démons"] = { 19878, 5500 },
    geants = { 19882 }, ["géants"] = { 19882 }, giants = { 19882 },
    draconiens = { 19879 }, dragonkin = { 19879 },
}

local function KeywordSpell(word)
    local list = KEYWORDS[word]
    if not list then
        return nil
    end
    for _, id in ipairs(list) do
        if IsPlayerSpell(id) then
            return id
        end
    end
    return list[1]
end

-- Toutes les recherches du jeu, pour savoir si quelque chose est déjà
-- recherché : une recherche de classe en cours n'est jamais remplacée tant
-- que le personnage est en vie.
local TRACKING = {
    [HERBS] = true, [MINERALS] = true, [TREASURE] = true, [FISH] = true,
    [8387] = true, [8388] = true, -- autres versions des herbes et des minerais
    [5225] = true, -- druide, humanoïdes en forme de félin
    [1494] = true, [19878] = true, [19879] = true, [19880] = true, -- chasseur
    [19882] = true, [19883] = true, [19884] = true, [19885] = true,
    [1284017] = true, -- copie Forever du pistage des bêtes
    [5500] = true, -- démoniste
    [5502] = true, [1241115] = true, -- paladin
}

-- Autres numéros du même sort sur Forever : ramenés au numéro de CHOICES.
local ALIAS = { [8387] = HERBS, [8388] = MINERALS, [1284017] = 1494, [1241115] = 5502 }

-- Alternance par défaut : la pêche n'en fait pas partie.
local CYCLE_DEFAULT = { HERBS, MINERALS, TREASURE }

-- Formes de voyage : forme de voyage et forme aquatique du druide, loup
-- fantôme du chaman.
local TRAVEL_BUFFS = { [783] = true, [1066] = true, [2645] = true }

-- Capacités de déplacement du chasseur : aspect du guépard et aspect de la
-- meute. Comptées seulement chez qui les connaît : l'aspect de la meute d'un
-- autre chasseur du groupe ne compte pas.
local MOVE_BUFFS = { [5118] = true, [13159] = true }

local CYCLE_INTERVAL = 3.5  -- secondes entre deux recherches, par défaut
local CYCLE_MIN, CYCLE_MAX = 2, 10
local FOREIGN_HOLD = 12     -- après une recherche lancée par un autre (addon ou joueur), l'alternance attend
local OTHER_ADDON_HOLD = 60 -- un autre addon contre l'alternance : elle attend plus longtemps

local TICK = 5              -- contrôle régulier, en secondes
local LOGIN_GRACE = 15      -- après connexion ou changement de zone, la minicarte n'est pas à jour
local RECENT_CAST = 15      -- après un lancement, la minicarte peut être en retard
local CAST_IN_FLIGHT = 4    -- attente avant de retenter un lancement
local FAST_TRIES = 6        -- au-delà, un essai par minute
local SLOW_RETRY = 60
local VERIFY_DELAY = 8      -- après un lancement réussi, la minicarte doit le montrer

-- ---------------------------------------------------------------------------
-- État

local db                    -- TrackKeeperCharDB : enabled, fixed, last, debug, minimap, cycle, cycleSpells,
                            -- cycleInterval, cycleMount, cycleForms, cycleMove, cycleRun, cycleStopRestore
local deathPending = false  -- mort vue : relancer à la résurrection
local need = false          -- la recherche doit être relancée
local missingCount = 0      -- contrôles d'affilée où rien n'était recherché
local mapTrusted = true     -- la minicarte montre bien ce qui est recherché
local enteredWorldAt = GetTime()
local trackedAt = 0         -- dernier lancement réussi d'une recherche, par qui que ce soit
local castAt, castSpell = 0, nil -- dernière tentative de l'addon
local tries = 0             -- tentatives sans succès depuis que la recherche manque
local waitingMove = false
local lootOpen = false
local blocked = false       -- le jeu interdit à l'addon de lancer un sort tout seul
local reminded = false      -- rappel de la touche déjà affiché pour ce manque
local lastWait              -- dernière raison d'attente affichée en debug
local lastTracked           -- dernière recherche lancée avec succès, par qui que ce soit

local cycleTicker
local cycleIndex = 0
local cycling = false       -- l'alternance a lancé une recherche depuis qu'une condition cochée est remplie
local cycleCast = false     -- le dernier lancement de l'addon vient de l'alternance
local foreignAt, foreignCount = 0, 0 -- recherches lancées par un autre addon ou à la main
local otherAddonAt = -OTHER_ADDON_HOLD -- dernière fois qu'un autre addon a contré l'alternance
local warnedForeign = false
local lastTravel = false    -- dernière lecture des buffs, quand le jeu les cache
local lastMove = false
local stopToken = 0         -- change à chaque départ ou arrêt : annule une remise à l'arrêt en attente

local RefreshUI             -- icône de la minicarte, définie plus bas
local CycleHold             -- pourquoi l'alternance attend, défini plus bas

-- ---------------------------------------------------------------------------
-- Outils

local function Print(message)
    DEFAULT_CHAT_FRAME:AddMessage(TITLE .. T(" : ", ": ") .. message)
end

local function Debug(message, ...)
    if db and db.debug then
        Print("|cff9d9d9d" .. format(message, ...) .. "|r")
    end
end

local function SpellName(id)
    local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)
    if not name and GetSpellInfo then
        name = GetSpellInfo(id)
    end
    return name or ("#" .. id)
end

-- Vrai quand le jeu cache une information (valeurs secrètes) : jamais hors
-- combat sur Forever, mais on ne lit pas une valeur cachée.
local function Secret(name, ...)
    local check = C_Secrets and C_Secrets[name]
    return check and check(...) or false
end

-- ---------------------------------------------------------------------------
-- Ce qui est recherché

-- Une entrée de la minicarte sans numéro de sort se reconnaît à son icône.
local textureToSpell
local function SpellFromTexture(texture)
    if not texture then
        return nil
    end
    if not textureToSpell then
        textureToSpell = {}
        for id in pairs(TRACKING) do
            local icon = C_Spell.GetSpellTexture(id)
            if icon then
                textureToSpell[icon] = id
            end
        end
    end
    return textureToSpell[texture]
end

-- La recherche active d'après la liste de la minicarte, ou nil.
local function ActiveTracking()
    for index = 1, C_Minimap.GetNumTrackingTypes() do
        local info = C_Minimap.GetTrackingInfo(index)
        if info and info.active then
            local id = info.spellID
            if id and TRACKING[id] then
                return ALIAS[id] or id
            end
            if (not id or id == 0) and info.type == "spell" then
                id = SpellFromTexture(info.texture)
                if id then
                    return ALIAS[id] or id
                end
            end
        end
    end
    return nil
end

-- Vrai si la minicarte montre une recherche, y compris celles qui viennent
-- d'un objet (lunettes, détecteur...) et que TRACKING ne liste pas.
local function SomethingTracked()
    if ActiveTracking() then
        return true
    end
    for index = 1, C_Minimap.GetNumTrackingTypes() do
        local info = C_Minimap.GetTrackingInfo(index)
        if info and info.active and info.type == "spell" then
            return true
        end
    end
    return false
end

-- La recherche à garder, et d'où vient ce choix.
local function WantedSpell()
    if db.fixed and IsPlayerSpell(db.fixed) then
        return db.fixed, "fixed"
    end
    if db.last and IsPlayerSpell(db.last) then
        return db.last, "last"
    end
    for _, id in ipairs(AUTO_ORDER) do
        if IsPlayerSpell(id) then
            return id, "profession"
        end
    end
    return nil
end

-- Pourquoi l'addon ne peut pas lancer de sort maintenant, ou nil.
local function Busy()
    if UnitIsDeadOrGhost("player") then
        return "mort"
    elseif InCombatLockdown() or UnitAffectingCombat("player") then
        return "combat"
    elseif UnitOnTaxi("player") then
        return "vol"
    elseif IsStealthed() then
        return "camouflage"
    elseif Secret("ShouldUnitSpellCastingBeSecret", "player")
        or UnitCastingInfo("player") or UnitChannelInfo("player") then
        return "incantation"
    elseif lootOpen then
        return "butin"
    elseif GetCursorInfo() then
        return "objet en main"
    end
    return nil
end

local function IsMoving()
    if Secret("ShouldUnitStatsBeSecret") then
        return false
    end
    return GetUnitSpeed("player") > 0
end

-- Les buffs de déplacement : forme de voyage, aquatique ou loup fantôme,
-- puis capacité de déplacement. Quand le jeu les cache, la dernière lecture
-- sert.
local function ScanBuffs()
    if Secret("ShouldAurasBeSecret") then
        return lastTravel, lastMove
    end
    lastTravel, lastMove = false, false
    for index = 1, 40 do
        local aura = C_UnitAuras.GetBuffDataByIndex("player", index)
        if not aura then
            break
        end
        local id = aura.spellId
        if id and TRAVEL_BUFFS[id] then
            lastTravel = true
        elseif id and MOVE_BUFFS[id] and IsPlayerSpell(id)
            and (aura.sourceUnit == nil or aura.sourceUnit == "player") then
            lastMove = true
        end
    end
    return lastTravel, lastMove
end

-- Vrai à cheval, en forme de voyage ou aquatique, ou en loup fantôme.
local function Traveling()
    if IsMounted() then
        return true
    end
    return (ScanBuffs())
end

-- Druide en forme de félin, d'ours ou de sélénien : un sort de recherche
-- risque d'y être refusé. GetShapeshiftForm compte aussi les postures du
-- guerrier et les auras du paladin : il n'est lu que pour le druide.
local function DruidShapeshifted()
    local _, class = UnitClass("player")
    return class == "DRUID" and (GetShapeshiftForm() or 0) > 0
end

-- Vrai quand l'alternance a le droit de tourner, d'après les conditions
-- cochées : monture, forme de voyage, capacité de déplacement, course à
-- pied (ni monture ni forme ; l'aspect du guépard en fait partie).
-- L'arrêt est géré à part : CycleHold attend que le personnage bouge.
-- skipRun : sans la course à pied (les conditions de voyage seules).
local function CycleState(skipRun)
    local form, move = ScanBuffs()
    local mounted = IsMounted()
    if (mounted and db.cycleMount) or (form and db.cycleForms) or (move and db.cycleMove) then
        return true
    end
    return (not skipRun and db.cycleRun and not mounted and not form and not DruidShapeshifted()) or false
end

local function KnowsAny(set)
    for id in pairs(set) do
        if IsPlayerSpell(id) then
            return true
        end
    end
    return false
end

local function KnowsTravelForm()
    return KnowsAny(TRAVEL_BUFFS)
end

local function KnowsMoveAbility()
    return KnowsAny(MOVE_BUFFS)
end

local function HasAttackableTarget()
    return UnitExists("target") and UnitCanAttack("player", "target") and not UnitIsDead("target")
end

local function OnCooldown(id)
    if Secret("ShouldCooldownsBeSecret") then
        return false
    end
    local info = C_Spell.GetSpellCooldown(id)
    return info ~= nil and info.startTime > 0 and info.duration > 0
end

-- ---------------------------------------------------------------------------
-- Touche « Relancer la recherche »
--
-- Si le jeu interdit à l'addon de lancer un sort tout seul, ce bouton sécurisé
-- (invisible) le lance quand le joueur appuie sur sa touche.

local button = CreateFrame("Button", BUTTON_NAME, nil, "SecureActionButtonTemplate")
button:SetAttribute("type", "spell")
button:RegisterForClicks("AnyUp", "AnyDown")

_G["BINDING_NAME_CLICK " .. BUTTON_NAME .. ":LeftButton"] = T("Relancer la recherche", "Restore tracking")

local function UpdateButton()
    if RefreshUI then
        RefreshUI()
    end
    if InCombatLockdown() then
        return
    end
    local id = WantedSpell()
    -- Le nom quand le jeu l'a chargé, sinon le numéro : le bouton accepte les deux.
    local name = id and C_Spell.GetSpellName and C_Spell.GetSpellName(id)
    button:SetAttribute("spell", name or id)
end

-- ---------------------------------------------------------------------------
-- Relance

local function SetNeed(reason)
    if need then
        return
    end
    need, tries, reminded, lastWait = true, 0, false, nil
    missingCount = 0
    Debug("recherche à relancer (%s)", reason)
end

local function Wait(reason)
    if reason ~= lastWait then
        lastWait = reason
        Debug("attente : %s", reason)
    end
end

-- force : demandé au clavier par le joueur, sans attendre qu'il bouge.
local function Try(force)
    -- Pendant l'alternance, c'est elle qui lance les recherches.
    if not need or not db.enabled or cycling then
        return
    end
    local id = WantedSpell()
    if not id then
        need = false
        Debug("aucune recherche à garder : ni choisie, ni lancée à pied, ni de métier")
        return
    end
    local busy = Busy()
    if busy then
        return Wait(busy)
    end
    if not force and not IsMoving() then
        waitingMove = true
        return Wait("le personnage ne bouge pas")
    end
    -- L'alternance va tourner : elle lance elle-même une recherche, sans
    -- temps de recharge global de plus pour la recherche gardée.
    if not force and db.cycle and not CycleHold() then
        return Wait("l'alternance prend la main")
    end
    local now = GetTime()
    if now - castAt < (tries >= FAST_TRIES and SLOW_RETRY or CAST_IN_FLIGHT) then
        return
    end
    if OnCooldown(id) then
        return Wait("temps de recharge")
    end
    if blocked then
        if not reminded then
            reminded = true
            Print(T("la recherche est coupée : appuie sur ta touche « Relancer la recherche ».",
                "tracking is off: press your \"Restore tracking\" key."))
        end
        return
    end
    castAt, castSpell, cycleCast, lastWait = now, id, false, nil
    tries = tries + 1
    if tries == FAST_TRIES then
        Print(format(T("%s ne se relance pas. Nouvel essai chaque minute ; /tk debug pour voir pourquoi.",
            "%s will not restart. Trying again every minute; /tk debug shows why."), SpellName(id)))
    end
    Debug("lancement de %s (essai %d)", SpellName(id), tries)
    pcall(CastSpellByID, id)
end

-- Filet de sécurité : plus rien n'est recherché depuis deux contrôles.
local function CheckMissing()
    local now = GetTime()
    if not mapTrusted or now - enteredWorldAt < LOGIN_GRACE or now - trackedAt < RECENT_CAST
        or SomethingTracked() or not WantedSpell() then
        missingCount = 0
        return
    end
    missingCount = missingCount + 1
    if missingCount >= 2 then
        SetNeed("plus rien n'est recherché")
    end
end

-- fromTicker : seul le contrôle régulier compte les contrôles « rien n'est
-- recherché », pour qu'ils soient bien espacés de TICK secondes.
local function Tick(fromTicker)
    if not db or not db.enabled or UnitIsDeadOrGhost("player") then
        return
    end
    if deathPending then
        deathPending = false
        SetNeed("résurrection")
    end
    UpdateButton()
    if not need and fromTicker then
        CheckMissing()
    end
    Try()
end

-- Après un lancement de l'addon, la minicarte doit montrer la recherche ;
-- sinon elle n'est pas fiable et seul le suivi de la mort reste actif.
local function Verify(at)
    C_Timer.After(VERIFY_DELAY, function()
        if trackedAt ~= at then
            return
        end
        mapTrusted = ActiveTracking() ~= nil
        if not mapTrusted then
            Debug("la minicarte ne montre pas la recherche : seule la mort est suivie")
        end
    end)
end

-- ---------------------------------------------------------------------------
-- Alternance

-- Les recherches de l'alternance que le personnage connaît, dans l'ordre.
local function CycleSpells()
    local list = {}
    for _, id in ipairs(db.cycleSpells or CYCLE_DEFAULT) do
        if IsPlayerSpell(id) then
            list[#list + 1] = id
        end
    end
    return list
end

local function InCycle(id)
    for _, cycleId in ipairs(db.cycleSpells or CYCLE_DEFAULT) do
        if cycleId == id then
            return true
        end
    end
    return false
end

-- La recherche en cours : la dernière lancée si c'est récent (la minicarte
-- peut être en retard), sinon celle de la minicarte.
local function CurrentTracking()
    if lastTracked and GetTime() - trackedAt < RECENT_CAST then
        return lastTracked
    end
    return ActiveTracking()
end

-- Fin de l'alternance : la recherche gardée revient quand le personnage
-- repart (Try attend qu'il bouge, pour ne pas gêner une cueillette).
local function LeaveCycle()
    if not cycling then
        return
    end
    cycling = false
    Debug("fin de l'alternance")
    local id = WantedSpell()
    if db.enabled and id and CurrentTracking() ~= id then
        SetNeed("fin de l'alternance")
        Try()
    end
end

-- Pourquoi l'alternance ne lance rien maintenant, ou nil.
CycleHold = function()
    if not db.enabled or not db.cycle then
        return "coupée"
    elseif #CycleSpells() < 2 then
        return "moins de deux recherches connues"
    elseif not CycleState() then
        return "hors des conditions cochées"
    end
    local busy = Busy()
    if busy then
        return busy
    elseif GetTime() - otherAddonAt < OTHER_ADDON_HOLD then
        return "un autre addon gère les recherches"
    elseif GetTime() - foreignAt < FOREIGN_HOLD then
        return "recherche lancée par un autre"
    elseif IsInInstance() then
        return "instance"
    elseif IsResting() then
        return "zone de repos"
    elseif HasAttackableTarget() then
        return "cible attaquable"
    elseif not IsMoving() then
        return "le personnage ne bouge pas"
    elseif blocked then
        return "lancement bloqué par le jeu"
    end
    return nil
end

local function CycleTick()
    if not db then
        return
    end
    -- Plus aucune condition cochée, ou arrivée en ville ou en instance : la
    -- recherche gardée revient.
    if cycling and (not db.enabled or not db.cycle or not CycleState() or IsResting()
        or IsInInstance() or #CycleSpells() < 2) then
        LeaveCycle()
    end
    if CycleHold() then
        -- Recherche perdue pendant une pause (cible, autre addon, blocage) :
        -- la recherche gardée revient sans attendre la fin de l'alternance.
        if cycling and need then
            cycling = false
            Try()
        end
        return
    end
    local spells = CycleSpells()
    local now = GetTime()
    -- Un lancement vient de partir (relance après la mort, choix du joueur).
    if now - castAt < 1.5 then
        return
    end
    cycleIndex = cycleIndex % #spells + 1
    local id = spells[cycleIndex]
    -- Déjà affichée : on passe à la suivante.
    if id == CurrentTracking() then
        cycleIndex = cycleIndex % #spells + 1
        id = spells[cycleIndex]
    end
    if OnCooldown(id) then
        -- Temps de recharge global : la même recherche au prochain tour.
        cycleIndex = cycleIndex - 1
        return
    end
    cycling = true
    castAt, castSpell, cycleCast = now, id, true
    Debug("alternance : %s", SpellName(id))
    pcall(CastSpellByID, id)
end

-- À l'arrêt pendant l'alternance : la recherche gardée revient tout de
-- suite, avant que le joueur ne cueille ou ne s'assoie. Essais pendant
-- environ 1,5 s (le temps de recharge global de la dernière recherche
-- alternée), puis abandon : un sort lancé plus tard pourrait le faire se
-- lever pendant qu'il mange. Si rien n'a pu être lancé, la recherche gardée
-- revient à la fin de l'alternance, ou à la fin d'un combat livré à l'arrêt.
local STOP_DELAY, STOP_STEP, STOP_TRIES = 0.3, 0.5, 4

-- Vrai quand le personnage mange ou boit : ce sont des buffs, pas des
-- incantations, et un sort le ferait se lever.
local foodNames
local function EatingOrDrinking()
    if Secret("ShouldAurasBeSecret") then
        return false
    end
    if not foodNames then
        foodNames = {}
        for _, id in ipairs({ 433, 430 }) do -- Nourriture, Boisson
            local name = C_Spell.GetSpellName(id)
            if name then
                foodNames[name] = true
            end
        end
    end
    for index = 1, 40 do
        local aura = C_UnitAuras.GetBuffDataByIndex("player", index)
        if not aura then
            break
        end
        if aura.name and foodNames[aura.name] then
            return true
        end
    end
    return false
end

local function RestoreOnStop(token, left)
    if token ~= stopToken or not cycling or not db.enabled or not db.cycle or not db.cycleStopRestore then
        return
    end
    -- Ennemi en cible : le joueur va attaquer, pas de temps de recharge
    -- global sur son premier sort. La recherche gardée reviendra plus tard.
    if HasAttackableTarget() or EatingOrDrinking() then
        return
    end
    local id = WantedSpell()
    if not id or CurrentTracking() == id then
        cycling = false
        return
    end
    if IsMoving() or Busy() or OnCooldown(id) or blocked or GetTime() - castAt < 1 then
        if left > 1 then
            C_Timer.After(STOP_STEP, function() RestoreOnStop(token, left - 1) end)
        end
        return
    end
    -- Si ce lancement échoue, need le fera relancer au prochain départ.
    cycling, need = false, false
    SetNeed("arrêt pendant l'alternance")
    castAt, castSpell, cycleCast = GetTime(), id, false
    Debug("à l'arrêt : %s", SpellName(id))
    pcall(CastSpellByID, id)
end

local function SetCycleStopRestore(on)
    db.cycleStopRestore = on and true or false
end

local function StartCycleTicker()
    if cycleTicker then
        cycleTicker:Cancel()
    end
    cycleTicker = C_Timer.NewTicker(db.cycleInterval or CYCLE_INTERVAL, function() CycleTick() end)
end

-- Secondes affichées à la française : 3,5.
local function Seconds(value)
    local text = format("%.1f", value):gsub("%.0$", "")
    if french then
        text = text:gsub("%.", ",")
    end
    return text
end

local function SetCycle(on)
    db.cycle = on and true or nil
    if not on then
        LeaveCycle()
    end
end

local function SetCycleInterval(seconds)
    local steps = math.floor(seconds * 2 + 0.5) / 2
    db.cycleInterval = math.min(CYCLE_MAX, math.max(CYCLE_MIN, steps))
    StartCycleTicker()
end

-- Ajoute ou retire une recherche de l'alternance, en gardant l'ordre par défaut.
local function SetInCycle(id, on)
    local list = {}
    for _, cycleId in ipairs(CHOICES) do
        local keep
        if cycleId == id then
            keep = on
        else
            keep = InCycle(cycleId)
        end
        if keep then
            list[#list + 1] = cycleId
        end
    end
    db.cycleSpells = list
end

-- ---------------------------------------------------------------------------
-- Événements

local events = {}

function events.PLAYER_ENTERING_WORLD()
    enteredWorldAt = GetTime()
    textureToSpell = nil
    -- Déconnecté mort : la résurrection à venir doit relancer la recherche.
    if UnitIsDeadOrGhost("player") then
        deathPending = true
    end
end

function events.PLAYER_DEAD()
    deathPending, need, cycling = true, false, false
    Debug("mort")
end

-- PLAYER_ALIVE part aussi quand on libère l'esprit : Tick ne fait rien tant
-- que le personnage est un fantôme.
function events.PLAYER_ALIVE()
    C_Timer.After(1.5, function() Tick() end)
end
events.PLAYER_UNGHOST = events.PLAYER_ALIVE

function events.PLAYER_REGEN_ENABLED()
    C_Timer.After(0.5, function() Tick() end)
    -- Combat livré à l'arrêt pendant l'alternance (à pied surtout) : la
    -- remise à l'arrêt avait renoncé à cause de la cible. Elle revient.
    if cycling and db.cycleStopRestore and not IsMoving() then
        local token = stopToken
        C_Timer.After(0.5, function() RestoreOnStop(token, STOP_TRIES) end)
    end
end

function events.UNIT_SPELLCAST_SUCCEEDED(unit, _, spellId)
    if unit ~= "player" or not TRACKING[spellId] then
        return
    end
    spellId = ALIAS[spellId] or spellId
    local now = GetTime()
    trackedAt, lastTracked = now, spellId
    need, tries, missingCount = false, 0, 0
    local ours = spellId == castSpell and now - castAt < CAST_IN_FLIGHT
    local traveling = Traveling()
    -- Seuls les choix faits à pied deviennent la recherche gardée : en voyage,
    -- c'est une alternance (la nôtre ou celle d'un autre addon).
    if CHOOSABLE[spellId] and not traveling and not (ours and cycleCast) then
        db.last = spellId
    end
    if ours then
        castSpell = nil
        if not cycleCast then
            Debug("%s relancée", SpellName(spellId))
        end
        Verify(now)
    else
        -- Lancée par le joueur ou un autre addon : l'alternance attend. Deux
        -- d'affilée, ou une qui répond à notre alternance, c'est un autre
        -- addon qui alterne lui aussi, ou qui relance sa propre recherche.
        local answersOurs = cycleCast and now - castAt < 6
        -- Les lancements à la main espacés ne s'additionnent pas.
        if now - foreignAt > 30 then
            foreignCount = 0
        end
        foreignCount = (now - foreignAt < FOREIGN_HOLD or answersOurs) and foreignCount + 1 or 1
        foreignAt = now
        -- À pied, deux choix à la main rapprochés ne font pas un autre addon :
        -- seulement si l'alternance tourne, lui répond, ou en voyage.
        if foreignCount >= 2 and db.enabled and db.cycle and (cycling or answersOurs or CycleState(true)) then
            otherAddonAt = now
            if not warnedForeign then
                warnedForeign = true
                Print(T("un autre addon relance ses recherches pendant l'alternance : Track Keeper lui laisse la main. Pour utiliser l'alternance de Track Keeper, coupe l'alternance et la relance automatique de cet autre addon.",
                    "another add-on recasts its tracking during the cycle: Track Keeper steps aside. To use Track Keeper's cycle, turn off that add-on's cycling and automatic recast."))
            end
        end
    end
    UpdateButton()
end

function events.PLAYER_STARTED_MOVING()
    stopToken = stopToken + 1
    if waitingMove then
        waitingMove = false
        C_Timer.After(0.2, function() Try() end)
    end
end

function events.PLAYER_STOPPED_MOVING()
    stopToken = stopToken + 1
    if cycling and db.cycleStopRestore then
        local token = stopToken
        C_Timer.After(STOP_DELAY, function() RestoreOnStop(token, STOP_TRIES) end)
    end
end

function events.LOOT_OPENED()
    lootOpen = true
end

function events.LOOT_CLOSED()
    lootOpen = false
end

function events.SPELLS_CHANGED()
    textureToSpell = nil
    UpdateButton()
end

-- Le blocage arrive pendant CastSpellByID : un autre blocage (menu, options)
-- ne coupe pas les lancements.
function events.ADDON_ACTION_BLOCKED(addon)
    if addon == ADDON_NAME and not blocked and GetTime() - castAt < 0.5 then
        blocked = true
        Print(T("le jeu interdit à l'addon de lancer la recherche tout seul. Donne une touche à « Relancer la recherche » (Échap > Options > Raccourcis > Track Keeper) : l'addon te dira quand l'utiliser.",
            "the game does not let the add-on cast tracking by itself. Bind a key to \"Restore tracking\" (Esc > Options > Keybindings > Track Keeper): the add-on will tell you when to press it."))
    end
end
events.ADDON_ACTION_FORBIDDEN = events.ADDON_ACTION_BLOCKED

function events.UI_ERROR_MESSAGE(_, message)
    if GetTime() - castAt < 1 then
        Debug("refus du jeu : %s", tostring(message))
    end
end

-- ---------------------------------------------------------------------------
-- Actions, communes à /tk, au menu de l'icône et à la page d'options

local SOURCES = {
    fixed = T("choisie par toi", "picked by you"),
    last = T("la dernière utilisée", "last one used"),
    profession = T("d'après les métiers", "from professions"),
}

local SPEEDS = { 2, 2.5, 3, 3.5, 4, 5, 6, 8, 10 }

local refreshOptions        -- redessine la page d'options, définie plus bas
local OpenOptions
local SetIconShown          -- icône de la minicarte, définie plus bas

local function Changed()
    UpdateButton()
    if refreshOptions then
        refreshOptions()
    end
end

local function SetEnabled(on)
    db.enabled = on and true or false
    if on then
        Tick()
    else
        need = false
        LeaveCycle()
    end
    Changed()
end

-- Garde une recherche (nil : choix automatique) et la lance tout de suite.
local function Keep(id)
    db.fixed = id
    Changed()
    if id and db.enabled and ActiveTracking() ~= id then
        need = false
        SetNeed("choix du joueur")
        Try(true)
    end
end

local function SetDebug(on)
    db.debug = on and true or nil
    Changed()
end

local function CycleNames()
    local names = {}
    for _, id in ipairs(CycleSpells()) do
        names[#names + 1] = SpellName(id)
    end
    return table.concat(names, ", ")
end

local function CycleLine()
    if not db.cycle then
        return T("alternance coupée (/tk alterner pour l'activer).", "cycle off (/tk cycle to turn it on).")
    end
    if #CycleSpells() < 2 then
        return T("alternance activée, mais il faut au moins deux recherches connues dans sa liste.",
            "cycle on, but its list needs at least two known tracking abilities.")
    end
    local where = {}
    if db.cycleMount then
        where[#where + 1] = T("à cheval", "while mounted")
    end
    if db.cycleForms and KnowsTravelForm() then
        where[#where + 1] = T("en forme de voyage", "in travel form")
    end
    if db.cycleMove and KnowsMoveAbility() then
        where[#where + 1] = T("avec une capacité de déplacement", "with a movement ability")
    end
    if db.cycleRun then
        where[#where + 1] = T("en course à pied", "running on foot")
    end
    if #where == 0 then
        return T("alternance activée, mais aucune condition n'est cochée (monture, forme de voyage, capacité de déplacement, course).",
            "cycle on, but no condition is ticked (mount, travel form, movement ability, running).")
    end
    return format(T("alternance : %s, toutes les %s s, %s.", "cycle: %s, every %s s, %s."),
        CycleNames(), Seconds(db.cycleInterval or CYCLE_INTERVAL), table.concat(where, ", "))
end

-- ---------------------------------------------------------------------------
-- Infobulles

-- Une recherche : son nom, d'où elle vient, et si le personnage ne l'a pas
-- apprise.
local function SpellTooltip(tooltip, id)
    tooltip:SetText(SpellName(id), 1, 1, 1)
    tooltip:AddLine(format(T("Vient de : %s", "Comes from: %s"), SOURCE_OF[id] or "?"), 1, 0.82, 0)
    if not IsPlayerSpell(id) then
        tooltip:AddLine(T("Pas apprise par ce personnage.", "Not learned by this character."), 1, 0.3, 0.3)
    end
end

-- Le choix automatique : d'où vient la recherche qu'il garde.
local function AutoTooltip(tooltip)
    tooltip:SetText(T("Automatique", "Automatic"), 1, 1, 1)
    tooltip:AddLine(T("Garde la dernière recherche lancée à pied, de métier ou de classe.",
        "Keeps the last tracking cast on foot, profession or class."), 1, 0.82, 0, true)
    tooltip:AddLine(T("Sans elle : la première connue parmi les herbes, les minerais et les trésors.",
        "Without one: the first known among herbs, minerals and treasure."), 1, 0.82, 0, true)
    local id, source = WantedSpell()
    if id and db.fixed == nil then
        tooltip:AddLine(" ")
        tooltip:AddLine(format(T("En ce moment : %s (%s)", "Right now: %s (%s)"), SpellName(id), SOURCES[source]), 1, 1, 1)
    end
end

local GCD_NOTE = T("Chaque changement de recherche déclenche le temps de recharge global. L'alternance s'arrête en combat, quand tu t'arrêtes et quand tu cibles un ennemi.",
    "Each switch triggers the global cooldown. The cycle stops in combat, when you stand still and when you target an enemy.")

local function CycleTooltip(tooltip)
    tooltip:SetText(T("Alterner les recherches", "Cycle tracking"), 1, 1, 1)
    tooltip:AddLine(T("Passe d'une recherche à l'autre (colonne « Recherches alternées ») quand une des conditions cochées dessous est remplie. Le jeu n'en garde qu'une à la fois : l'alternance les montre sur la minicarte à tour de rôle.",
        "Switches from one tracking to the next (\"Cycled tracking\" column) when one of the ticked conditions below is met. The game keeps only one at a time: the cycle shows them on the minimap in turn."), 1, 0.82, 0, true)
    tooltip:AddLine(GCD_NOTE, 1, 0.82, 0, true)
end

local function MountTooltip(tooltip)
    tooltip:SetText(T("Monture", "Mount"), 1, 1, 1)
    tooltip:AddLine(T("Alterner à cheval.", "Cycle while mounted."), 1, 0.82, 0, true)
end

local function FormTooltip(tooltip)
    tooltip:SetText(T("Forme de voyage", "Travel form"), 1, 1, 1)
    tooltip:AddLine(format(T("Alterner sous %s ou %s (druide), et sous %s (chaman).", "Cycle in %s or %s (druid), and in %s (shaman)."),
        SpellName(783), SpellName(1066), SpellName(2645)), 1, 0.82, 0, true)
end

local function MoveTooltip(tooltip)
    tooltip:SetText(T("Capacité de déplacement", "Movement ability"), 1, 1, 1)
    tooltip:AddLine(format(T("Alterner sous %s ou %s (chasseur), même sans monture.", "Cycle under %s or %s (hunter), even without a mount."),
        SpellName(5118), SpellName(13159)), 1, 0.82, 0, true)
end

local function RunTooltip(tooltip)
    tooltip:SetText(T("En course", "Running"), 1, 1, 1)
    tooltip:AddLine(T("Alterner en courant à pied, sans monture ni forme (voyage, félin, ours...).",
        "Cycle while running on foot, without a mount or form (travel, cat, bear...)."), 1, 0.82, 0, true)
    tooltip:AddLine(T("Chaque changement déclenche le temps de recharge global : si tu cours vers un monstre sans le cibler, ton premier sort peut attendre jusqu'à 1,5 s.",
        "Each switch triggers the global cooldown: if you run at a monster without targeting it, your first spell may wait up to 1.5 s."), 1, 0.5, 0.25, true)
end

-- Bascule d'une condition de l'alternance, pour le menu et /tk.
local function ToggleFlag(key)
    db[key] = not db[key]
    if db[key] then
        SetCycle(true)
    end
end

local function StopTooltip(tooltip)
    tooltip:SetText(T("À l'arrêt, revenir à la recherche gardée", "When stopping, go back to the kept tracking"), 1, 1, 1)
    tooltip:AddLine(T("Dès que tu t'arrêtes pendant l'alternance, ta recherche gardée revient (colonne « Recherche gardée »). Ce lancement déclenche le temps de recharge global : un sort juste après (cueillette, monture, pierre de foyer) peut attendre jusqu'à 1,5 s. Rien n'est lancé si tu cibles un ennemi, ni si tu manges ou bois.",
        "As soon as you stop during the cycle, your kept tracking comes back (\"Kept tracking\" column). This cast triggers the global cooldown: a spell right after (gathering, mount, hearthstone) may wait up to 1.5 s. Nothing is cast while you target an enemy, eat or drink."), 1, 0.82, 0, true)
end

-- Ajoute une infobulle à une entrée du menu, si le jeu le permet.
local function MenuTooltip(element, fill)
    if element and element.SetTooltip then
        element:SetTooltip(function(tooltip)
            fill(tooltip)
        end)
    end
end

-- ---------------------------------------------------------------------------
-- Page d'options (Échap > Options > AddOns > Track Keeper)

local panel = CreateFrame("Frame")
panel.name = "Track Keeper"
panel:Hide()

local controls = {}
local category

-- Case à cocher, placée par Layout : label() donne son texte, get() son état,
-- set(coché) agit. usable(), pour une recherche : faux quand le personnage ne
-- l'a pas apprise ; la case est alors grisée avec la mention « (non apprise) ».
-- tooltip(GameTooltip), facultatif, remplit l'infobulle (aussi sur une case
-- grisée).
local function NewCheck(label, get, set, usable, tooltip)
    local check = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    check:SetSize(24, 24)
    local text = check.Text or check.text
    if not text then
        text = check:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        text:SetPoint("LEFT", check, "RIGHT", 2, 1)
    end
    text:SetFontObject("GameFontHighlight")
    check:SetScript("OnClick", function(self)
        set(self:GetChecked() and true or false)
        Changed()
    end)
    check.Refresh = function(self)
        local canUse = not usable or usable()
        text:SetText(canUse and label() or (label() .. T(" (non apprise)", " (not learned)")))
        -- La zone de la case couvre aussi son texte : infobulle et clic dessus.
        self:SetHitRectInsets(0, -(text:GetStringWidth() + 4), 0, 0)
        self:SetEnabled(canUse)
        text:SetTextColor(canUse and 1 or 0.5, canUse and 1 or 0.5, canUse and 1 or 0.5)
        self:SetChecked(canUse and get() and true or false)
    end
    if tooltip then
        -- Sans ça, une case grisée n'affiche pas d'infobulle.
        if check.SetMotionScriptsWhileDisabled then
            check:SetMotionScriptsWhileDisabled(true)
        end
        check:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            tooltip(GameTooltip)
            GameTooltip:Show()
        end)
        check:SetScript("OnLeave", function()
            GameTooltip:Hide()
        end)
    end
    controls[#controls + 1] = check
    return check
end

local function NewText(font, text)
    local line = panel:CreateFontString(nil, "ARTWORK", font)
    line:SetJustifyH("LEFT")
    line:SetText(text)
    return line
end

-- En haut, deux colonnes de réglages (général, alternance) ; en dessous,
-- deux colonnes de recherches (gardée, alternées), alignées ligne à ligne.
-- Chaque ligne : élément, décalage, hauteur, et visible() pour ce que le
-- personnage ne connaît pas (recherches de classe, formes, capacités).
local columns = { general = {}, cycle = {}, kept = {}, cycled = {} }
local COLUMN_X = { general = 16, cycle = 320, kept = 16, cycled = 320 }
local SETTINGS_TOP = -80

local function AddRow(column, region, indent, height, visible)
    local rows = columns[column]
    rows[#rows + 1] = { region = region, indent = indent, height = height, visible = visible }
end

local function PlaceColumn(column, top)
    local y = top
    for _, row in ipairs(columns[column]) do
        if not row.visible or row.visible() then
            row.region:ClearAllPoints()
            row.region:SetPoint("TOPLEFT", COLUMN_X[column] + row.indent, y)
            row.region:Show()
            y = y - row.height
        else
            row.region:Hide()
        end
    end
    return y
end

local function Layout()
    local general = PlaceColumn("general", SETTINGS_TOP)
    local cycle = PlaceColumn("cycle", SETTINGS_TOP)
    local lists = math.min(general, cycle) - 16
    PlaceColumn("kept", lists)
    PlaceColumn("cycled", lists)
end

local function SpellShown(id)
    return function()
        return PROFESSION[id] or IsPlayerSpell(id)
    end
end

local function SpellKnown(id)
    return function()
        return IsPlayerSpell(id)
    end
end

local function BuildOptions()
    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("Track Keeper")

    local intro = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    intro:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
    intro:SetWidth(600)
    intro:SetJustifyH("LEFT")
    intro:SetText(T("Garde ta recherche active (métier ou classe), même après la mort, et peut alterner les recherches en déplacement. Réglages propres à ce personnage.",
        "Keeps your tracking up (profession or class), even after death, and can cycle tracking on the move. Settings are per character."))

    -- En haut à gauche : réglages généraux.
    AddRow("general", NewText("GameFontNormal", T("Général", "General")), 0, 20)
    AddRow("general", NewCheck(function() return T("Actif", "On") end,
        function() return db.enabled end, SetEnabled), 0, 22)
    AddRow("general", NewCheck(function() return T("Icône sur la minicarte", "Minimap icon") end,
        function() return not db.minimap.hide end, function(on) SetIconShown(on) end), 0, 22)
    AddRow("general", NewCheck(function() return T("Debug (messages dans le chat)", "Debug (chat messages)") end,
        function() return db.debug end, SetDebug), 0, 22)

    -- En haut à droite : réglages de l'alternance.
    AddRow("cycle", NewText("GameFontNormal", T("Alternance", "Cycle")), 0, 20)
    AddRow("cycle", NewCheck(function() return T("Alterner les recherches", "Cycle tracking") end,
        function() return db.cycle end, SetCycle, nil, CycleTooltip), 0, 22)
    AddRow("cycle", NewText("GameFontDisableSmall", T("Quand :", "When:")), 28, 16)
    AddRow("cycle", NewCheck(function() return T("Monture", "Mount") end,
        function() return db.cycleMount end, function(on) db.cycleMount = on end,
        nil, MountTooltip), 24, 22)
    AddRow("cycle", NewCheck(function() return T("Forme de voyage", "Travel form") end,
        function() return db.cycleForms end, function(on) db.cycleForms = on end,
        nil, FormTooltip), 24, 22, KnowsTravelForm)
    AddRow("cycle", NewCheck(function() return T("Capacité de déplacement", "Movement ability") end,
        function() return db.cycleMove end, function(on) db.cycleMove = on end,
        nil, MoveTooltip), 24, 22, KnowsMoveAbility)
    AddRow("cycle", NewCheck(function() return T("En course", "Running") end,
        function() return db.cycleRun end, function(on) db.cycleRun = on end,
        nil, RunTooltip), 24, 22)
    AddRow("cycle", NewCheck(function() return T("À l'arrêt, revenir à la recherche gardée", "When stopping, back to kept tracking") end,
        function() return db.cycleStopRestore end, SetCycleStopRestore,
        nil, StopTooltip), 0, 22)

    local speedLabel = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    local function Step(direction)
        local current = db.cycleInterval or CYCLE_INTERVAL
        local pick = current
        for index, seconds in ipairs(SPEEDS) do
            if seconds == current then
                pick = SPEEDS[index + direction] or current
                break
            elseif direction > 0 and seconds > current then
                pick = seconds
                break
            elseif direction < 0 and seconds < current then
                pick = seconds
            end
        end
        SetCycleInterval(pick)
        Changed()
    end
    local slower = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    slower:SetSize(26, 22)
    slower:SetPoint("LEFT", speedLabel, "RIGHT", 12, 0)
    slower:SetText("-")
    slower:SetScript("OnClick", function() Step(-1) end)
    local faster = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    faster:SetSize(26, 22)
    faster:SetPoint("LEFT", slower, "RIGHT", 4, 0)
    faster:SetText("+")
    faster:SetScript("OnClick", function() Step(1) end)
    speedLabel.Refresh = function(self)
        self:SetText(format(T("Une recherche toutes les %s s", "One tracking every %s s"), Seconds(db.cycleInterval or CYCLE_INTERVAL)))
    end
    controls[#controls + 1] = speedLabel
    AddRow("cycle", speedLabel, 6, 30)

    -- En dessous, à gauche : la recherche gardée.
    AddRow("kept", NewText("GameFontNormal", T("Recherche gardée", "Kept tracking")), 0, 20)
    AddRow("kept", NewCheck(function() return T("Automatique", "Automatic") end,
        function() return db.fixed == nil or not IsPlayerSpell(db.fixed) end, function() Keep(nil) end, nil, AutoTooltip), 0, 22)
    for _, id in ipairs(CHOICES) do
        AddRow("kept", NewCheck(function() return SpellName(id) end,
            function() return db.fixed == id end, function() Keep(id) end,
            SpellKnown(id), function(tooltip) SpellTooltip(tooltip, id) end), 0, 22, SpellShown(id))
    end

    -- En dessous, à droite : les recherches alternées, sur les mêmes lignes.
    AddRow("cycled", NewText("GameFontNormal", T("Recherches alternées", "Cycled tracking")), 0, 20)
    AddRow("cycled", NewText("GameFontDisableSmall", T("au moins deux, dans cet ordre", "at least two, in this order")), 6, 22)
    for _, id in ipairs(CHOICES) do
        AddRow("cycled", NewCheck(function() return SpellName(id) end,
            function() return InCycle(id) end, function(on) SetInCycle(id, on) end,
            SpellKnown(id), function(tooltip) SpellTooltip(tooltip, id) end), 0, 22, SpellShown(id))
    end
end

refreshOptions = function()
    if not panel:IsShown() then
        return
    end
    Layout()
    for _, control in ipairs(controls) do
        control:Refresh()
    end
end
panel:SetScript("OnShow", function() refreshOptions() end)

local function RegisterOptions()
    BuildOptions()
    if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
        category = Settings.RegisterCanvasLayoutCategory(panel, "Track Keeper")
        Settings.RegisterAddOnCategory(category)
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(panel)
    end
end

OpenOptions = function()
    if category and Settings.OpenToCategory then
        Settings.OpenToCategory(category:GetID())
    elseif InterfaceOptionsFrame_OpenToCategory then
        InterfaceOptionsFrame_OpenToCategory(panel)
    end
end

-- ---------------------------------------------------------------------------
-- Icône de la minicarte
--
-- Clic gauche : menu ; clic droit : alternance ; glisser : déplacer l'icône
-- autour de la minicarte. Elle montre une carte avec des points de
-- recherche, grisée quand l'addon est coupé.

-- Carte pliée avec des points de recherche (Icon.tga, dans le dossier de
-- l'addon, dessiné par Outils/icone.py). Un fichier nouveau n'est vu
-- qu'après un redémarrage du jeu.
local DEFAULT_ICON = "Interface\\AddOns\\" .. ADDON_NAME .. "\\Icon"

local icon = CreateFrame("Button", "TrackKeeperMinimapButton", Minimap)
icon:SetSize(31, 31)
icon:SetFrameStrata("MEDIUM")
icon:SetFrameLevel(8)
icon:RegisterForClicks("LeftButtonUp", "RightButtonUp")
icon:RegisterForDrag("LeftButton")
icon:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
icon:Hide()

local iconBorder = icon:CreateTexture(nil, "OVERLAY")
iconBorder:SetSize(53, 53)
iconBorder:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
iconBorder:SetPoint("TOPLEFT")

local iconBackground = icon:CreateTexture(nil, "BACKGROUND")
iconBackground:SetSize(20, 20)
iconBackground:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
iconBackground:SetPoint("TOPLEFT", 7, -5)

local iconTexture = icon:CreateTexture(nil, "ARTWORK")
iconTexture:SetSize(17, 17)
iconTexture:SetPoint("TOPLEFT", 7, -6)
iconTexture:SetTexture(DEFAULT_ICON)

local function PlaceIcon()
    local angle = math.rad(db.minimap.angle or 200)
    local radius = Minimap:GetWidth() / 2 + 5
    icon:ClearAllPoints()
    icon:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

SetIconShown = function(on)
    db.minimap.hide = not on or nil
    icon:SetShown(on and true or false)
end

RefreshUI = function()
    if not db then
        return
    end
    -- Toujours la carte : la recherche en cours est déjà sur la minicarte du
    -- jeu, et dans l'infobulle.
    iconTexture:SetTexture(DEFAULT_ICON)
    iconTexture:SetDesaturated(not db.enabled)
end

local function OpenMenu(owner)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        OpenOptions()
        return
    end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle("Track Keeper")
        root:CreateCheckbox(T("Actif", "On"),
            function() return db.enabled end,
            function() SetEnabled(not db.enabled) end)

        root:CreateDivider()
        root:CreateTitle(T("Recherche gardée", "Kept tracking"))
        MenuTooltip(root:CreateRadio(T("Automatique", "Automatic"),
            function() return db.fixed == nil or not IsPlayerSpell(db.fixed) end,
            function() Keep(nil) end), AutoTooltip)
        for _, id in ipairs(CHOICES) do
            if IsPlayerSpell(id) then
                MenuTooltip(root:CreateRadio(SpellName(id),
                    function() return db.fixed == id end,
                    function() Keep(id) end), function(tooltip) SpellTooltip(tooltip, id) end)
            end
        end

        root:CreateDivider()
        root:CreateCheckbox(T("Alterner les recherches", "Cycle tracking"),
            function() return db.cycle end,
            function() SetCycle(not db.cycle) Changed() end)
        local when = root:CreateButton(T("Quand alterner", "When to cycle"))
        MenuTooltip(when:CreateCheckbox(T("Monture", "Mount"),
            function() return db.cycleMount end,
            function() ToggleFlag("cycleMount"); Changed() end), MountTooltip)
        if KnowsTravelForm() then
            MenuTooltip(when:CreateCheckbox(T("Forme de voyage", "Travel form"),
                function() return db.cycleForms end,
                function() ToggleFlag("cycleForms"); Changed() end), FormTooltip)
        end
        if KnowsMoveAbility() then
            MenuTooltip(when:CreateCheckbox(T("Capacité de déplacement", "Movement ability"),
                function() return db.cycleMove end,
                function() ToggleFlag("cycleMove"); Changed() end), MoveTooltip)
        end
        MenuTooltip(when:CreateCheckbox(T("En course", "Running"),
            function() return db.cycleRun end,
            function() ToggleFlag("cycleRun"); Changed() end), RunTooltip)
        MenuTooltip(root:CreateCheckbox(T("À l'arrêt, revenir à la recherche gardée", "When stopping, back to kept tracking"),
            function() return db.cycleStopRestore end,
            function() SetCycleStopRestore(not db.cycleStopRestore); Changed() end), StopTooltip)
        local list = root:CreateButton(T("Recherches alternées", "Cycled tracking"))
        for _, id in ipairs(CHOICES) do
            if IsPlayerSpell(id) then
                MenuTooltip(list:CreateCheckbox(SpellName(id),
                    function() return InCycle(id) end,
                    function() SetInCycle(id, not InCycle(id)) Changed() end),
                    function(tooltip) SpellTooltip(tooltip, id) end)
            end
        end
        local speed = root:CreateButton(format(T("Vitesse : %s s", "Speed: %s s"), Seconds(db.cycleInterval or CYCLE_INTERVAL)))
        for _, seconds in ipairs(SPEEDS) do
            speed:CreateRadio(Seconds(seconds) .. " s",
                function() return (db.cycleInterval or CYCLE_INTERVAL) == seconds end,
                function() SetCycleInterval(seconds) Changed() end)
        end

        root:CreateDivider()
        root:CreateButton(T("Options...", "Options..."), function() OpenOptions() end)
    end)
end

icon:SetScript("OnClick", function(self, mouse)
    GameTooltip:Hide()
    if mouse == "RightButton" then
        SetCycle(not db.cycle)
        Changed()
        Print(CycleLine())
    else
        OpenMenu(self)
    end
end)

icon:SetScript("OnDragStart", function(self)
    GameTooltip:Hide()
    self:LockHighlight()
    self:SetScript("OnUpdate", function()
        local centerX, centerY = Minimap:GetCenter()
        local cursorX, cursorY = GetCursorPosition()
        local scale = Minimap:GetEffectiveScale()
        db.minimap.angle = math.deg(math.atan2(cursorY / scale - centerY, cursorX / scale - centerX)) % 360
        PlaceIcon()
    end)
end)

icon:SetScript("OnDragStop", function(self)
    self:SetScript("OnUpdate", nil)
    self:UnlockHighlight()
end)

icon:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("Track Keeper")
    if not db.enabled then
        GameTooltip:AddLine(T("Coupé", "Off"), 1, 0.3, 0.3)
    else
        local id = WantedSpell()
        local current = CurrentTracking()
        GameTooltip:AddDoubleLine(T("Recherche gardée", "Kept tracking"),
            id and SpellName(id) or T("aucune", "none"), nil, nil, nil, 1, 1, 1)
        GameTooltip:AddDoubleLine(T("En cours", "Current"),
            current and SpellName(current) or T("aucune", "none"), nil, nil, nil, 1, 1, 1)
        local cycleText = T("coupée", "off")
        if db.cycle then
            local hold = CycleHold()
            cycleText = hold and (T("en pause : ", "paused: ") .. hold) or T("en cours", "running")
        end
        GameTooltip:AddDoubleLine(T("Alternance", "Cycle"), cycleText, nil, nil, nil, 1, 1, 1)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(T("Clic gauche : menu", "Left-click: menu"), 0.6, 0.6, 0.6)
    GameTooltip:AddLine(T("Clic droit : alternance oui / non", "Right-click: cycle on / off"), 0.6, 0.6, 0.6)
    GameTooltip:AddLine(T("Glisser : déplacer l'icône", "Drag: move the icon"), 0.6, 0.6, 0.6)
    GameTooltip:Show()
end)

icon:SetScript("OnLeave", function()
    GameTooltip:Hide()
end)

-- ---------------------------------------------------------------------------
-- Commande /tk

local function Status()
    if not db.enabled then
        Print(T("coupé (/tk on pour le réactiver).", "off (/tk on to turn it back on)."))
        return
    end
    local id, source = WantedSpell()
    local active = CurrentTracking()
    Print(format(T("recherche gardée : %s ; en cours : %s.", "kept tracking: %s; current: %s."),
        id and (SpellName(id) .. " (" .. SOURCES[source] .. ")") or T("aucune (lance une recherche à pied, ou choisis-la avec /tk)", "none (cast a tracking on foot, or pick one with /tk)"),
        active and SpellName(active) or T("aucune", "none")))
    Print(CycleLine())
    if blocked then
        Print(T("le jeu bloque le lancement automatique : utilise ta touche « Relancer la recherche ».",
            "the game blocks automatic casts: use your \"Restore tracking\" key."))
    end
    if not mapTrusted then
        Print(T("la minicarte ne montre pas la recherche : seule la mort est suivie.",
            "the minimap does not show tracking: only deaths are handled."))
    end
end

local function Help()
    Print("/tk : " .. T("état", "status"))
    Print("/tk herbes | minerais | tresors | poissons : " .. T("garder cette recherche", "keep this tracking"))
    Print("/tk betes | humanoides | morts-vivants | camoufles | elementaires | demons | geants | draconiens : "
        .. T("garder ce pistage (chasseur ; démons pour le démoniste, morts-vivants pour le paladin)",
            "keep this tracking (hunter; demons for warlocks, undead for paladins)"))
    Print("/tk auto : " .. T("la dernière recherche utilisée, sinon d'après les métiers", "last tracking used, else from professions"))
    Print("/tk alterner : " .. T("alterner les recherches selon les conditions cochées (de nouveau pour couper)", "cycle tracking under the ticked conditions (again to stop)"))
    Print("/tk alterner herbes minerais... : " .. T("choisir les recherches alternées", "pick the cycled tracking"))
    Print("/tk alterner monture | forme | capacite | course : " .. T("alterner dans ce cas, oui ou non", "cycle in that case, on or off"))
    Print("/tk alterner arret : " .. T("à l'arrêt, revenir à la recherche gardée, oui ou non", "when stopping, go back to the kept tracking, on or off"))
    Print("/tk vitesse 2-10 : " .. T("secondes entre deux recherches de l'alternance", "seconds between two cycled tracking"))
    Print("/tk options : " .. T("page d'options", "options page"))
    Print("/tk icone : " .. T("afficher ou cacher l'icône de la minicarte", "show or hide the minimap icon"))
    Print("/tk on | off : " .. T("activer ou couper l'addon", "turn the add-on on or off"))
    Print("/tk debug : " .. T("afficher ce que fait l'addon", "show what the add-on does"))
end

local CYCLE_WORDS = { alterner = true, alternance = true, cycle = true }
local SPEED_WORDS = { vitesse = true, speed = true }
local ICON_WORDS = { icone = true, ["icône"] = true, icon = true }
local CONDITION_NAMES = {
    cycleMount = T("monture", "mount"),
    cycleForms = T("forme de voyage", "travel form"),
    cycleMove = T("capacité de déplacement", "movement ability"),
    cycleRun = T("en course", "running"),
}
local CONDITION_WORDS = {
    monture = "cycleMount", mount = "cycleMount",
    forme = "cycleForms", form = "cycleForms",
    capacite = "cycleMove", ["capacité"] = "cycleMove", guepard = "cycleMove", ["guépard"] = "cycleMove",
    cheetah = "cycleMove", aspect = "cycleMove",
    course = "cycleRun", courir = "cycleRun", pied = "cycleRun", run = "cycleRun", running = "cycleRun",
}

local function CycleCommand(words)
    local second = words[2]
    if not second then
        SetCycle(not db.cycle)
    elseif second == "on" or second == "off" then
        SetCycle(second == "on")
    elseif second == "arret" or second == "arrêt" then
        SetCycleStopRestore(not db.cycleStopRestore)
    elseif CONDITION_WORDS[second] then
        local key = CONDITION_WORDS[second]
        ToggleFlag(key)
        Print(format("%s : %s", CONDITION_NAMES[key], db[key] and T("oui", "on") or T("non", "off")))
    else
        local list = {}
        for index = 2, #words do
            local id = KeywordSpell(words[index])
            if not id then
                Print(format(T("recherche inconnue : %s (/tk aide pour la liste).",
                    "unknown tracking: %s (/tk help for the list)."), words[index]))
                return
            end
            if not tContains(list, id) then
                list[#list + 1] = id
            end
        end
        db.cycleSpells = list
        SetCycle(true)
    end
    Changed()
    Print(CycleLine())
end

SLASH_TRACKKEEPER1 = "/tk"
SLASH_TRACKKEEPER2 = "/trackkeeper"
SlashCmdList.TRACKKEEPER = function(message)
    local words = {}
    for word in strtrim(message or ""):lower():gmatch("%S+") do
        words[#words + 1] = word
    end
    local word = words[1] or ""
    if word == "" then
        Status()
    elseif word == "on" then
        SetEnabled(true)
        Print(T("actif.", "on."))
    elseif word == "off" then
        SetEnabled(false)
        Print(T("coupé.", "off."))
    elseif word == "auto" then
        Keep(nil)
        Status()
    elseif word == "debug" then
        SetDebug(not db.debug)
        Print(db.debug and T("debug activé.", "debug on.") or T("debug coupé.", "debug off."))
    elseif word == "options" or word == "config" then
        OpenOptions()
    elseif ICON_WORDS[word] then
        SetIconShown(db.minimap.hide)
        Changed()
        Print(db.minimap.hide and T("icône cachée (/tk icone pour la remettre).", "icon hidden (/tk icon to bring it back).")
            or T("icône affichée.", "icon shown."))
    elseif CYCLE_WORDS[word] then
        CycleCommand(words)
    elseif SPEED_WORDS[word] then
        local text = (words[2] or ""):gsub(",", ".")
        local seconds = tonumber(text)
        if not seconds or seconds ~= seconds then
            Print(T("donne un nombre de secondes, de 2 à 10 : /tk vitesse 4", "give a number of seconds, 2 to 10: /tk speed 4"))
            return
        end
        SetCycleInterval(seconds)
        Changed()
        Print(CycleLine())
    elseif KEYWORDS[word] then
        local id = KeywordSpell(word)
        if not IsPlayerSpell(id) then
            Print(format(T("ce personnage ne connaît pas %s.", "this character does not know %s."), SpellName(id)))
            return
        end
        Keep(id)
        Print(format(T("recherche gardée : %s.", "kept tracking: %s."), SpellName(id)))
    else
        Help()
    end
end

-- ---------------------------------------------------------------------------
-- Démarrage

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:SetScript("OnEvent", function(_, event, ...)
    if event == "ADDON_LOADED" then
        if ... ~= ADDON_NAME then
            return
        end
        frame:UnregisterEvent("ADDON_LOADED")
        TrackKeeperCharDB = TrackKeeperCharDB or {}
        db = TrackKeeperCharDB
        if db.enabled == nil then
            db.enabled = true
        end
        db.minimap = db.minimap or {}
        if db.cycleMount == nil then
            db.cycleMount = true
        end
        if db.cycleForms == nil then
            db.cycleForms = true
        end
        if db.cycleMove == nil then
            db.cycleMove = db.cycleCheetah ~= false
        end
        db.cycleCheetah = nil
        if db.cycleRun == nil then
            db.cycleRun = false     -- à pied, le temps de recharge global gênerait : à cocher soi-même
        end
        if db.cycleStopRestore == nil then
            db.cycleStopRestore = true
        end
        for name in pairs(events) do
            if name == "UNIT_SPELLCAST_SUCCEEDED" then
                frame:RegisterUnitEvent(name, "player")
            else
                frame:RegisterEvent(name)
            end
        end
        C_Timer.NewTicker(TICK, function() Tick(true) end)
        StartCycleTicker()
        RegisterOptions()
        PlaceIcon()
        SetIconShown(not db.minimap.hide)
        RefreshUI()
        return
    end
    events[event](...)
end)
