local addonName, ns = ...

-- Shield display: a self-contained component any AddOn can ship (author-
-- approved: Mage Tools Forever now; a standalone AddOn or other class AddOns
-- later). It needs nothing from its host but a settings table and a report
-- function, given to ShieldDisplay.Initialize.
--
-- A segmented crescent to the right of your character fills from the bottom
-- with your remaining absorb from any source (your Ice Barrier, a Priest's
-- Power Word: Shield, a Voidwalker's Sacrifice, a trinket), measured against
-- the shield's size when it landed, in the shield's color, with the amount as
-- a number below (author-approved, after NaN Shield). The size is the absorb
-- total captured as the shield lands: stored and passed on, never read.
--
-- The client returns the absorb amount only as a secret value: AddOn code can
-- never read, compare, or do math on it, and curve objects refuse secrets from
-- AddOn code. The StatusBar and FontString methods that accept secrets from
-- AddOn code (SetValue, SetMinMaxValues, SetText) and AbbreviateNumbers show it
-- anyway; the ring tracks it live, also in combat. The ring's opacity is the
-- absorb itself (SetAlpha accepts secrets from AddOn code; opacity stops at 1),
-- so the moment a shield is used up the whole ring drops, in combat too, as
-- frame AddOns' absorb bars do (author-approved). When to show it comes from
-- your own shield casts and from absorb changes (both readable in combat), for
-- the shield's length; out of combat your buffs are read too, so a shield that
-- broke early hides then.
--
-- While Seal of Fury is up, tiny absorbs never show (the seal gives a few
-- points with every melee hit, used up at once, so the ring flickered). Any
-- other time every absorb shows to its last point (a player's report: Power
-- Word: Shield vanished with a fifth of it left). The absorb cannot be
-- compared, so a hidden gate bar does it: its range is one point wide, ending
-- at the minimum, so its fill is empty below the minimum and full from it. A
-- clipping frame spans that fill, and the crescent sits inside it; the number
-- has a gate of its own.
--
-- The size setting scales the crescents only (author-approved: large arcs
-- with large text were disconcerting). The number and the icon row keep their
-- own sizes (textScale, iconScale): each sits in a frame scaled against the
-- crescents' scale, anchored with no offsets so it follows the crescent's
-- foot. The engine's slots are never resized: the icons and the timed
-- crescents are separate slots in two containers, one under each frame.
--
-- Shields with no absorb amount drain with time instead (see `timed` below):
-- Mana Shield in the inner crescent, and bubbles (Ice Block, Divine Shield,
-- Divine Protection, Blessing of Protection: immunities with only a duration) in the
-- innermost one (author-approved: concentric arcs where they can work, by
-- time, since the client gives AddOns only the combined absorb).
--
-- Several shields can be up at once (Ice Barrier, Mana Shield, and a ward).
-- The client gives AddOns only the combined absorb, so the crescent shows the
-- total, refilled as each shield lands (author-approved). Under it, a row of
-- icons shows which shields are up: Blizzard's AuraContainer draws them and
-- removes each the moment its buff goes, also in combat, when AddOn code
-- cannot read buffs. The engine's shown state is secret to AddOn code (found
-- in client), so each shield has a fixed spot in the row. The row also shows
-- a shield the absorb total leaves out: Mana Shield, whose buff carries no
-- absorb points on Forever.
--
-- Several AddOns may ship this file. Each copy registers in the shared
-- ShieldForeverRegistry as its file loads, before any PLAYER_LOGIN. A copy
-- takes part only once its AddOn initializes it (an AddOn may stay off, as
-- MTF does on a Warlock), so login order never decides: among the copies
-- taking part, the newest version draws the ring, the first registered on a
-- tie. A copy that was drawing stands down when a newer one joins, and every
-- other copy says which AddOn shows it. Version 1 copies elect among every
-- registered copy, so a version 1 copy stands down for any newer one.

local VERSION = 20
local REGISTRY_NAME = "ShieldForeverRegistry"

local ARC_TEXTURE = "Interface\\AddOns\\" .. addonName .. "\\Textures\\ShieldArc"
-- The thinner crescent nested inside it, for shields that drain with time.
local INNER_ARC_TEXTURE = ARC_TEXTURE .. "Inner"
-- The innermost crescent, for bubbles.
local INNERMOST_ARC_TEXTURE = ARC_TEXTURE .. "Innermost"
-- Each crescent's mirror image, curving like "(", for the left side. A file
-- of its own: a StatusBar sets its texture's coordinates itself as it fills,
-- so coordinates of ours would not hold.
local LEFT_SUFFIX = "Left"
local ARC_SIZE = 160
-- Each crescent's height as a fraction of the square (span in
-- scripts/build_arc.py). Its texture is stretched to fill that height, so a
-- bar's value runs from the crescent's foot to its tip and the bar empties
-- when the value reaches 0 (across the whole square, a timed bar emptied a
-- segment or more before its buff ended).
local OUTER_SPAN = 118 / 128
local INNER_SPAN = 94 / 128
local INNERMOST_SPAN = 70 / 128
-- Right of and below your character (v17; Dyre, 2026-12-08, his own place on
-- his Priest: "make these the defaults for new players"). DSU's Core.lua
-- keeps the old place (20, -20) for a save made before it.
local DEFAULT_POINT = {"CENTER", "CENTER", 129, -196}
-- Where the crescents are (settings.side): the right, the left, or both.
local SIDES = {"right", "left", "both"}
local DEFAULT_SIDE = "right"
-- On both sides, how far each side's square is from the middle, in the
-- screen's units at any size: each keeps its center, as alone, so the two
-- never close in. The two default places at once.
local PAIR_OFFSET = DEFAULT_POINT[3]
-- In Dyre's Toolkit's arc ring (Toolkit 2.30.0; Dyre, 2026-12-17: DSU's
-- shields in their own lane), the crescents' ring center is the ring's center,
-- your character: RING_CENTER_X texels from the square's left edge, so each
-- half's square sits this far from the lane's center, out to its side. How far
-- the crescents reach from there, level with the center (innermost's inside,
-- outer's outside, in texels of 128). That is 7.5 units past the lane's own
-- numbers in the toolkit (89 to 140), on purpose (1.12.0; Dyre, 2026-12-29:
-- "tighten the gap between the proc arc and the shield arc"): the proc arcs'
-- art leaves more room than its lane says. The crescents curve less than the
-- ring does (scripts/build_arc.py), so their own centers lie further out.
local ARC_TEXELS = 128
local RING_CENTER_X = 2
local LANE_OFFSET = ARC_SIZE * (0.5 - RING_CENTER_X / ARC_TEXELS)
local LANE_INNER_TEXELS = 77
local LANE_OUTER_TEXELS = 118
-- Scale changes smaller than this are none (the client returns floats).
local SCALE_EPSILON = 0.01
-- Classic Era and Anniversary (AuraEngine "lua": no engine, nothing secret):
-- the client's absorb total stays 0 there and the shield buffs' points are
-- empty (found in client, Era 1.15.9, Fire Ward), so the amount comes from
-- elsewhere. "auto": the client's total when above 0, else the buffs' points
-- (AuraData.points[1]) when they carry one, else the log, else the crescent
-- drains with the time left and shows no number. The log: each shield's
-- base absorb from BASE_ABSORB by its rank (from the cast, or the buff's
-- spell ID for one another player put on you), less what
-- COMBAT_LOG_EVENT_UNFILTERED's SPELL_ABSORBED says it took (registered only
-- there: Forever refuses that event). "log", "points", and "time" force one.
-- Forever never reads this.
local CLASSIC_AMOUNT = "auto"
-- Each rank's base absorb, without spell power, for "log" (Classic values;
-- to be checked in client). By spell ID, in SHIELDS' rank order.
local BASE_ABSORB = {
    [11426] = 438, [13031] = 549, [13032] = 678, [13033] = 818,
    [543] = 165, [8457] = 290, [8458] = 470, [10223] = 675, [10225] = 875,
    [6143] = 165, [8461] = 290, [8462] = 470, [10177] = 675, [28609] = 875,
    [17] = 44, [592] = 88, [600] = 158, [3747] = 234, [6065] = 301, [6066] = 381, [10898] = 484,
    [10899] = 605, [10900] = 763, [10901] = 942,
    [6229] = 290, [11739] = 470, [11740] = 675, [28610] = 875,
    [7812] = 305, [19438] = 510, [19440] = 770, [19441] = 1095, [19442] = 1470, [19443] = 1905,
}
-- Where the number goes: under the crescent's foot, in texture fractions
-- (on the left, the same distance from the other edge; on both sides, in the
-- middle between the two feet).
local TEXT_X = 0.8
local TEXT_Y = 0.02
local BACKGROUND_ALPHA = 0.35
-- The smallest absorb the ring shows while Seal of Fury is up: the player's
-- Seal of Fury minimum (furyMinimum, 25 points by default), or this share of
-- your health when the client lets AddOn code read it, whichever is larger.
local MIN_ABSORB_SHARE = 0.05
-- The minimum holds only while Seal of Fury is up (Dyre, 2026-12-04: gate on
-- the seal that makes the tiny absorbs, not on the class). Every rank, matched
-- by name: Dyre's Buff Reminders' list (Forever's IDs from ForeverAuras).
local SEAL_OF_FURY = {20163, 20419, 20421, 20422, 20423, 1311649, 1311656}
-- How far below the frame the gate reaches, so the number under it shows.
-- The number's gate and clip, in the number's own units: room for the widest
-- abbreviated absorb.
local TEXT_BOX_WIDTH = 120
local TEXT_BOX_HEIGHT = 24
local GATE_TEXTURE = "Interface\\Buttons\\WHITE8X8"
-- Seconds after your shield cast during which an absorb change is that shield
-- landing, so its total is the shield's size.
local CAPTURE_SECONDS = 0.5
-- While unlocked the outer crescent shows full, with a sample number, so its
-- shape and place are plain (a part-filled sample looked broken) and Text
-- size shows. No "drag me" (Dyre, 2026-11-28): the outline's tooltip says how.
local SAMPLE_FILL = 1
local SAMPLE_AMOUNT = 1234
-- Seconds past a shield's end before the ring hides, for timing slack.
local END_SLACK = 0.2
-- How long an absorb MTF cannot name shows after it changes: the longest
-- Classic shield another player puts on you, Power Word: Shield, lasts 30 s.
local OTHER_SECONDS = 30
-- An absorb change this soon after a known shield ended is that shield going.
local ENDING_GRACE = 2
local OTHER_COLOR = {1, 0.85, 0.45}
-- The break sound comes from Dyre's Sounds (author-approved: one copy of the
-- sound files for all of Dyre's AddOns, listed as OptionalDeps), as an aura
-- sound: a file (Dyre's Picks) or a game file ID. The client plays no game
-- sound by path (found in client: RaidWarning.ogg stayed silent).
local SOUNDS_CONTRACT = 1
local SOUNDS_FUNCTIONS = {"Resolve", "AuraSound", "Play", "Choices", "SetupMenu"}
local DEFAULT_BREAK_SOUND = "fadingslow"
local SOUNDS_MISSING = "Install Dyre's Sounds to hear the sound when a shield ends. Get it from CurseForge."
-- At most one break sound per this many seconds (the API allows 0 to 5).
local BREAK_THROTTLE = 1
-- Seconds /mtf debug_shield shows the absorb total on screen.
local PROBE_SECONDS = 8
-- The icon row under the number.
local ICON_SIZE = 18
local ICON_GAP = 3
local ICON_Y = -16
local AURA_FILTER = "HELPFUL"
-- Lockout debuffs: while one is on a unit, the spell that put it there
-- cannot go on that unit again. A player's request for Weakened Soul (Dyre,
-- 2026-12-05: in DSU, beside the shield), then "Add both now": Forbearance,
-- and the timer on your target. Weakened Soul (Power Word: Shield) 6788,
-- 15 s; Forbearance (Divine Shield, Divine Protection, Blessing of
-- Protection, Templar's Bulwark) 25771, 1 min; both debuffs, on Wowhead
-- Forever as in Classic.
-- Each is found by name (`spell` gives the name and the icon). `casts` names
-- the SHIELDS entries whose ranks make the lockout yours: a character who
-- knows one gets its timers (no class gate), and a cast of one starts a timer
-- on the person it went to. `seconds` is the base length; talents change it
-- (Sacred Duty 2/2 takes 10 s off Forbearance, Dyre's tooltip, 2026-12-05),
-- so a cast's timer uses the length last read from a debuff of yours.
local LOCKOUTS = {
    {key = "weakenedsoul", spell = 6788, seconds = 15, casts = {"powerwordshield"}},
    {key = "forbearance", spell = 25771, seconds = 60,
        casts = {"divineshield", "divineprotection", "blessingofprotection", "templarsbulwark"}},
}
local LOCKOUT_FILTER = "HARMFUL"
-- Version 16 (Dyre, 2026-12-05): the timers are a frame of their own that DSU
-- draws, a widget the host can move and size, not engine slots in the icon
-- row. In client the engine slot never drew (slot made, ID matched, debuff
-- up 36 s, nothing shown), and an icon that small was too small to see. The
-- top line: a large icon with a sweep and the seconds, for your friendly
-- target when it has a lockout, else for you. Under it, up to LOCKOUT_ROWS
-- rows, one per other person with a lockout of yours, shortest first.
local LOCKOUT_ICON = 44
local LOCKOUT_ROW_ICON = 20
local LOCKOUT_ROWS = 5
local LOCKOUT_GAP = 4
local LOCKOUT_WIDTH = 170
local LOCKOUT_HEIGHT = LOCKOUT_ICON + LOCKOUT_ROWS * (LOCKOUT_ROW_ICON + LOCKOUT_GAP)
-- Right of your character, on the screen's center line (v17, Dyre's place;
-- DSU's Core.lua keeps the old place, -200, -20, for an older save).
local LOCKOUT_PLACE = {point = "CENTER", relativePoint = "CENTER", x = 245, y = 0}
local LOCKOUT_SELF = "You"
local LOCKOUT_BIG_FONT = "GameFontNormalHuge"
local LOCKOUT_LABEL_FONT = "GameFontHighlight"
local LOCKOUT_ROW_FONT = "GameFontHighlightSmall"
-- The unlocked sample: a still countdown on the top line and on two rows.
local LOCKOUT_SAMPLE_TEXT = "15"
local LOCKOUT_SAMPLE_ROWS = {{name = "Party member", text = "9"}, {name = "Raid member", text = "4"}}
-- A cast's end this close to one read from the debuff is that same debuff.
local CAST_SLACK = 1
-- Casts sent and not yet done; more than this and the list starts again.
local MAX_PENDING = 8
local MAX_PARTY, MAX_RAID = 4, 40
local CONTAINER_TEMPLATE = "CustomAuraContainerTemplate"

-- timed marks a shield with no absorb amount (Mana Shield: no points on its
-- buff, not in the absorb total on Forever): it gets the inner crescent,
-- draining with its time left (author-approved), instead of the absorb total.
-- innermost puts a timed shield in the innermost crescent instead (bubbles).
-- Known shields by name, so every rank counts: Classic IDs (confirmed on
-- Forever for Mana Shield, Fire Ward, and Power Word: Shield), colors,
-- lengths, and each one's spot in the icon row. class marks a shield only
-- that class casts on itself; the others can come from anyone. Each
-- player's row holds their own class's shields first, then the shared ones,
-- one spot each. ranks lists every Classic rank for the break sound, which
-- needs exact IDs. Any other absorb (a protection potion, a trinket, or one
-- Forever adds) fills the crescent in the other-shield color without an
-- icon. Bubble IDs are Classic's; check them on Forever with debug_shield.
local SHIELDS = {
    {key = "icebarrier", class = "MAGE", spell = 11426, color = {0.45, 0.78, 1}, seconds = 60,
        ranks = {11426, 13031, 13032, 13033}},
    {key = "manashield", class = "MAGE", timed = true, spell = 1463, color = {0.68, 0.45, 1}, seconds = 60,
        ranks = {1463, 8494, 8495, 10191, 10192, 10193}},
    {key = "fireward", class = "MAGE", spell = 543, color = {1, 0.5, 0.15}, seconds = 30,
        ranks = {543, 8457, 8458, 10223, 10225}},
    {key = "frostward", class = "MAGE", spell = 6143, color = {0.6, 0.92, 1}, seconds = 30,
        ranks = {6143, 8461, 8462, 10177, 28609}},
    -- A bubble in pale ice (Dyre, 2026-11-28). 11958 is Forever's ID (Dyre's
    -- Buff Reminders' Ice Block chime and Good-to-Go's Camelot list use it).
    {key = "iceblock", class = "MAGE", timed = true, innermost = true, spell = 11958,
        color = {0.8, 0.97, 1}, seconds = 10, ranks = {11958}},
    {key = "powerwordshield", spell = 17, color = {1, 1, 0.85}, seconds = 30,
        ranks = {17, 592, 600, 3747, 6065, 6066, 10898, 10899, 10900, 10901}},
    {key = "shadowward", class = "WARLOCK", spell = 6229, color = {0.55, 0.3, 0.85}, seconds = 30,
        ranks = {6229, 11739, 11740, 28610}},
    {key = "sacrifice", class = "WARLOCK", spell = 7812, color = {0.75, 0.4, 0.95}, seconds = 30,
        ranks = {7812, 19438, 19440, 19441, 19442, 19443}},
    {key = "divineshield", class = "PALADIN", timed = true, innermost = true, spell = 642,
        color = {1, 0.85, 0.3}, seconds = 12, ranks = {642, 1020}},
    {key = "divineprotection", class = "PALADIN", timed = true, innermost = true, spell = 498,
        color = {1, 0.85, 0.3}, seconds = 8, ranks = {498, 5573}},
    -- Templar's Bulwark (Forever 1.60.1, a Protection talent, 1311015; Wowhead
    -- Forever): an absorb of your maximum health for 8 s, in steel, apart
    -- from the bubbles' gold. One rank. The ring reads the absorb total and
    -- finds the buff by name; the icon row matches 1311015 only (check it with
    -- /dsu debug_shield).
    {key = "templarsbulwark", class = "PALADIN", spell = 1311015, color = {0.72, 0.78, 0.92}, seconds = 8,
        ranks = {1311015}},
    {key = "blessingofprotection", timed = true, innermost = true, spell = 1022,
        color = {1, 0.85, 0.3}, seconds = 10, ranks = {1022, 5599, 10278}},
}

local ShieldDisplay = {}
ns.ShieldDisplay = ShieldDisplay

local registry = _G[REGISTRY_NAME]
if type(registry) ~= "table" then
    registry = {copies = {}}
    _G[REGISTRY_NAME] = registry
end
-- protocol 2: the copy takes part once eligible, and start/stop let the
-- copy that wins the election draw, or stand down for a newer one.
local copy = {version = VERSION, addon = addonName, protocol = 2, eligible = false, active = false}
registry.copies[#registry.copies + 1] = copy

local host
local shield = {names = {}, furyNames = {}, fury = false, lockouts = {}, ends = {}, logged = {}, latest = nil, otherEnds = nil,
    lastEnd = 0, soundIDs = {}, deferred = false,
    -- The lockout timers, by person and lockout ("Name:forbearance"): who,
    -- the name shown, the lockout, its end, and its length. Casts sent and
    -- not yet done: their target by cast GUID, and by spell ID.
    timers = {}, pending = {}, pendingCount = 0, pendingBySpell = {}}
local frame
-- Whether each lockout is yours, and its length as read from your own
-- debuff this session (nil until read: then the table's seconds).
for _, lockout in ipairs(LOCKOUTS) do
    shield.lockouts[lockout.key] = {known = false}
end
-- A cast whose target the client kept secret: it starts no timer.
local UNKNOWN_TARGET = {}

-- The copy that draws the ring: among the copies taking part, the newest
-- version, the first registered on a tie.
local function Owner()
    local owner
    for _, entry in ipairs(registry.copies) do
        if entry.eligible and (not owner or entry.version > owner.version) then
            owner = entry
        end
    end
    return owner
end

function ShieldDisplay.IsOwner()
    return Owner() == copy
end

function ShieldDisplay.OwnerAddOn()
    local owner = Owner()
    return owner and owner.addon
end

-- An AddOn's title for players (its TOC Title), else its folder name.
local function AddOnTitle(addon)
    local title
    if type(addon) == "string" and type(C_AddOns) == "table" and type(C_AddOns.GetAddOnMetadata) == "function" then
        title = C_AddOns.GetAddOnMetadata(addon, "Title")
    end
    if type(title) ~= "string" or title == "" then
        return tostring(addon)
    end
    return title
end

-- The chat line and tooltip note when another AddOn draws the ring.
function ShieldDisplay.ShownByText(addon)
    return AddOnTitle(addon) .. " shows the shield display right now, so change it there."
end

function ShieldDisplay.OwnerTitle()
    return AddOnTitle(ShieldDisplay.OwnerAddOn())
end

-- The display's size in percent of its default.
ShieldDisplay.SCALE_MIN = 50
ShieldDisplay.SCALE_MAX = 150
ShieldDisplay.SCALE_STEP = 5
ShieldDisplay.DEFAULT_SCALE = 100
-- The Seal of Fury minimum's points (Dyre, 2026-12-18: "give him the slider
-- option to adjust the 25-point bottom threshold"; a player's seal shield
-- flickered). 5 to 200 in steps of 5, 25 by default.
ShieldDisplay.FURY_MINIMUM_MIN = 5
ShieldDisplay.FURY_MINIMUM_MAX = 200
ShieldDisplay.FURY_MINIMUM_STEP = 5
ShieldDisplay.DEFAULT_FURY_MINIMUM = 25

function ShieldDisplay.SanitizeFuryMinimum(value)
    if type(value) ~= "number" or value ~= value then
        return ShieldDisplay.DEFAULT_FURY_MINIMUM
    end
    local step = ShieldDisplay.FURY_MINIMUM_STEP
    local stepped = math.floor(value / step + 0.5) * step
    return math.max(ShieldDisplay.FURY_MINIMUM_MIN, math.min(ShieldDisplay.FURY_MINIMUM_MAX, stepped))
end
-- The ring's size at 100% and its default place, for a host that makes it a
-- widget (layout.adopt).
ShieldDisplay.SIZE = ARC_SIZE
ShieldDisplay.SIDES = SIDES
ShieldDisplay.DEFAULT_SIDE = DEFAULT_SIDE
ShieldDisplay.PAIR_OFFSET = PAIR_OFFSET
ShieldDisplay.LANE_OFFSET = LANE_OFFSET
-- The crescents' reach from your character in the arc ring, in the ring's
-- units at 100% (the toolkit's shields lane).
ShieldDisplay.LANE_INNER = LANE_INNER_TEXELS * ARC_SIZE / ARC_TEXELS
ShieldDisplay.LANE_OUTER = LANE_OUTER_TEXELS * ARC_SIZE / ARC_TEXELS
-- The ring's width in its own units: wider with a side on each end.
function ShieldDisplay.FrameWidth(settings)
    if settings.side ~= "both" then
        return ARC_SIZE
    end
    return ARC_SIZE + 2 * PAIR_OFFSET / (settings.scale / 100)
end
ShieldDisplay.DEFAULT_PLACE = {point = DEFAULT_POINT[1], relativePoint = DEFAULT_POINT[2], x = DEFAULT_POINT[3],
    y = DEFAULT_POINT[4]}
-- The break sound a player starts with, a Dyre's Sounds key.
ShieldDisplay.DEFAULT_BREAK_SOUND = DEFAULT_BREAK_SOUND
-- The lockout timers' size at 100% and their default place, for a host that
-- makes them a widget (layout.adoptLockouts).
ShieldDisplay.LOCKOUT_WIDTH = LOCKOUT_WIDTH
ShieldDisplay.LOCKOUT_HEIGHT = LOCKOUT_HEIGHT
ShieldDisplay.LOCKOUT_PLACE = {point = LOCKOUT_PLACE.point, relativePoint = LOCKOUT_PLACE.relativePoint,
    x = LOCKOUT_PLACE.x, y = LOCKOUT_PLACE.y}

function ShieldDisplay.SanitizeScale(value)
    if type(value) ~= "number" or value ~= math.floor(value) then
        return ShieldDisplay.DEFAULT_SCALE
    end
    local stepped = math.floor(value / ShieldDisplay.SCALE_STEP + 0.5) * ShieldDisplay.SCALE_STEP
    return math.max(ShieldDisplay.SCALE_MIN, math.min(ShieldDisplay.SCALE_MAX, stepped))
end

-- Dyre's Sounds with the contract and functions the display uses, else nil.
local function SoundLibrary()
    local library = rawget(_G, "DyresSounds")
    if type(library) ~= "table" or type(library.RequireContract) ~= "function" then
        return nil
    end
    library = library.RequireContract(SOUNDS_CONTRACT)
    if type(library) ~= "table" then
        return nil
    end
    for _, name in ipairs(SOUNDS_FUNCTIONS) do
        if type(library[name]) ~= "function" then
            return nil
        end
    end
    return library
end

-- A saved sound in the library's spelling when it can be an aura sound (the
-- library maps the keys v6 and v7 saved), else the default. Without the
-- library a saved key is kept, so a missing library never resets a choice.
function ShieldDisplay.SanitizeBreakSound(key)
    if type(key) ~= "string" then
        return DEFAULT_BREAK_SOUND
    end
    local library = SoundLibrary()
    if not library then
        return key
    end
    local resolved = library.Resolve(key)
    return resolved and library.AuraSound(resolved) and resolved or DEFAULT_BREAK_SOUND
end

-- The settings dropdown's plain list (Dyre's Sounds' aura sounds), empty
-- without the library.
function ShieldDisplay.SoundChoices()
    local library = SoundLibrary()
    return library and library.Choices("aura")() or {}
end

-- Gives a settings dropdown Dyre's Sounds' nested menu, when it is installed.
function ShieldDisplay.SetupSoundMenu(initializer)
    local library = SoundLibrary()
    if library then
        library.SetupMenu(initializer, "aura")
    end
end

-- Settings with defaults, repaired so a damaged or older table cannot break it.
-- Locked by default: unlocked, the ring takes the mouse to be dragged.
-- A saved place as a new table, or nil when it is damaged.
local function SanitizePosition(position)
    if type(position) ~= "table" or type(position.point) ~= "string" or type(position.relativePoint) ~= "string"
        or type(position.x) ~= "number" or type(position.y) ~= "number" then
        return nil
    end
    return {point = position.point, relativePoint = position.relativePoint, x = position.x, y = position.y}
end

-- mirror and otherPlace: a test build's switch (never released), read once as
-- the left side and the other side's place.
local function SanitizeSide(settings)
    for _, side in ipairs(SIDES) do
        if settings.side == side then
            return side
        end
    end
    return settings.mirror == true and "left" or DEFAULT_SIDE
end

local function SanitizePlaces(settings)
    local saved = settings.places
    if type(saved) ~= "table" then
        saved = {[settings.mirror == true and "right" or "left"] = settings.otherPlace}
    end
    local places = {}
    for _, side in ipairs(SIDES) do
        local place = saved[side]
        if type(place) == "table" and type(place.x) == "number" and type(place.y) == "number" then
            places[side] = {x = place.x, y = place.y}
        end
    end
    return next(places) and places or nil
end

function ShieldDisplay.Sanitize(settings)
    settings = type(settings) == "table" and settings or {}
    return {
        enabled = settings.enabled ~= false,
        locked = settings.locked ~= false,
        position = SanitizePosition(settings.position),
        number = settings.number ~= false,
        icons = settings.icons ~= false,
        -- The host moves the ring when the side changes, and keeps the places
        -- of the sides not shown (places: the ring's center from the
        -- screen's, in UIParent units, by side).
        side = SanitizeSide(settings),
        places = SanitizePlaces(settings),
        lockout = settings.lockout ~= false,
        lockoutTarget = settings.lockoutTarget ~= false,
        lockoutGroup = settings.lockoutGroup ~= false,
        -- The lockout timers' own place and size (a host widget's store keys).
        lockoutPosition = SanitizePosition(settings.lockoutPosition),
        lockoutScale = ShieldDisplay.SanitizeScale(settings.lockoutScale),
        breakSound = settings.breakSound == true,
        furyMinimum = ShieldDisplay.SanitizeFuryMinimum(settings.furyMinimum),
        breakSoundKey = ShieldDisplay.SanitizeBreakSound(settings.breakSoundKey),
        scale = ShieldDisplay.SanitizeScale(settings.scale),
        textScale = ShieldDisplay.SanitizeScale(settings.textScale),
        iconScale = ShieldDisplay.SanitizeScale(settings.iconScale),
    }
end

local function Config()
    return host.settings()
end

local function IsSecret(value)
    return type(issecretvalue) == "function" and issecretvalue(value) == true
end

local function Describe(value)
    return IsSecret(value) and "secret" or tostring(value)
end

-- While one of these AddOn restrictions is active, out of combat too (a
-- battleground match, a boss encounter, a keystone), aura reads return nothing
-- for buffs that are up (found in client by Dyre's Buff Reminders 1.13.2 in an
-- encounter; PvPMatch inferred from a player's report that the ring was missing
-- in battlegrounds). Map is not one: aura reads worked in Deadmines with it.
local AURA_RESTRICTIONS = {"Encounter", "ChallengeMode", "PvPMatch"}

local function RestrictionActive(name)
    if type(C_RestrictedActions) ~= "table" or type(C_RestrictedActions.IsAddOnRestrictionActive) ~= "function"
        or type(Enum) ~= "table" or type(Enum.AddOnRestrictionType) ~= "table" then
        return false
    end
    local kind = Enum.AddOnRestrictionType[name]
    return kind ~= nil and C_RestrictedActions.IsAddOnRestrictionActive(kind) == true
end

-- The first restriction active that hides auras, or nil.
local function AuraRestriction()
    for _, name in ipairs(AURA_RESTRICTIONS) do
        if RestrictionActive(name) then
            return name
        end
    end
end

local function HasAbsorbAPI()
    return type(UnitGetTotalAbsorbs) == "function" and type(UnitHealthMax) == "function"
end

-- Your health may be secret (SecretWhenUnitHealthMaxRestricted); then only
-- the player's minimum counts.
local function MinimumAbsorb()
    local points = ShieldDisplay.SanitizeFuryMinimum(Config().furyMinimum)
    local maxHealth = UnitHealthMax("player")
    if IsSecret(maxHealth) or type(maxHealth) ~= "number" then
        return points
    end
    return math.max(points, math.floor(maxHealth * MIN_ABSORB_SHARE))
end

-- Classic: plain aura reads, and an absorb total that stays 0.
local function PlainClient()
    return type(ns.AuraEngineKind) == "function" and ns.AuraEngineKind() == "lua"
end

-- Buffs cannot be read: in combat, or under an aura restriction (Classic has neither).
local function AurasHidden()
    return not PlainClient() and (InCombatLockdown() or AuraRestriction() ~= nil)
end

local function ShieldAura(entry)
    if type(C_UnitAuras) ~= "table" or type(C_UnitAuras.GetAuraDataBySpellName) ~= "function" then
        return nil
    end
    local name = C_Spell.GetSpellName(entry.spell)
    local aura = name and C_UnitAuras.GetAuraDataBySpellName("player", name, "HELPFUL")
    return type(aura) == "table" and aura or nil
end

-- The absorb shields' buff points, summed; nil when none carries a number.
local function AuraPoints()
    local total, found = 0, false
    for _, entry in ipairs(SHIELDS) do
        if not entry.timed then
            local aura = ShieldAura(entry)
            local points = aura and type(aura.points) == "table" and aura.points[1]
            if type(points) == "number" and points > 0 then
                total, found = total + points, true
            end
        end
    end
    return found and total or nil
end

-- "log": what is left of each cast's base absorb.
local function LoggedAmount()
    local total, found = 0, false
    for key, left in pairs(shield.logged) do
        if shield.ends[key] and shield.ends[key] > GetTime() then
            total, found = total + math.max(0, left), true
        end
    end
    return found and total or nil
end

-- The amount on Classic, or nil to drain by time.
local function ClassicAmount(absorb)
    if CLASSIC_AMOUNT == "time" then
        return nil
    end
    if CLASSIC_AMOUNT == "log" then
        return LoggedAmount()
    end
    if CLASSIC_AMOUNT == "points" then
        return AuraPoints()
    end
    if type(absorb) == "number" and absorb > 0 then
        return absorb
    end
    return AuraPoints() or LoggedAmount()
end

-- The latest absorb shield still up, and when it ends.
local function LatestAbsorbShield()
    local now, best = GetTime(), nil
    for _, entry in ipairs(SHIELDS) do
        local ends = shield.ends[entry.key]
        if not entry.timed and ends and ends > now and (not best or entry.key == shield.latest) then
            best = entry
        end
    end
    return best, best and shield.ends[best.key]
end

-- The same call on both halves' region of that name (the hidden half's too,
-- so it is right the moment it shows). Values pass through unread.
local function Halves(name, method, ...)
    for _, half in ipairs(frame.halves) do
        local region = half[name]
        region[method](region, ...)
    end
end

-- Classic without an amount: the crescent full, draining with the shield's
-- time left (the client's timer bar, no OnUpdate), and no number.
local function FillByTime()
    local entry, ends = LatestAbsorbShield()
    frame.visible:SetAlpha(1)
    frame.gate:SetMinMaxValues(0, 1)
    frame.gate:SetValue(1)
    frame.textGate:SetMinMaxValues(0, 1)
    frame.textGate:SetValue(0)
    frame.text:SetText("")
    Halves("bar", "Hide")
    Halves("timeBar", "Show")
    if not entry then
        -- Only an inner crescent's shield is up: nothing to fill.
        frame.visible:SetAlpha(0)
        frame.timeKey = nil
        return
    end
    local key = entry.key .. ":" .. ends
    if frame.timeKey == key then
        return
    end
    frame.timeKey = key
    local direction = type(Enum) == "table" and Enum.StatusBarTimerDirection
        and Enum.StatusBarTimerDirection.RemainingTime
    if type(frame.halves[1].timeBar.SetTimerDuration) == "function" and direction and type(C_DurationUtil) == "table"
            and type(C_DurationUtil.CreateDuration) == "function" then
        local duration = C_DurationUtil.CreateDuration()
        duration:SetTimeFromEnd(ends, entry.seconds)
        local immediate = Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.Immediate or 0
        Halves("timeBar", "SetTimerDuration", duration, immediate, direction)
    else
        Halves("timeBar", "SetMinMaxValues", 0, entry.seconds)
        Halves("timeBar", "SetValue", math.max(0, ends - GetTime()))
    end
end

-- The client hands both values over as they are, secret or not.
local function UpdateFill()
    if not frame then
        return
    end
    if not Config().locked then
        frame.visible:SetAlpha(1)
        frame.gate:SetMinMaxValues(0, 1)
        frame.gate:SetValue(1)
        frame.textGate:SetMinMaxValues(0, 1)
        frame.textGate:SetValue(1)
        Halves("timeBar", "Hide")
        frame.timeKey = nil
        Halves("bar", "Show")
        Halves("bar", "SetMinMaxValues", 0, 1)
        Halves("bar", "SetValue", SAMPLE_FILL)
        frame.text:SetText(Config().number and SAMPLE_AMOUNT or "")
        return
    end
    local absorb = UnitGetTotalAbsorbs("player")
    if PlainClient() and not IsSecret(absorb) then
        local amount = ClassicAmount(absorb)
        if not amount then
            FillByTime()
            return
        end
        absorb = amount
        -- Its size: the most seen since the shield landed.
        shield.size = math.max(shield.size or 0, amount)
    end
    Halves("timeBar", "Hide")
    frame.timeKey = nil
    Halves("bar", "Show")
    frame.visible:SetAlpha(absorb)
    -- Without Seal of Fury any point left fills the gate.
    local minimum = shield.fury and MinimumAbsorb() or 1
    frame.gate:SetMinMaxValues(minimum - 1, minimum)
    frame.gate:SetValue(absorb)
    frame.textGate:SetMinMaxValues(minimum - 1, minimum)
    frame.textGate:SetValue(absorb)
    -- Against the shield's size when it landed; your health until one is known.
    Halves("bar", "SetMinMaxValues", 0, shield.size or UnitHealthMax("player"))
    Halves("bar", "SetValue", absorb)
    if Config().number then
        frame.text:SetText(type(AbbreviateNumbers) == "function" and AbbreviateNumbers(absorb) or absorb)
    else
        frame.text:SetText("")
    end
end

-- The color to show: the latest known shield still up, else any known shield
-- up, else an absorb MTF cannot name; nil when nothing is up.
-- Whether any shield is up, and the outer crescent's color: the latest
-- absorb shield still up, else any absorb shield up, else an absorb MTF cannot
-- name. A timed shield (Mana Shield) keeps the display up but never colors
-- the outer crescent; it has the inner one (in client, a Mana Shield cast
-- after a ward turned both purple).
local function ActiveShields()
    local now = GetTime()
    local anyUp, absorb = false, nil
    for _, entry in ipairs(SHIELDS) do
        local ends = shield.ends[entry.key]
        if ends and ends > now then
            anyUp = true
            if not entry.timed and (not absorb or entry.key == shield.latest) then
                absorb = entry
            end
        end
    end
    if absorb then
        return true, absorb.color
    end
    if shield.otherEnds and shield.otherEnds > now then
        return true, OTHER_COLOR
    end
    return anyUp, nil
end

-- Whether you know a spell that puts this lockout on, any rank. Checked
-- again when your spells change.
local function KnowsLockout(lockout)
    local known = type(IsPlayerSpell) == "function" and IsPlayerSpell
        or type(IsSpellKnown) == "function" and IsSpellKnown
    if not known then
        return false
    end
    for _, entry in ipairs(SHIELDS) do
        for _, key in ipairs(lockout.casts) do
            if entry.key == key then
                for _, spellID in ipairs(entry.ranks) do
                    if known(spellID) then
                        return true
                    end
                end
            end
        end
    end
    return false
end

-- Whether any lockout is yours, for the settings rows.
function ShieldDisplay.KnowsLockout()
    for _, lockout in ipairs(LOCKOUTS) do
        if KnowsLockout(lockout) then
            return true
        end
    end
    return false
end

local function AnyLockoutKnown()
    for _, state in pairs(shield.lockouts) do
        if state.known then
            return true
        end
    end
    return false
end

-- A friendly target you can help. A secret answer counts as no, so a hostile
-- target never shows a timer.
local function TargetFriendly()
    if type(UnitExists) ~= "function" or type(UnitCanAssist) ~= "function" then
        return false
    end
    local exists = UnitExists("target")
    if IsSecret(exists) or not exists then
        return false
    end
    local assist = UnitCanAssist("player", "target")
    return not IsSecret(assist) and assist == true
end

-- A unit's name as the timers keep it: "Name-Realm" for another realm, else
-- "Name", and the short name to show. Nil when the client gives no name or a
-- secret one.
local function UnitKey(unit)
    if type(UnitName) ~= "function" then
        return nil
    end
    local name, realm = UnitName(unit)
    if IsSecret(name) or IsSecret(realm) or type(name) ~= "string" or name == "" then
        return nil
    end
    if type(realm) == "string" and realm ~= "" then
        return name .. "-" .. realm, name
    end
    return name, name
end

-- Version 17 (Dyre, 2026-12-08: his own Priest showed as a group row, "you
-- shouldn't be in the 'others' list"). On Forever UnitName's second value is
-- the character's surname, not a realm (Dyre's Toolkit, "Profiles"), so a
-- unit's key is "First-Last", while UNIT_SPELLCAST_SENT names the same
-- character "First Last" (the probe below). Names are compared with spaces
-- and hyphens taken out, and the rules for you are those of Warlock Tools
-- Forever's whisper check: "First", "First Last", or "First-Last", the first
-- name UnitName("player")'s; a last name must match UnitName's or
-- UnitFullName's second value, unless neither gives one. Callers pass only
-- readable strings: secret names are never compared.
local function Squash(text)
    return (text:gsub("[%s%-]", ""))
end

local function SplitName(name)
    return name:match("^([^%s%-]+)[%s%-]*(.*)$")
end

local function IsSelfName(name)
    if type(name) ~= "string" then
        return false
    end
    local first, rest = SplitName(name)
    if not first then
        return false
    end
    local mine, surnames, lastName = nil, {}, false
    for index, read in ipairs({UnitName, UnitFullName}) do
        if type(read) == "function" then
            local own, second = read("player")
            if not IsSecret(own) and type(own) == "string" and own ~= "" then
                mine = mine or own
                if not IsSecret(second) and type(second) == "string" and second ~= "" then
                    surnames[#surnames + 1] = Squash(second)
                    -- Only on Forever does UnitName("player") give a second
                    -- value: your last name.
                    lastName = lastName or index == 1
                end
            end
        end
    end
    if first ~= mine then
        return false
    end
    -- A first name alone is you only where names have no last name (Classic
    -- Era). On Forever another character can share it (Dyre, 2026-12-09:
    -- "Every character has 2 names"), so CastTarget matches it to one group
    -- member or your target instead.
    if rest == "" then
        return not lastName
    end
    if #surnames == 0 then
        return true
    end
    local squashed = Squash(rest)
    for _, surname in ipairs(surnames) do
        if squashed == surname then
            return true
        end
    end
    return false
end

-- You, then your raid or your party.
local function GroupUnits()
    local units = {"player"}
    local raid = type(IsInRaid) == "function" and IsInRaid()
    local count = type(GetNumGroupMembers) == "function" and GetNumGroupMembers() or 0
    if IsSecret(raid) or IsSecret(count) or type(count) ~= "number" then
        return units
    end
    if raid then
        for index = 1, math.min(count, MAX_RAID) do
            units[#units + 1] = "raid" .. index
        end
    elseif count > 0 then
        for index = 1, MAX_PARTY do
            units[#units + 1] = "party" .. index
        end
    end
    return units
end

-- The timers still running, shortest first; ended ones are dropped. A timer
-- kept under a name a cast gave that turns out to be you (your name was not
-- readable at the cast) joins yours, the later end kept.
local function LiveTimers()
    local now, list = GetTime(), {}
    local mine, short = UnitKey("player")
    if mine then
        -- Collected first: a table must not gain keys while pairs walks it.
        local strays = {}
        for key, timer in pairs(shield.timers) do
            if timer.named and timer.person ~= mine and IsSelfName(timer.person) then
                strays[key] = timer
            end
        end
        for key, timer in pairs(strays) do
            shield.timers[key] = nil
            do
                local ownKey = mine .. ":" .. timer.lockout.key
                local own = shield.timers[ownKey]
                if not own or own.ends < timer.ends then
                    timer.person, timer.short, timer.named = mine, short, nil
                    shield.timers[ownKey] = timer
                end
            end
        end
    end
    for key, timer in pairs(shield.timers) do
        if timer.ends > now then
            list[#list + 1] = timer
        else
            shield.timers[key] = nil
        end
    end
    table.sort(list, function(a, b)
        if a.ends ~= b.ends then
            return a.ends < b.ends
        end
        return a.person < b.person
    end)
    return list
end

-- The top line (your friendly target's timer when it has one and its switch
-- is on, else yours) and the rows (everyone else's, when their switch is on).
local function LockoutPicks(settings)
    local timers = LiveTimers()
    local mine = UnitKey("player")
    local friend = settings.lockoutTarget and TargetFriendly() and UnitKey("target")
    local top
    for _, wanted in ipairs({friend ~= mine and friend or false, mine or false}) do
        for _, timer in ipairs(timers) do
            if not top and wanted and timer.person == wanted then
                top = timer
            end
        end
    end
    local rows = {}
    if settings.lockoutGroup then
        for _, timer in ipairs(timers) do
            if timer ~= top and #rows < LOCKOUT_ROWS then
                rows[#rows + 1] = timer
            end
        end
    end
    return top, rows, mine
end

-- One timer on a line: its icon, the sweep and the client's countdown numbers
-- from its start and length (no OnUpdate of DSU's), and whose it is.
local function ShowTimer(line, timer, label)
    if not timer then
        line:Hide()
        return
    end
    line.icon:SetTexture(type(C_Spell.GetSpellTexture) == "function" and C_Spell.GetSpellTexture(timer.lockout.spell)
        or nil)
    if line.ends ~= timer.ends or line.duration ~= timer.duration then
        line.ends, line.duration = timer.ends, timer.duration
        line.cooldown:SetCooldown(timer.ends - timer.duration, timer.duration)
    end
    line.label:SetText(label)
    line:Show()
end

-- The lockout frame: shown while a timer of yours is up, or as a sample while
-- unlocked; hidden otherwise, the host's outline with it. Each line is placed
-- here, so the rows move up when there is no top line.
local function RefreshLockouts()
    local box = shield.lockFrame
    if not box then
        return
    end
    local settings = Config()
    local on = settings.enabled and settings.lockout and AnyLockoutKnown()
    local unlocked = on and not settings.locked
    local top, rows, mine = nil, {}, nil
    if on and not unlocked then
        top, rows, mine = LockoutPicks(settings)
    end
    ShowTimer(box.top, top, top and (top.person == mine and LOCKOUT_SELF or top.short))
    local y = top and -(LOCKOUT_ICON + LOCKOUT_GAP) or 0
    for index, line in ipairs(box.rows) do
        local timer = rows[index]
        line:ClearAllPoints()
        line:SetPoint("TOPLEFT", box, "TOPLEFT", 0, y - (index - 1) * (LOCKOUT_ROW_ICON + LOCKOUT_GAP))
        ShowTimer(line, timer, timer and (timer.person == mine and LOCKOUT_SELF or timer.short))
    end
    if unlocked then
        -- The icon of a lockout of yours.
        for _, lockout in ipairs(LOCKOUTS) do
            if shield.lockouts[lockout.key].known then
                local texture = type(C_Spell.GetSpellTexture) == "function" and C_Spell.GetSpellTexture(lockout.spell)
                for _, icon in ipairs(box.sampleIcons) do
                    icon:SetTexture(texture or "Interface\Icons\INV_Misc_QuestionMark")
                end
                break
            end
        end
    end
    box.sample:SetShown(unlocked)
    if not box.adopted then
        box:EnableMouse(false)
    end
    box:SetShown(unlocked or top ~= nil or #rows > 0)
end

-- A plain frame, so it can resize also in combat. A bare SetScale grows a
-- frame away from its anchor (found in client: anchored to UIParent's
-- corner, it moved right and up), so a placed ring keeps its center, saved
-- as {CENTER, BOTTOMLEFT, x, y} against UIParent, as the host's layout saves it.
local function ScaleFromCenter(scale)
    if math.abs(frame:GetScale() - scale) < SCALE_EPSILON then
        return
    end
    local x, y = frame:GetCenter()
    if frame:GetNumPoints() == 0 or not x then
        frame:SetScale(scale)
        return
    end
    local before = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
    x, y = x * before, y * before
    frame:SetScale(scale)
    local after = UIParent:GetEffectiveScale() / frame:GetEffectiveScale()
    local position = {point = "CENTER", relativePoint = "BOTTOMLEFT", x = x * after, y = y * after}
    frame:ClearAllPoints()
    frame:SetPoint(position.point, UIParent, position.relativePoint, position.x, position.y)
    Config().position = position
end

-- The half or halves shown, where each sits, and the foot the number and the
-- icon row hang from: both show once, in the middle when both sides show.
-- Plain frames of ours, so it applies in combat too. A hidden half's timed
-- slots stop in the engine and are read again as it shows (Blizzard's
-- AuraContainer, OnShow and OnHide). In the arc ring each half sits on its
-- own side of your character, whichever shows.
local function ApplySide()
    local side = Config().side
    local offset
    if frame.inLane then
        offset = LANE_OFFSET
    else
        offset = side == "both" and PAIR_OFFSET / frame:GetScale() or 0
    end
    if frame.side == side and frame.offset == offset then
        return
    end
    frame.side, frame.offset = side, offset
    local foot = 0
    for _, half in ipairs(frame.halves) do
        local shown = side == "both" or side == half.side
        half.anchor:SetShown(shown)
        half.outer:SetShown(shown)
        half.anchor:ClearAllPoints()
        half.anchor:SetPoint("CENTER", frame, "CENTER", half.sign * offset, 0)
        if side == half.side then
            foot = half.sign * (offset + ARC_SIZE * (TEXT_X - 0.5))
        end
    end
    frame.foot:ClearAllPoints()
    frame.foot:SetPoint("CENTER", frame, "BOTTOM", foot, ARC_SIZE * TEXT_Y)
end

function ShieldDisplay.Refresh()
    if not frame then
        return
    end
    local settings = Config()
    local up, color = ActiveShields()
    local shown = color or SHIELDS[1].color
    Halves("bar", "SetStatusBarColor", shown[1], shown[2], shown[3])
    Halves("timeBar", "SetStatusBarColor", shown[1], shown[2], shown[3])
    -- An adopted ring is the host's to place, size, and outline.
    if not frame.adopted then
        ScaleFromCenter(settings.scale / 100)
        frame:EnableMouse(not settings.locked)
        frame.mover:SetShown(not settings.locked)
    end
    ApplySide()
    -- The number and the icon row keep their own sizes, whatever the crescents'.
    local arcs = frame:GetScale()
    frame.textHolder:SetScale(settings.textScale / 100 / arcs)
    frame.iconHolder:SetScale(settings.iconScale / 100 / arcs)
    -- "Show shield icons" off hides the whole row, the sample's too; nothing
    -- sits under it, so no gap is left. A plain frame, changed in combat as
    -- its scale is (the engine still shows and hides the slots inside it).
    frame.iconHolder:SetShown(settings.icons)
    if frame.sampleIcons then
        Halves("sample", "SetShown", not settings.locked)
        frame.sampleIcons:SetShown(not settings.locked)
    end
    -- In combat, buffs others cast on you cannot be read (Blessing of
    -- Protection), so the display stays shown: the outer crescent's opacity
    -- is the absorb, invisible with none, and the engine shows each icon and
    -- timed crescent only while its buff is up.
    -- (Classic reads buffs in combat, so there only a shield up shows it.)
    -- The same under an aura restriction, out of combat too (a battleground).
    if settings.enabled and (up or AurasHidden() or not settings.locked) then
        UpdateFill()
        frame:Show()
    else
        frame:Hide()
    end
    RefreshLockouts()
end

local function ScheduleRefresh(seconds)
    if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
        C_Timer.After(math.max(0, seconds) + END_SLACK, ShieldDisplay.Refresh)
    end
end

local function KnownUp()
    local now = GetTime()
    for _, ends in pairs(shield.ends) do
        if ends > now then
            return true
        end
    end
    return false
end

local function EndShield(key)
    shield.logged[key] = nil
    if shield.ends[key] then
        shield.ends[key] = nil
        shield.lastEnd = GetTime()
    end
end

local function OnShieldCast(spellID)
    if IsSecret(spellID) or type(spellID) ~= "number" then
        return
    end
    local name = C_Spell.GetSpellName(spellID)
    -- Seal of Fury from its cast (readable in combat); its buff ends it out
    -- of combat (CheckBuffs). Another seal or a Judgement in combat leaves the
    -- minimum on until then: a few hidden points, never the flicker.
    if name and shield.furyNames[name] then
        shield.fury = true
        ShieldDisplay.Refresh()
        return
    end
    local entry = shield.names[name]
    if not entry then
        return
    end
    -- The buff may be read before the cast event: a later end from it stays.
    shield.ends[entry.key] = math.max(shield.ends[entry.key] or 0, GetTime() + entry.seconds)
    if not entry.timed then
        shield.latest = entry.key
    end
    shield.otherEnds = nil
    if PlainClient() then
        -- Classic: the size is the most seen from this cast on.
        shield.size = nil
        shield.logged[entry.key] = BASE_ABSORB[spellID]
    else
        -- The absorb may land before or just after the cast event; both count.
        shield.size = UnitGetTotalAbsorbs("player")
    end
    shield.captureUntil = GetTime() + CAPTURE_SECONDS
    ScheduleRefresh(entry.seconds)
    ShieldDisplay.Refresh()
end

-- Any absorb change: one MTF cannot name (another player's Power Word: Shield,
-- a trinket) shows for OTHER_SECONDS, unless it is a known shield going.
local function OnAbsorbChanged()
    local now = GetTime()
    if PlainClient() then
        -- Classic: UpdateFill keeps the size.
        ShieldDisplay.Refresh()
        return
    end
    if shield.captureUntil and now <= shield.captureUntil then
        shield.size = UnitGetTotalAbsorbs("player")
    elseif not KnownUp() and now - shield.lastEnd > ENDING_GRACE then
        -- The change that starts the window is that shield landing.
        if not shield.otherEnds or shield.otherEnds <= now then
            shield.size = UnitGetTotalAbsorbs("player")
        end
        shield.otherEnds = now + OTHER_SECONDS
        ScheduleRefresh(OTHER_SECONDS)
    end
    ShieldDisplay.Refresh()
end

-- A timer for a person and a lockout; the display looks again at its end.
local function TimerKey(person, lockout)
    return person .. ":" .. lockout.key
end

-- named: the person is a name a cast gave, matched to no unit.
local function SetTimer(person, short, lockout, ends, duration, named)
    local timer = shield.timers[TimerKey(person, lockout)]
    if timer and timer.ends == ends and timer.duration == duration then
        return
    end
    shield.timers[TimerKey(person, lockout)] = {person = person, short = short, lockout = lockout, ends = ends,
        duration = duration, named = named or nil}
    ScheduleRefresh(ends - GetTime())
end

-- A readable number above 0, else nil.
local function Positive(value)
    if IsSecret(value) or type(value) ~= "number" or value <= 0 then
        return nil
    end
    return value
end

-- The length a cast of yours gives a lockout: the one read from your own
-- debuff this session, else the base. Talents are never read.
local function LockoutLength(lockout)
    return shield.lockouts[lockout.key].length or lockout.seconds
end

-- Whether a read debuff came from your cast: its source is you, or, with no
-- readable source, it is on you.
local function FromYou(aura, unit)
    local source = aura.sourceUnit
    if type(source) == "string" and not IsSecret(source) then
        return source == "player"
    end
    return unit == "player"
end

-- A unit's lockout debuffs, where debuffs are readable (the callers check):
-- each one's own end and length, whoever put it on, or no timer once it has
-- gone. These reads also put right a timer started from a cast, and one of
-- yours teaches the length your next casts use.
local function ReadLockouts(unit)
    local person, short = UnitKey(unit)
    if not person then
        return
    end
    for _, lockout in ipairs(LOCKOUTS) do
        local name = shield.lockouts[lockout.key].known and C_Spell.GetSpellName(lockout.spell)
        if name then
            local key = TimerKey(person, lockout)
            local aura = C_UnitAuras.GetAuraDataBySpellName(unit, name, LOCKOUT_FILTER)
            if type(aura) == "table" then
                local kept = shield.timers[key]
                local length = Positive(aura.duration)
                if length and FromYou(aura, unit) then
                    shield.lockouts[lockout.key].length = length
                end
                local ends = Positive(aura.expirationTime)
                    or kept and kept.ends > GetTime() and kept.ends or GetTime() + LockoutLength(lockout)
                SetTimer(person, short, lockout, ends, length or LockoutLength(lockout))
            else
                shield.timers[key] = nil
            end
        end
    end
end

local function CanReadAuras()
    return not AurasHidden() and type(C_UnitAuras) == "table"
        and type(C_UnitAuras.GetAuraDataBySpellName) == "function"
end

-- Everyone's, where readable: you, your group, and a friendly target.
local function ReadAllLockouts()
    if not AnyLockoutKnown() or not CanReadAuras() then
        return
    end
    for _, unit in ipairs(GroupUnits()) do
        ReadLockouts(unit)
    end
    if TargetFriendly() then
        ReadLockouts("target")
    end
end

-- One unit's, on its debuff changes (a friendly target, or a group member).
local function CheckLockoutUnit(unit)
    if AnyLockoutKnown() and CanReadAuras() and (unit ~= "target" or TargetFriendly()) then
        ReadLockouts(unit)
    end
    RefreshLockouts()
end

-- The lockout a cast of this spell puts on, when it is yours.
local function LockoutForSpell(spellID)
    if IsSecret(spellID) or type(spellID) ~= "number" then
        return nil
    end
    local name = C_Spell.GetSpellName(spellID)
    local entry = name and shield.names[name]
    if not entry then
        return nil
    end
    for _, lockout in ipairs(LOCKOUTS) do
        if shield.lockouts[lockout.key].known then
            for _, key in ipairs(lockout.casts) do
                if key == entry.key then
                    return lockout
                end
            end
        end
    end
    return nil
end

-- UNIT_SPELLCAST_SENT gives the cast's target by name, readable also in
-- combat (Dyre's probe on Forever: "player Dyre Straytes 1026 false"); a
-- spell only for yourself gives none ("player nil 1311015 false"). Kept
-- by cast GUID, and by spell ID for a GUID the client keeps secret.
local function OnCastSent(target, castGUID, spellID)
    if not LockoutForSpell(spellID) then
        return
    end
    local kept = UNKNOWN_TARGET
    if not IsSecret(target) and (target == nil or type(target) == "string") then
        kept = target or ""
    end
    if castGUID ~= nil and not IsSecret(castGUID) then
        if shield.pendingCount >= MAX_PENDING then
            shield.pending, shield.pendingCount = {}, 0
        end
        shield.pending[castGUID] = kept
        shield.pendingCount = shield.pendingCount + 1
    end
    shield.pendingBySpell[spellID] = kept
end

-- The person a cast went to: no name, or any name that means you (see
-- IsSelfName), is you. A full name matches your group's members and your
-- target by their key, spaces and hyphens aside; a first name alone matches
-- only when one person has it, so two people never share a timer. Anyone
-- else keeps the name as the client gave it (the third value says so).
local function CastTarget(name)
    if name == "" or IsSelfName(name) then
        return UnitKey("player")
    end
    local first, rest = SplitName(name)
    if not first then
        return name, name, true
    end
    local units = GroupUnits()
    units[#units + 1] = "target"
    local found, foundShort, count = nil, nil, 0
    for _, unit in ipairs(units) do
        local key, short = UnitKey(unit)
        if key then
            if key == name or rest ~= "" and Squash(key) == Squash(name) then
                return key, short
            end
            if rest == "" and short == name and key ~= found then
                found, foundShort, count = key, short, count + 1
            end
        end
    end
    if count == 1 then
        return found, foundShort
    end
    return name, first, true
end

-- A cast that put a lockout on someone (UNIT_SPELLCAST_SUCCEEDED, the same
-- cast GUID as its SENT; a failed cast never gets here) starts that person's
-- timer for the lockout's length, also in combat. An end already read from
-- the debuff stays. Lockouts from other players' casts in combat cannot be
-- seen; timers already up keep counting down.
local function OnLockoutCast(castGUID, spellID)
    local lockout = LockoutForSpell(spellID)
    if not lockout then
        return
    end
    -- A readable GUID must match its own SENT (a failed cast's SENT is
    -- never another cast's); only a secret or missing one goes by spell.
    local target
    if castGUID ~= nil and not IsSecret(castGUID) then
        target = shield.pending[castGUID]
        if target ~= nil then
            shield.pending[castGUID] = nil
            shield.pendingCount = shield.pendingCount - 1
        end
    else
        target = shield.pendingBySpell[spellID]
    end
    shield.pendingBySpell[spellID] = nil
    if target == nil or target == UNKNOWN_TARGET then
        return
    end
    local person, short, named = CastTarget(target)
    if not person then
        return
    end
    local length = LockoutLength(lockout)
    local ends = GetTime() + length
    local kept = shield.timers[TimerKey(person, lockout)]
    if not (kept and kept.ends >= ends - CAST_SLACK) then
        SetTimer(person, short, lockout, ends, length, named)
    end
    RefreshLockouts()
end

-- Out of combat your buffs are readable: a known shield that broke early ends,
-- and one up after a reload, or put on you by another player, shows.
local function CheckBuffs()
    -- Classic reads buffs in combat too, so a shield that breaks early ends at once.
    -- Under an aura restriction the reads find nothing, so nothing ends then.
    if AurasHidden() or type(C_UnitAuras) ~= "table"
        or type(C_UnitAuras.GetAuraDataBySpellName) ~= "function" then
        return
    end
    local fury = false
    for furyName in pairs(shield.furyNames) do
        if type(C_UnitAuras.GetAuraDataBySpellName("player", furyName, "HELPFUL")) == "table" then
            fury = true
        end
    end
    shield.fury = fury
    ReadLockouts("player")
    if TargetFriendly() then
        ReadLockouts("target")
    end
    local anyKnown = false
    for _, entry in ipairs(SHIELDS) do
        local name = C_Spell.GetSpellName(entry.spell)
        local aura = name and C_UnitAuras.GetAuraDataBySpellName("player", name, "HELPFUL")
        if type(aura) ~= "table" then
            EndShield(entry.key)
        else
            anyKnown = true
            -- Classic's log starts from the buff's own rank when no cast of
            -- yours set it (another player's Power Word: Shield, a Sacrifice).
            if PlainClient() and shield.logged[entry.key] == nil and not IsSecret(aura.spellId) then
                shield.logged[entry.key] = BASE_ABSORB[aura.spellId]
            end
            -- The buff's own end; without one, the end kept from the cast, unless
            -- it has passed while the buff is still up.
            local expires = aura.expirationTime
            local kept = shield.ends[entry.key]
            local ends = type(expires) == "number" and not IsSecret(expires) and expires > 0 and expires
                or kept and kept > GetTime() and kept or GetTime() + entry.seconds
            if shield.ends[entry.key] ~= ends then
                shield.ends[entry.key] = ends
                if not entry.timed then
                    shield.latest = shield.latest or entry.key
                end
                ScheduleRefresh(ends - GetTime())
            end
        end
    end
    if anyKnown then
        shield.otherEnds = nil
    end
    ShieldDisplay.Refresh()
end

-- Break sound -----------------------------------------------------------------
-- The ring cannot see a shield end in combat, so it asks the game to play the
-- sound when the buff goes (C_UnitAuras.AddAuraSound; found in client to play
-- when a buff runs out). Off by default. The game refuses changes during an
-- encounter.

local function EncounterRestricted()
    if type(C_RestrictedActions) ~= "table" or type(C_RestrictedActions.IsAddOnRestrictionActive) ~= "function"
        or type(Enum) ~= "table" or type(Enum.AddOnRestrictionType) ~= "table" then
        return false
    end
    return C_RestrictedActions.IsAddOnRestrictionActive(Enum.AddOnRestrictionType.Encounter) == true
end

local function HasAuraSounds()
    return type(C_UnitAuras) == "table" and type(C_UnitAuras.AddAuraSound) == "function"
        and type(C_UnitAuras.RemoveAuraSound) == "function"
end

-- Plays the chosen sound once, so the settings page can preview it.
function ShieldDisplay.PreviewBreakSound()
    local library = host and SoundLibrary()
    if library then
        library.Play(Config().breakSoundKey)
    end
end

function ShieldDisplay.ApplyBreakSound()
    if not frame or not HasAuraSounds() then
        return
    end
    if EncounterRestricted() then
        shield.deferred = true
        return
    end
    shield.deferred = false
    for _, id in ipairs(shield.soundIDs) do
        C_UnitAuras.RemoveAuraSound(id)
    end
    shield.soundIDs = {}
    -- Turning the sound on plays it once, so you hear it (never at login).
    local wanted = Config().breakSound
    if wanted and shield.soundWanted == false then
        ShieldDisplay.PreviewBreakSound()
    end
    shield.soundWanted = wanted
    if not Config().enabled or not wanted then
        return
    end
    local library = SoundLibrary()
    if not library then
        -- Once per session, so a player who wants the sound knows why it is silent.
        -- A host with other sounds says it in its own single line instead.
        if type(host.missingSounds) == "function" then
            host.missingSounds()
        elseif not shield.soundsReported then
            shield.soundsReported = true
            host.report(SOUNDS_MISSING)
        end
        return
    end
    local sound = library.AuraSound(Config().breakSoundKey) or library.AuraSound(DEFAULT_BREAK_SOUND)
    if not sound then
        return
    end
    local trigger = Enum.UnitAuraSoundTrigger and Enum.UnitAuraSoundTrigger.Removed or 2
    for _, entry in ipairs(SHIELDS) do
        for _, spellID in ipairs(shield.spots[entry.key] and entry.ranks or {}) do
            shield.soundIDs[#shield.soundIDs + 1] = C_UnitAuras.AddAuraSound(trigger, {
                spellID = spellID, unitToken = "player", outputChannel = "master",
                throttleSeconds = BREAK_THROTTLE, soundFileName = sound.soundFileName,
                soundFileID = sound.soundFileID})
        end
    end
end

-- The ring -----------------------------------------------------------------------

local function PlaceRing()
    local position = Config().position
    frame:ClearAllPoints()
    if position then
        frame:SetPoint(position.point, UIParent, position.relativePoint, position.x, position.y)
    else
        frame:SetPoint(DEFAULT_POINT[1], UIParent, DEFAULT_POINT[2], DEFAULT_POINT[3], DEFAULT_POINT[4])
    end
end

function ShieldDisplay.ResetPosition()
    local box = shield.lockFrame
    if box and box.adopted and type(host.layout.resetLockouts) == "function" then
        host.layout.resetLockouts(box)
    end
    if frame and frame.adopted then
        if host.layout.resetPosition then
            host.layout.resetPosition(frame)
        end
        return
    end
    Config().position = nil
    if frame then
        PlaceRing()
    end
end

-- The icon row ----------------------------------------------------------------

-- The icon row's containers: AuraEngine.lua's (Blizzard's engine on Forever,
-- plain aura reads on Classic Era and Anniversary, which have no engine), or
-- the engine alone when that file is missing.
local function HasAuraContainer()
    if type(ns.AuraEngineKind) == "function" then
        return ns.AuraEngineKind() ~= nil
    end
    if type(C_XMLUtil) ~= "table" or type(C_XMLUtil.GetTemplateInfo) ~= "function"
        or type(C_AddOns) ~= "table" or type(C_AddOns.LoadAddOn) ~= "function" then
        return false
    end
    if not C_AddOns.IsAddOnLoaded("Blizzard_AuraContainer") then
        C_AddOns.LoadAddOn("Blizzard_AuraContainer")
    end
    return C_XMLUtil.GetTemplateInfo(CONTAINER_TEMPLATE) ~= nil
end

-- The row's spots, centered under the number: your class's shields first,
-- then the ones anyone can put on you.
local function AssignSpots()
    local _, class = UnitClass("player")
    shield.spots, shield.spotCount = {}, 0
    for _, ownClass in ipairs({true, false}) do
        for _, entry in ipairs(SHIELDS) do
            if (entry.class ~= nil) == ownClass and (entry.class == nil or entry.class == class) then
                shield.spotCount = shield.spotCount + 1
                shield.spots[entry.key] = shield.spotCount
            end
        end
    end
end

local function PlaceIcon(button, spot)
    local width = shield.spotCount * ICON_SIZE + (shield.spotCount - 1) * ICON_GAP
    button:ClearAllPoints()
    button:SetPoint("TOPLEFT", frame.text, "BOTTOM", -width / 2 + (spot - 1) * (ICON_SIZE + ICON_GAP), ICON_Y)
end

-- A crescent's texture or bar, centered on its half of the display at the
-- crescent's own height, with that side's file. Anchored to the half, not the
-- parent: the outer crescent's parent is in the minimum-absorb clipping frame
-- (in client, v5 drew the outer crescent off-center). The bars on both sides
-- fill from the bottom.
local function FitCrescent(region, texture, span, half, bar)
    local inset = ARC_SIZE * (1 - span) / 2
    region:SetPoint("TOPLEFT", half.anchor, "TOPLEFT", 0, -inset)
    region:SetPoint("BOTTOMRIGHT", half.anchor, "BOTTOMRIGHT", 0, inset)
    if bar then
        region:SetStatusBarTexture(texture .. half.suffix)
        region:SetOrientation("VERTICAL")
    else
        region:SetTexture(texture .. half.suffix)
    end
end

local function NoMouse(region)
    for _, method in ipairs({"SetMouseClickEnabled", "SetMouseMotionEnabled"}) do
        if type(region[method]) == "function" then
            region[method](region, false)
        end
    end
    region:EnableMouse(false)
end

-- The engine shows each slot's frame while its buff is up and hides it the
-- moment the buff goes. Neither kind takes the mouse, so neither can block
-- clicks on the world.

-- An icon in its spot, with a cooldown swipe for the time left.
local function IconInitializer(entry)
    return function(button)
        frame.iconButtons[entry.key] = button
        NoMouse(button)
        button:SetSize(ICON_SIZE, ICON_SIZE)
        PlaceIcon(button, shield.spots[entry.key])
        local icon = button:CreateTexture(nil, "ARTWORK")
        icon:SetAllPoints()
        icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        local cooldown = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
        cooldown:SetAllPoints(button)
        cooldown:SetHideCountdownNumbers(true)
        button:SetIcon(icon)
        button:SetDurationCooldown(cooldown)
    end
end

-- A timed shield's slot covers its half of the display and holds the inner
-- crescent, which the engine drains with the buff's time left.
local function CrescentInitializer(entry, half)
    return function(button)
        NoMouse(button)
        local texture = entry.innermost and INNERMOST_ARC_TEXTURE or INNER_ARC_TEXTURE
        local span = entry.innermost and INNERMOST_SPAN or INNER_SPAN
        button:SetAllPoints(half.anchor)
        local track = button:CreateTexture(nil, "BACKGROUND")
        FitCrescent(track, texture, span, half)
        track:SetVertexColor(0, 0, 0)
        track:SetAlpha(BACKGROUND_ALPHA)
        local bar = CreateFrame("StatusBar", nil, button)
        FitCrescent(bar, texture, span, half, true)
        bar:SetStatusBarColor(entry.color[1], entry.color[2], entry.color[3])
        local direction = Enum.StatusBarTimerDirection and Enum.StatusBarTimerDirection.RemainingTime
        button:SetDurationBar(bar, {direction = direction})
    end
end

-- includeSpellIDs is a set, {[spellID] = true}, not a list: a list matched
-- nothing in client.
local function SpellSet(entry)
    local ids = {}
    for _, spellID in ipairs(entry.ranks) do
        ids[spellID] = true
    end
    return ids
end

local function NewContainer(parent)
    local container = type(ns.CreateAuraContainer) == "function" and ns.CreateAuraContainer(parent)
        or CreateFrame("AuraContainer", nil, parent, CONTAINER_TEMPLATE)
    container:SetPoint("TOPLEFT", frame, "TOPLEFT")
    container:SetSize(1, 1)
    return container
end

-- Outside the opacity frame, so a shield the absorb total leaves out still
-- shows its icon: the icons under the icon row's frame, the timed crescents
-- in each half of the ring, so they grow with the outer one. A slot's button
-- keeps one duration bar (Blizzard_CustomAuraButton.lua SetDurationBar: a second
-- call replaces the first), so each half has a container and slots of its own.
local function CreateIcons()
    frame.iconButtons = {}
    if not HasAuraContainer() then
        return
    end
    local icons = NewContainer(frame.iconHolder)
    local containers = {icons}
    for _, half in ipairs(frame.halves) do
        half.crescents = NewContainer(half.anchor)
        containers[#containers + 1] = half.crescents
    end
    for _, entry in ipairs(SHIELDS) do
        if shield.spots[entry.key] then
            icons:AddAuraSlot(entry.key, AURA_FILTER, {
                candidateFilters = {includeSpellIDs = SpellSet(entry)},
                initializeFrame = IconInitializer(entry),
            })
            for _, half in ipairs(entry.timed and frame.halves or {}) do
                half.crescents:AddAuraSlot(entry.key, AURA_FILTER, {
                    candidateFilters = {includeSpellIDs = SpellSet(entry)},
                    initializeFrame = CrescentInitializer(entry, half),
                })
            end
        end
    end
    for _, container in ipairs(containers) do
        container:SetUnit("player")
        container:UpdateAllAuras()
    end
    frame.icons = icons
end

-- Whether you know each lockout's spells (at login, or when your spells
-- change). One newly yours reads everyone's debuffs where it can.
local function EnsureLockouts()
    local grew = false
    for _, lockout in ipairs(LOCKOUTS) do
        local state = shield.lockouts[lockout.key]
        if not state.known and KnowsLockout(lockout) then
            state.known, grew = true, true
        end
    end
    if grew then
        ReadAllLockouts()
    end
end

-- A line of the lockout frame: an icon with a cooldown whose countdown
-- numbers are the client's own, and a name beside it. Neither takes the mouse.
local function LockoutLine(parent, size, numberFont, labelFont)
    local line = CreateFrame("Frame", nil, parent)
    line:SetSize(size, size)
    NoMouse(line)
    line.icon = line:CreateTexture(nil, "ARTWORK")
    line.icon:SetAllPoints()
    line.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    line.cooldown = CreateFrame("Cooldown", nil, line, "CooldownFrameTemplate")
    line.cooldown:SetAllPoints(line)
    line.cooldown:SetHideCountdownNumbers(false)
    if type(line.cooldown.SetCountdownFont) == "function" then
        line.cooldown:SetCountdownFont(numberFont)
    end
    NoMouse(line.cooldown)
    line.label = line:CreateFontString(nil, "OVERLAY", labelFont)
    line.label:SetPoint("LEFT", line, "RIGHT", LOCKOUT_GAP * 2, 0)
    line:Hide()
    return line
end

-- The lockout timers' frame, apart from the ring: a plain frame, so it
-- changes in combat too. A widget host adopts it (places, drags, sizes,
-- outlines, and saves it, and gives it the mouse only while unlocked);
-- without one it sits at its default place and never takes the mouse.
local function CreateLockoutFrame()
    local box = CreateFrame("Frame", nil, UIParent)
    shield.lockFrame = box
    ShieldDisplay.lockFrame = box
    box:SetSize(LOCKOUT_WIDTH, LOCKOUT_HEIGHT)
    box.top = LockoutLine(box, LOCKOUT_ICON, LOCKOUT_BIG_FONT, LOCKOUT_LABEL_FONT)
    box.top:SetPoint("TOPLEFT", box, "TOPLEFT")
    box.rows = {}
    for index = 1, LOCKOUT_ROWS do
        box.rows[index] = LockoutLine(box, LOCKOUT_ROW_ICON, LOCKOUT_ROW_FONT, LOCKOUT_ROW_FONT)
    end
    -- The unlocked sample: the top line and two rows, each with a still number.
    box.sample = CreateFrame("Frame", nil, box)
    box.sample:SetAllPoints()
    box.sampleIcons = {}
    local function SampleLine(size, y, text, name, numberFont, labelFont)
        local icon = box.sample:CreateTexture(nil, "ARTWORK")
        icon:SetSize(size, size)
        icon:SetPoint("TOPLEFT", box, "TOPLEFT", 0, y)
        icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        box.sampleIcons[#box.sampleIcons + 1] = icon
        local number = box.sample:CreateFontString(nil, "OVERLAY", numberFont)
        number:SetPoint("CENTER", icon, "CENTER")
        number:SetText(text)
        local label = box.sample:CreateFontString(nil, "OVERLAY", labelFont)
        label:SetPoint("LEFT", icon, "RIGHT", LOCKOUT_GAP * 2, 0)
        label:SetText(name)
    end
    SampleLine(LOCKOUT_ICON, 0, LOCKOUT_SAMPLE_TEXT, LOCKOUT_SELF, LOCKOUT_BIG_FONT, LOCKOUT_LABEL_FONT)
    for index, row in ipairs(LOCKOUT_SAMPLE_ROWS) do
        SampleLine(LOCKOUT_ROW_ICON, -(LOCKOUT_ICON + LOCKOUT_GAP) - (index - 1) * (LOCKOUT_ROW_ICON + LOCKOUT_GAP),
            row.text, row.name, LOCKOUT_ROW_FONT, LOCKOUT_ROW_FONT)
    end
    box.sample:Hide()
    box:Hide()
    local layout = host.layout
    if layout and type(layout.adoptLockouts) == "function" then
        box.adopted = true
        layout.adoptLockouts(box)
    else
        box:SetPoint(LOCKOUT_PLACE.point, UIParent, LOCKOUT_PLACE.relativePoint, LOCKOUT_PLACE.x, LOCKOUT_PLACE.y)
        box:EnableMouse(false)
    end
end

-- While unlocked, a sample of every part: the inner crescent and an icon in
-- each spot, so the whole display can be lined up (author-approved).
local function CreateSample()
    local purple, gold = SHIELDS[2].color, SHIELDS[#SHIELDS].color
    for _, half in ipairs(frame.halves) do
        half.sample = CreateFrame("Frame", nil, half.anchor)
        half.sample:SetAllPoints()
        local inner = half.sample:CreateTexture(nil, "ARTWORK")
        FitCrescent(inner, INNER_ARC_TEXTURE, INNER_SPAN, half)
        inner:SetVertexColor(purple[1], purple[2], purple[3])
        local innermost = half.sample:CreateTexture(nil, "ARTWORK")
        FitCrescent(innermost, INNERMOST_ARC_TEXTURE, INNERMOST_SPAN, half)
        innermost:SetVertexColor(gold[1], gold[2], gold[3])
        half.sample:Hide()
    end
    -- The sample's icons are the icon row's size.
    frame.sampleIcons = CreateFrame("Frame", nil, frame.iconHolder)
    frame.sampleIcons:SetAllPoints(frame.iconHolder)
    for _, entry in ipairs(SHIELDS) do
        local spot = shield.spots[entry.key]
        if spot then
            local icon = frame.sampleIcons:CreateTexture(nil, "ARTWORK")
            icon:SetSize(ICON_SIZE, ICON_SIZE)
            icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
            local texture = type(C_Spell.GetSpellTexture) == "function" and C_Spell.GetSpellTexture(entry.spell)
            icon:SetTexture(texture or "Interface\\Icons\\INV_Misc_QuestionMark")
            PlaceIcon(icon, spot)
        end
    end
    frame.sampleIcons:Hide()
end

-- A plain frame, not a secure one, so it updates and moves in combat. It takes
-- the mouse only while unlocked, so it never blocks clicks on the world.
local function CreateRing()
    local layout = host.layout
    -- A lane of Dyre's Toolkit's arc ring (layout.lane): the ring places,
    -- drags, sizes, and outlines it; the ring is drawn centered on the lane.
    local lane = layout and type(layout.lane) == "function" and layout.lane()
    frame = CreateFrame("Frame", nil, lane or UIParent)
    ShieldDisplay.frame = frame
    frame:SetSize(ARC_SIZE, ARC_SIZE)
    if lane then
        frame.inLane = true
        frame:SetPoint("CENTER", lane, "CENTER", 0, 0)
    end
    -- A widget host (Dyre's Toolkit) adopts the ring once it is built: it
    -- places, drags, sizes, outlines, and saves it.
    local adopting = lane or (layout and type(layout.adopt) == "function")
    if not adopting then
        frame:SetClampedToScreen(true)
        frame:SetMovable(true)
        frame:RegisterForDrag("LeftButton")
    end
    -- The right and the left half: one square each, in the same place when
    -- one side shows and apart when both do (ApplySide).
    frame.halves = {{side = "right", sign = 1, suffix = ""}, {side = "left", sign = -1, suffix = LEFT_SUFFIX}}
    for _, half in ipairs(frame.halves) do
        half.anchor = CreateFrame("Frame", nil, frame)
        half.anchor:SetSize(ARC_SIZE, ARC_SIZE)
    end
    local right, left = frame.halves[1].anchor, frame.halves[2].anchor
    -- Everything visible sits in one frame whose opacity follows the absorb.
    frame.visible = CreateFrame("Frame", nil, frame)
    frame.visible:SetAllPoints()
    -- The gate: never seen, its fill only sizes the clipping frame, over both
    -- halves.
    frame.gate = CreateFrame("StatusBar", nil, frame)
    frame.gate:SetPoint("TOPLEFT", left, "TOPLEFT")
    frame.gate:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT")
    frame.gate:SetStatusBarTexture(GATE_TEXTURE)
    frame.gate:SetOrientation("HORIZONTAL")
    frame.gate:SetAlpha(0)
    frame.gated = CreateFrame("Frame", nil, frame.visible)
    frame.gated:SetClipsChildren(true)
    frame.gated:SetPoint("TOPLEFT", left, "TOPLEFT")
    frame.gated:SetPoint("BOTTOMRIGHT", frame.gate:GetStatusBarTexture(), "BOTTOMRIGHT")
    for _, half in ipairs(frame.halves) do
        half.outer = CreateFrame("Frame", nil, frame.gated)
        half.outer:SetAllPoints(half.anchor)
        half.background = half.outer:CreateTexture(nil, "BACKGROUND")
        FitCrescent(half.background, ARC_TEXTURE, OUTER_SPAN, half)
        half.background:SetVertexColor(0, 0, 0)
        half.background:SetAlpha(BACKGROUND_ALPHA)
        half.bar = CreateFrame("StatusBar", nil, half.outer)
        FitCrescent(half.bar, ARC_TEXTURE, OUTER_SPAN, half, true)
        -- Classic without an amount: the same crescent, drained by the shield's time.
        half.timeBar = CreateFrame("StatusBar", nil, half.outer)
        FitCrescent(half.timeBar, ARC_TEXTURE, OUTER_SPAN, half, true)
        half.timeBar:Hide()
    end
    -- The number: under the crescent's foot, in the opacity frame, at its own
    -- size, behind a gate of its own. The anchor point is in the ring, so the
    -- number follows the foot as the crescents grow; no offsets, since they
    -- would be in the number's units.
    frame.foot = frame:CreateTexture(nil, "ARTWORK")
    frame.foot:SetSize(1, 1)
    ApplySide()
    frame.textHolder = CreateFrame("Frame", nil, frame.visible)
    frame.textHolder:SetSize(TEXT_BOX_WIDTH, TEXT_BOX_HEIGHT)
    frame.textHolder:SetPoint("TOP", frame.foot, "CENTER")
    frame.textGate = CreateFrame("StatusBar", nil, frame.textHolder)
    frame.textGate:SetAllPoints()
    frame.textGate:SetStatusBarTexture(GATE_TEXTURE)
    frame.textGate:SetOrientation("HORIZONTAL")
    frame.textGate:SetAlpha(0)
    frame.textGated = CreateFrame("Frame", nil, frame.textHolder)
    frame.textGated:SetClipsChildren(true)
    frame.textGated:SetPoint("TOPLEFT", frame.textHolder, "TOPLEFT")
    frame.textGated:SetPoint("BOTTOMRIGHT", frame.textGate:GetStatusBarTexture(), "BOTTOMRIGHT")
    frame.text = frame.textGated:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    frame.text:SetPoint("TOP", frame.textHolder, "TOP")
    frame.text:SetShadowColor(0, 0, 0, 1)
    frame.text:SetShadowOffset(1, -1)
    -- The icon row's frame: icons anchor to the number, at their own size.
    frame.iconHolder = CreateFrame("Frame", nil, frame)
    frame.iconHolder:SetSize(1, 1)
    frame.iconHolder:SetPoint("CENTER", frame, "CENTER")
    if adopting then
        frame.adopted = true
        frame:Hide()
        return
    end
    -- A host's layout (Dyre's Toolkit) drags, snaps, and saves the ring;
    -- without one it moves freely.
    if layout then
        layout.register(frame, function(position) Config().position = position end)
    end
    frame:SetScript("OnDragStart", function(self)
        if Config().locked then
            return
        end
        if layout then
            layout.beginDrag(self)
        else
            self:StartMoving()
        end
    end)
    frame:SetScript("OnDragStop", function(self)
        if layout then
            layout.endDrag(self)
            return
        end
        self:StopMovingOrSizing()
        local point, _, relativePoint, x, y = self:GetPoint()
        Config().position = {point = point, relativePoint = relativePoint, x = x, y = y}
    end)
    -- While unlocked: a gold outline, and the host's hint if it gives one.
    frame.mover = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    frame.mover:SetAllPoints()
    frame.mover:SetBackdrop({edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12})
    frame.mover:SetBackdropBorderColor(1, 0.82, 0)
    frame.mover.hint = frame.mover:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    frame.mover.hint:SetPoint("BOTTOM", frame.mover, "TOP", 0, 4)
    frame.mover.hint:SetText(host.unlockHint or "")
    frame.mover:Hide()
    frame:Hide()
    -- Sized before it is placed, so a saved place (in the ring's own scaled
    -- units, as it was saved) lands where it was.
    frame:SetScale(Config().scale / 100)
    PlaceRing()
end

-- "log" on Classic: SPELL_ABSORBED on you takes its amount from the shield
-- that absorbed it. The absorbing spell and the amount are the last fields
-- (a trailing "critical" flag may follow), so both the melee and the spell
-- layouts read the same way.
local DEST_GUID = 8
local function OnCombatLog()
    local info = {CombatLogGetCurrentEventInfo()}
    if info[2] ~= "SPELL_ABSORBED" or info[DEST_GUID] ~= UnitGUID("player") then
        return
    end
    local last = #info
    if type(info[last]) ~= "number" then
        last = last - 1
    end
    local amount, spellID = info[last], info[last - 3]
    local entry = type(spellID) == "number" and shield.names[C_Spell.GetSpellName(spellID)]
    if entry and type(amount) == "number" and shield.logged[entry.key] then
        shield.logged[entry.key] = shield.logged[entry.key] - amount
        ShieldDisplay.Refresh()
    end
end

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event, ...)
    if event == "COMBAT_LOG_EVENT_UNFILTERED" then
        OnCombatLog()
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        local _, castGUID, spellID = ...
        OnShieldCast(spellID)
        OnLockoutCast(castGUID, spellID)
    elseif event == "UNIT_SPELLCAST_SENT" then
        -- Your own casts only (the client also sends it for "targettarget").
        local unit, target, castGUID, spellID = ...
        if unit == "player" then
            OnCastSent(target, castGUID, spellID)
        end
    elseif event == "UNIT_ABSORB_AMOUNT_CHANGED" then
        OnAbsorbChanged()
    elseif event == "SPELLS_CHANGED" then
        -- Learning a spell that puts a lockout on turns its timers on.
        EnsureLockouts()
        ShieldDisplay.Refresh()
    elseif event == "PLAYER_TARGET_CHANGED" or (event == "UNIT_AURA" and ... == "target") then
        CheckLockoutUnit("target")
    elseif event == "GROUP_ROSTER_UPDATE" then
        ReadAllLockouts()
        RefreshLockouts()
    elseif event == "UNIT_MAXHEALTH" then
        UpdateFill()
    elseif event == "UNIT_AURA" then
        CheckBuffs()
    elseif event == "PLAYER_ENTERING_WORLD" then
        ReadAllLockouts()
        CheckBuffs()
    elseif event == "PLAYER_REGEN_DISABLED" then
        ShieldDisplay.Refresh()
    elseif event == "PLAYER_REGEN_ENABLED" then
        -- Every debuff readable again: each timer's real end, and none for a
        -- lockout that went in combat.
        ReadAllLockouts()
        CheckBuffs()
        ShieldDisplay.Refresh()
        if shield.deferred then
            ShieldDisplay.ApplyBreakSound()
        end
    elseif event == "ADDON_RESTRICTION_STATE_CHANGED" then
        -- At a restriction's end the buffs are read again.
        ReadAllLockouts()
        CheckBuffs()
        ShieldDisplay.Refresh()
        if shield.deferred and not EncounterRestricted() then
            ShieldDisplay.ApplyBreakSound()
        end
    end
end)

-- Your group's debuff changes, for their lockout timers: every unit's
-- UNIT_AURA, so a frame of its own, apart from the one that takes yours and
-- your target's.
local groupEvents = CreateFrame("Frame")
groupEvents:SetScript("OnEvent", function(_, _, unit)
    if type(unit) == "string" and (unit:match("^party%d") or unit:match("^raid%d")) then
        CheckLockoutUnit(unit)
    end
end)

-- Draws the ring: this copy won the election.
local function Start()
    if not HasAbsorbAPI() then
        host.report("The shield display stays off: this client lacks UnitGetTotalAbsorbs or UnitHealthMax.")
        return
    end
    AssignSpots()
    for _, entry in ipairs(SHIELDS) do
        local name = C_Spell.GetSpellName(entry.spell)
        if name then
            shield.names[name] = entry
        end
    end
    for _, spellID in ipairs(SEAL_OF_FURY) do
        local name = C_Spell.GetSpellName(spellID)
        if name then
            shield.furyNames[name] = true
        end
    end
    CreateRing()
    CreateIcons()
    CreateSample()
    if frame.adopted and not frame.inLane then
        host.layout.adopt(frame)
    end
    CreateLockoutFrame()
    EnsureLockouts()
    -- Only on Classic, and only for "log": Forever refuses this event.
    if (CLASSIC_AMOUNT == "log" or CLASSIC_AMOUNT == "auto") and PlainClient()
            and type(CombatLogGetCurrentEventInfo) == "function" then
        events:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
    end
    for _, event in ipairs({"UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_SENT", "UNIT_ABSORB_AMOUNT_CHANGED",
        "UNIT_MAXHEALTH"}) do
        events:RegisterUnitEvent(event, "player")
    end
    -- Your target's debuffs too, for its lockout timer.
    events:RegisterUnitEvent("UNIT_AURA", "player", "target")
    for _, event in ipairs({"PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "PLAYER_ENTERING_WORLD",
        "ADDON_RESTRICTION_STATE_CHANGED", "SPELLS_CHANGED", "PLAYER_TARGET_CHANGED", "GROUP_ROSTER_UPDATE"}) do
        events:RegisterEvent(event)
    end
    groupEvents:RegisterEvent("UNIT_AURA")
    CheckBuffs()
    ShieldDisplay.ApplyBreakSound()
end

-- Stands down for a newer copy that joined after this one started.
local function Stop()
    if HasAuraSounds() then
        for _, id in ipairs(shield.soundIDs) do
            C_UnitAuras.RemoveAuraSound(id)
        end
    end
    shield.soundIDs = {}
    events:UnregisterAllEvents()
    groupEvents:UnregisterAllEvents()
    if frame then
        frame:Hide()
        -- The lane takes no room in the arc ring any more.
        if frame.inLane and type(host.layout.release) == "function" then
            host.layout.release()
        end
    end
    if shield.lockFrame then
        shield.lockFrame:Hide()
    end
    shield.lockFrame = nil
    ShieldDisplay.lockFrame = nil
    frame = nil
    ShieldDisplay.frame = nil
end

-- Starts the winner, stops a copy that lost, and tells each standing-down
-- copy's AddOn once which AddOn shows the display. Copies of protocol 2 run
-- this for each other; version 1 copies decide for themselves.
local function Elect()
    local owner = Owner()
    for _, entry in ipairs(registry.copies) do
        if entry.protocol == 2 and entry.eligible then
            if entry == owner and not entry.active then
                entry.active = true
                entry.start()
            elseif entry ~= owner and entry.active then
                entry.active = false
                entry.stop()
                entry.reported = false
            end
            if entry ~= owner and not entry.reported then
                entry.reported = true
                entry.report(ShieldDisplay.ShownByText(owner.addon))
            end
        end
    end
end

-- options: settings = function returning the host's saved settings table
-- (from ShieldDisplay.Sanitize); report = function(message) for chat;
-- unlockHint = optional text shown above the ring while it is unlocked;
-- missingSounds = optional function the display calls instead of its own
-- chat line when Dyre's Sounds is missing, so a host says it once for all its
-- sounds (author-approved: one line per AddOn);
-- layout = optional {register(frame, save), beginDrag(frame), endDrag(frame)}
-- that moves the ring with the host's other frames (Dyre's Toolkit's
-- RegisterMovable, BeginDrag, EndDrag); save(position) stores
-- {point, relativePoint, x, y} against UIParent. Or (version 10)
-- layout = {adopt(frame), resetPosition(frame)}: the host makes the built ring
-- its own (a Dyre's Toolkit widget, sized SIZE at DEFAULT_PLACE, with the
-- settings table as its store), and the display then never places, drags,
-- scales, outlines, or saves it, nor changes its mouse; it still fills it,
-- shows or hides it, and shows the sample while the settings say unlocked.
-- Or (version 19) layout.lane() gives a frame of Dyre's Toolkit's arc ring
-- (the shields lane's frame, centered on your character); the display draws
-- in it at its own size, centered, each half on its own side, and calls
-- layout.release() when it stands down. The ring places, sizes, and outlines
-- it; resetPosition, adoptLockouts, and resetLockouts as above.
-- An AddOn calls this only when it runs, so only running AddOns take part.
function ShieldDisplay.Initialize(options)
    host = options
    copy.start, copy.stop, copy.report = Start, Stop, options.report
    copy.eligible = true
    Elect()
end

-- Debug: which absorb APIs exist and whether their values are secret, the
-- owner, the shields tracked, and the ring's state. Each check runs on its own
-- and reports a failure in chat, since the client may hide Lua errors.
-- The lockout timers, for /dsu debug_shield: which lockouts are yours, the
-- switches, the frame, what it shows, and one line per timer. Every value is
-- DSU's own (no engine frame), and names are kept only when not secret.
local function ReportLockouts(Report)
    local settings = Config()
    local known = {}
    for _, lockout in ipairs(LOCKOUTS) do
        if shield.lockouts[lockout.key].known then
            known[#known + 1] = lockout.key
        end
    end
    local lengths = {}
    for _, lockout in ipairs(LOCKOUTS) do
        lengths[#lengths + 1] = lockout.key .. ":" .. tostring(LockoutLength(lockout))
            .. (shield.lockouts[lockout.key].length and "(read)" or "(base)")
    end
    Report(string.format("lockout known=%s lengths=%s switches=lockout:%s target:%s group:%s pending=%d",
        #known > 0 and table.concat(known, "/") or "none", table.concat(lengths, ","), tostring(settings.lockout),
        tostring(settings.lockoutTarget), tostring(settings.lockoutGroup), shield.pendingCount))
    local box = shield.lockFrame
    if not box then
        Report("lockout frame=none")
        return
    end
    -- Locals: an API may return no value, and tostring needs one.
    local shown, visible, scale = box:IsShown(), box:IsVisible(), box:GetEffectiveScale()
    local point, _, _, x, y = box:GetPoint()
    local rows = 0
    for _, line in ipairs(box.rows) do
        if line:IsShown() then
            rows = rows + 1
        end
    end
    local topShown = box.top:IsShown()
    local topLabel = box.top.label:GetText()
    Report(string.format("lockout frame shown=%s visible=%s adopted=%s scale=%s at=%s %s,%s top=%s rows=%d",
        Describe(shown), Describe(visible), tostring(box.adopted == true), Describe(scale), Describe(point),
        Describe(x), Describe(y), topShown and Describe(topLabel) or "none", rows))
    local now = GetTime()
    for _, timer in ipairs(LiveTimers()) do
        Report(string.format("lockout timer %s %s left=%.1fs of %ss", timer.person, timer.lockout.key,
            timer.ends - now, tostring(timer.duration)))
    end
end

function ShieldDisplay.ReportDebug(report)
    local function Report(text)
        report("debug_shield " .. text)
    end
    local function Step(label, check)
        local ok, failure = pcall(check)
        if not ok then
            Report(label .. " failed: " .. tostring(failure))
        end
    end
    Report(string.format("UnitGetTotalAbsorbs=%s UnitHealthMax=%s AbbreviateNumbers=%s combat=%s",
        type(UnitGetTotalAbsorbs), type(UnitHealthMax), type(AbbreviateNumbers), tostring(InCombatLockdown())))
    local restriction = AuraRestriction()
    Report("auraRestriction=" .. tostring(restriction) .. " aurasHidden=" .. tostring(AurasHidden()))
    local copies = {}
    for _, entry in ipairs(registry.copies) do
        copies[#copies + 1] = entry.addon .. " v" .. entry.version .. (entry.eligible and " (running)" or "")
    end
    Report(string.format("owner=%s copies=%s", tostring(ShieldDisplay.OwnerAddOn()), table.concat(copies, ", ")))
    Step("absorb", function()
        local absorb = UnitGetTotalAbsorbs("player")
        Report("absorb=" .. Describe(absorb) .. " secret=" .. tostring(IsSecret(absorb)))
    end)
    Step("alpha", function()
        -- The ring's opacity is the absorb; this shows what the client made of it.
        if frame then
            local alpha = frame.visible:GetAlpha()
            Report("ringAlpha=" .. Describe(alpha) .. " minimumAbsorb=" .. MinimumAbsorb()
                .. " sealOfFury=" .. tostring(shield.fury) .. " lockoutKnown=" .. tostring(AnyLockoutKnown())
                .. " targetFriendly=" .. tostring(TargetFriendly()))
        end
    end)
    Step("maxHealth", function()
        local maxHealth = UnitHealthMax("player")
        Report("maxHealth=" .. Describe(maxHealth) .. " secret=" .. tostring(IsSecret(maxHealth)))
    end)
    -- The absorb is secret, so it cannot be printed; a FontString can show it.
    -- Shown on screen for a few seconds, it tells what the client counts.
    Step("showAbsorb", function()
        if not shield.probe then
            shield.probe = UIParent:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
            shield.probe:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
        end
        local absorb = UnitGetTotalAbsorbs("player")
        shield.probe:SetText(type(AbbreviateNumbers) == "function" and AbbreviateNumbers(absorb) or absorb)
        shield.probe:Show()
        Report("the absorb total shows above your character for " .. PROBE_SECONDS .. " seconds")
        if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
            C_Timer.After(PROBE_SECONDS, function() shield.probe:Hide() end)
        end
    end)
    -- Out of combat a shield buff's own data is readable, including its points.
    Step("buffs", function()
        if InCombatLockdown() or type(C_UnitAuras) ~= "table"
            or type(C_UnitAuras.GetAuraDataBySpellName) ~= "function" then
            return
        end
        for _, entry in ipairs(SHIELDS) do
            local name = C_Spell.GetSpellName(entry.spell)
            local aura = name and C_UnitAuras.GetAuraDataBySpellName("player", name, "HELPFUL")
            if type(aura) == "table" then
                local points = {}
                for index, value in ipairs(type(aura.points) == "table" and aura.points or {}) do
                    points[index] = Describe(value)
                end
                Report(string.format("buff %s spellId=%s points=%s expires=%s", name, Describe(aura.spellId),
                    table.concat(points, ","), Describe(aura.expirationTime)))
            end
        end
    end)
    -- The icon row: whether it exists, and each icon's state as the engine set it.
    Step("icons", function()
        if not frame then
            return
        end
        local kind = type(ns.AuraEngineKind) == "function" and ns.AuraEngineKind()
        Report(string.format("iconRow=%s engine=%s", tostring(frame.icons ~= nil),
            tostring(kind or HasAuraContainer())))
        for _, entry in ipairs(SHIELDS) do
            local button = frame.iconButtons and frame.iconButtons[entry.key]
            if button then
                local visible = button:IsShown()
                local point, _, _, x, y = button:GetPoint()
                Report(string.format("icon %s shown=%s at=%s %s,%s", entry.key, Describe(visible),
                    tostring(point), Describe(x), Describe(y)))
            else
                Report("icon " .. entry.key .. " not created")
            end
        end
    end)
    Step("lockouts", function()
        ReportLockouts(Report)
    end)
    local now = GetTime()
    for _, entry in ipairs(SHIELDS) do
        local ends = shield.ends[entry.key]
        -- The client returns no value for an unknown spell; tostring needs one.
        local name = C_Spell.GetSpellName(entry.spell)
        Report(string.format("%s name=%s left=%s", entry.key, tostring(name),
            ends and string.format("%.1fs", ends - now) or "none"))
    end
    Report(string.format("other=%s ring=%s shown=%s side=%s lane=%s breakSounds=%d",
        shield.otherEnds and string.format("%.1fs", shield.otherEnds - now) or "none",
        tostring(frame ~= nil), tostring(frame ~= nil and frame:IsShown()), tostring(Config().side),
        tostring(frame ~= nil and frame.inLane == true), #shield.soundIDs))
end
