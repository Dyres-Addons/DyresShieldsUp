local _, ns = ...
local DyresToolkit = ns.toolkit

-- Character macros, for every Dyre's AddOn (Toolkit 2.5.0, engine stage A;
-- lead-approved plan, 2026-11-01). Moved from Warlock Tools Forever 1.4.1
-- (Stones.lua's writer and slot check, Control.lua's macro text) and Mage
-- Tools Forever 1.2.3 (Conjure.lua's writer, Polymorph.lua's macro text),
-- which keep their own copies until each switches over.
--
-- Rules every Dyre's AddOn keeps: macros change only out of combat; AddOn
-- code never calls SetRaidTarget, so a marker comes only from a macro's /tm,
-- which runs from your key press, untainted, also in combat; spells are cast
-- with /use. The focus macros' @focus clauses have no `exists` (Dyre,
-- 2026-11-12: "exists is a no-op, drop it"): `harm` is false with no unit,
-- so `[@focus,harm,nodead]` already fails without a focus.

local MACRO_ICON = 134400
-- Leave the last character slots free for the player's own macros.
local MACRO_SLOT_CUSHION = 2
local MACRO_FUNCTIONS = {"GetMacroIndexByName", "GetNumMacros", "GetMacroBody", "CreateMacro", "EditMacro",
    "DeleteMacro", "InCombatLockdown"}

-- MAX_CHARACTER_MACROS is a global only once Blizzard's Macro window has
-- loaded; the constant table always has it (WTF, in client: the missing
-- global silently turned the macros off).
function DyresToolkit.CharacterMacroLimit()
    local constants = type(Constants) == "table" and Constants.MacroConsts
    if type(constants) == "table" and type(constants.MAX_CHARACTER_MACROS) == "number" then
        return constants.MAX_CHARACTER_MACROS
    end
    if type(MAX_CHARACTER_MACROS) == "number" then
        return MAX_CHARACTER_MACROS
    end
end

-- Whether this client can keep character macros, else the first thing missing.
function DyresToolkit.MacrosAvailable()
    for _, name in ipairs(MACRO_FUNCTIONS) do
        if type(_G[name]) ~= "function" then
            return false, name
        end
    end
    if not DyresToolkit.CharacterMacroLimit() then
        return false, "Constants.MacroConsts.MAX_CHARACTER_MACROS"
    end
    return true
end

-- Work that must wait for the end of combat: one entry per key, so a second
-- request in combat replaces the first. Runs on PLAYER_REGEN_ENABLED.
local pending, order = {}, {}
local regen

local function RunPending()
    regen:UnregisterEvent("PLAYER_REGEN_ENABLED")
    local work, keys = pending, order
    pending, order = {}, {}
    for _, key in ipairs(keys) do
        -- A key run since (out of combat) is gone.
        local fn = work[key]
        work[key] = nil
        if fn then
            fn()
        end
    end
end

-- Runs fn now out of combat (true), else once combat ends (false).
function DyresToolkit.OutOfCombat(key, fn)
    if not InCombatLockdown() then
        pending[key] = nil
        fn()
        return true
    end
    if not pending[key] then
        order[#order + 1] = key
    end
    pending[key] = fn
    if not regen then
        regen = CreateFrame("Frame")
        regen:SetScript("OnEvent", RunPending)
    end
    regen:RegisterEvent("PLAYER_REGEN_ENABLED")
    return false
end

-- A macro keeper: writes, adopts, and deletes one AddOn's character macros.
-- spec: {owned = a table in the caller's saved variables (name -> true: the
-- macros this AddOn keeps, so ownership outlives a reload; the engine never
-- owns SavedVariables), warn = function(text) end (once, when no slot is
-- free), icon = texture (default the question mark, which #showtooltip
-- fills)}. Without `owned`, ownership lasts this session only.
-- keeper:Write(name, body, oldNames) gives what it did: "created", "adopted"
-- (a macro of that exact name was there and is not in `owned`: another
-- Dyre's AddOn's, which this one keeps now, never a second copy; once),
-- "renamed" (an old name, renamed in place so action bar slots keep it),
-- "edited", or "unchanged"; else nil and why: "combat", "unavailable", or
-- "full". Macros change only out of combat: wrap calls in OutOfCombat.
function DyresToolkit.CreateMacroKeeper(spec)
    spec = spec or {}
    local keeper = {written = spec.owned or {}, warned = false}
    local icon = spec.icon or MACRO_ICON

    function keeper:Available()
        return (DyresToolkit.MacrosAvailable())
    end

    -- Whether a character macro of this exact name exists.
    function keeper:Has(name)
        return self:Available() and GetMacroIndexByName(name) > 0
    end

    function keeper:Write(name, body, oldNames)
        if not self:Available() then
            return nil, "unavailable"
        end
        if InCombatLockdown() then
            return nil, "combat"
        end
        local index = GetMacroIndexByName(name)
        if index == 0 then
            for _, oldName in ipairs(oldNames or {}) do
                local oldIndex = GetMacroIndexByName(oldName)
                if oldIndex > 0 then
                    EditMacro(oldIndex, name, icon, body)
                    self.written[name] = true
                    return "renamed"
                end
            end
            local _, numCharacter = GetNumMacros()
            if DyresToolkit.CharacterMacroLimit() - numCharacter <= MACRO_SLOT_CUSHION then
                if not self.warned and spec.warn then
                    self.warned = true
                    spec.warn("No free character macro slot for \"" .. name .. "\"; free one and it is added.")
                end
                return nil, "full"
            end
            CreateMacro(name, icon, body, true)
            self.written[name] = true
            return "created"
        end
        local adopted = not self.written[name]
        self.written[name] = true
        if GetMacroBody(index) ~= body then
            EditMacro(index, name, icon, body)
            return adopted and "adopted" or "edited"
        end
        return adopted and "adopted" or "unchanged"
    end

    -- Deletes the macro of this name, out of combat; whether one was deleted.
    function keeper:Delete(name)
        if not self:Available() or InCombatLockdown() then
            return false
        end
        self.written[name] = nil
        local index = GetMacroIndexByName(name)
        if index > 0 then
            DeleteMacro(index)
            return true
        end
        return false
    end

    return keeper
end

-- Macro text -----------------------------------------------------------------

-- The game's /tm for a unit, or nothing for no marker. "!" keeps a second
-- press from toggling the marker off; "harm" keeps it from marking nothing
-- (false with no unit).
function DyresToolkit.MarkLine(unit, marker)
    if type(marker) ~= "number" or marker <= 0 then
        return nil
    end
    return "/tm [@" .. unit .. ",harm,nodead] !" .. marker
end

-- The focus lines (Dyre, 2026-11-12, tested in client; from an MTF player:
-- "Once in battle, the polymorph macro doesn't work"). The game's /focus
-- (SlashCommands.lua, live 580, classic_era 576) runs FocusUnit(action) when
-- the clause's unit is "focus", and the action text is empty, so a @focus
-- clause focuses your target: it can never keep the focus. So the line
-- matches only when the focus must change, and no match keeps it:
--   the mob under the mouse; a missing or friendly focus (noharm is true with
--   no unit) or a dead focus: your target. A live enemy focus: no clause
--   matches, the focus stays ("Once focus is set, it's locked on").
-- CLEAR_LINE comes first (Dyre: "someone can shift-click, clear and retarget
-- something"): Shift or a right-click (Dyre, 2026-11-13: "make it so the
-- user can use shift or right-click to get the switching focus behavior";
-- [btn:2] is the action button's right mouse button; a key binding is
-- always button 1, so with a key only Shift clears) clears the focus;
-- /focus then takes the mouseover or target. No dead test (Dyre: "Focus is auto-lost if the mob dies"). Only
-- while focus works: the chain's macros stay under 255 letters ("Polymorph:
-- Turtle" with the Era chain is 236; with this line, 267), and the chain
-- does not rely on the focus.
local CLEAR_LINE = "/clearfocus [mod:shift][btn:2]"
local FOCUS_LINE = "/focus [@mouseover,harm,nodead][@focus,noharm][@focus,dead]"
-- Not sticky (2.27.0; Dyre, 2026-12-11: "Yes, make it symmetric"): the
-- mirror of the sticky form. Shift or a right-click recasts on the focus
-- and stops (no /focus runs, so the focus stays); a plain press makes the
-- mob under the mouse, else your target, the focus. With neither, no clause
-- matches and the focus stays, so a plain press recasts on it too. The
-- Shift lines use only conditions the sticky form already uses in client
-- (mod:shift, btn:2, /stopmacro), not a negated btn.
local MOVE_LINE = "/focus [@mouseover,harm,nodead][harm,nodead]"
local RECAST = "[mod:shift,@focus,harm,nodead%s][btn:2,@focus,harm,nodead%s]"
local STOP_LINE = "/stopmacro [mod:shift][btn:2]"
-- Until a focus is seen to work, each line falls back to the mob under the
-- mouse, then your target (the /focus line stays: on Forever it sets the
-- focus that teaches FocusWorks; on Era it does nothing).
local FALLBACK = "[@mouseover,harm,nodead%s][harm,nodead%s]"

-- ",pet:<family>" for your pet's family in the client's language (2.11.1: the
-- English "pet:Succubus/Incubus" matched nothing on other clients; [pet:x]
-- tests the pet's name or family as the client names it). The macro is
-- written while the pet knows the spell, and again on UNIT_PET, so it names
-- the pet out then. "" with no pet, a secret or empty family, or one with a
-- character a macro condition cannot hold.
function DyresToolkit.PetFamilyCondition()
    local family = type(UnitCreatureFamily) == "function" and UnitCreatureFamily("pet")
    if DyresToolkit.IsSecret(family) or type(family) ~= "string" or family == ""
            or family:find("[%[%],;/:]") then
        return ""
    end
    return ",pet:" .. family
end

-- A macro body holds at most 255 bytes (the game cuts a longer one). A spell
-- name in Cyrillic takes 2 bytes a letter, in Chinese 3, so a long one can
-- pass it (a localization audit, 2026-11-20: Shackle Undead in Russian, 268).
DyresToolkit.MACRO_MAX_BYTES = 255

-- A control spell's macro: keep a live enemy focus (Shift clears it), else
-- make the mob under the mouse, else your target, your focus, mark it, and cast on it. options:
--   spell      the spell ID or name (an ID with no name here gives nil)
--   marker     a raid marker index for the /tm line, or nil/0 for none
--   condition  extra macro conditions for the cast, such as ",pet:Succubus/Incubus"
--   chain      true: fall back to mouseover, then target (default: not FocusWorks())
--   shift      Fear's default: not sticky
--   sticky     (2.27.0; Dyre, 2026-12-11: "Sticky CC focus", per spell)
--              true: a plain press keeps a live focus, Shift or right-click
--              moves it; false: a plain press moves it, Shift or
--              right-click recasts on it. nil: not shift. A marker goes on
--              the focus in both forms (Fear has none).
--   untargeted a spell with no target (Howl of Terror, Psychic Scream,
--              Freezing Trap): only the cast line
DyresToolkit.STICKY_FOCUS_VERSION = 1

-- A control macro def's key for its saved choices (its spell's control key,
-- else its own key, as Seduction's), and whether it keeps its focus by
-- default: Fear moves it (it hits several mobs); Polymorph and the rest keep
-- it (Dyre, 2026-12-11). nil for an untargeted spell's macro.
function DyresToolkit.MacroKey(def)
    return type(def) == "table" and (def.known or def.key) or nil
end

function DyresToolkit.MacroSticky(def)
    return not def.shift
end

function DyresToolkit.FocusCastMacro(options)
    local spell = options.spell
    if type(spell) == "number" then
        spell = DyresToolkit.SpellName(spell)
    end
    if type(spell) ~= "string" or spell == "" then
        return nil
    end
    local chain = options.chain
    if chain == nil then
        chain = not DyresToolkit.FocusWorks()
    end
    local condition = options.condition or ""
    local fallback = chain and FALLBACK:format(condition, condition) or ""
    local sticky = options.sticky
    if sticky == nil then
        sticky = not options.shift
    end
    -- Too long for a macro: each step gives up the least: 1 the tooltip's
    -- name ("#showtooltip" alone takes the first cast line's spell), 2 the
    -- marker's fallback to mouseover and target, 3 the marker line, 4 the
    -- Shift and right-click lines (the sticky clear, or the recast). The cast line always stays whole.
    local function Build(step)
        local show = step >= 1 and "#showtooltip" or "#showtooltip " .. spell
        if options.untargeted then
            return show .. "\n/use " .. spell
        end
        local mark = step < 3 and DyresToolkit.MarkLine("focus", options.marker) or nil
        if mark and chain and step < 2 then
            mark = mark:gsub(" !", FALLBACK:format("", "") .. " !", 1)
        end
        if not sticky then
            local lines = {show}
            if not chain and step < 4 then
                lines[#lines + 1] = "/use " .. RECAST:format(condition, condition) .. " " .. spell
                lines[#lines + 1] = STOP_LINE
            end
            lines[#lines + 1] = MOVE_LINE
            lines[#lines + 1] = mark
            lines[#lines + 1] = "/use [@focus,harm,nodead" .. condition .. "]" .. fallback .. " " .. spell
            return table.concat(lines, "\n")
        end
        local lines = {show}
        if not chain and step < 4 then
            lines[#lines + 1] = CLEAR_LINE
        end
        lines[#lines + 1] = FOCUS_LINE
        lines[#lines + 1] = mark
        lines[#lines + 1] = "/use [@focus,harm,nodead" .. condition .. "]" .. fallback .. " " .. spell
        return table.concat(lines, "\n")
    end
    local body
    for step = 0, 4 do
        body = Build(step)
        if #body <= DyresToolkit.MACRO_MAX_BYTES then
            return body
        end
    end
    -- Nothing fits: the shortest; the game cuts its end.
    return body
end
