local _, ns = ...
local DyresToolkit = ns.toolkit

-- The arc ring (Toolkit 2.30.0; Dyre, 2026-12-17: "What if the toolkit
-- managed a shared 'Arc rendering widget' that the user places one time, and
-- every 'arc' shaped 'thing' gets a 'lane'... the user has one box to move,
-- position, and size"; then "Yes to all", vmem #39312). One widget per
-- character, centered on the caster, holds every arc feature in its own lane
-- (a band of distance from the center). Each AddOn keeps its own sides,
-- looks, and switches; the ring has the one place and the one size, and
-- scaling it scales every lane together.
--
-- Lanes, inside to outside (fixed), with each one's own size at 100%, in
-- units from the center:
--   counter: the stack counters' arcs and their timer, 51 to 86.
--   shields: Dyre's Shields Up's ring (its art: 89 to 140 at 160 units).
--   procs: the proc arcs (Procs.lua's art: 122 to 162).
-- A lane that is on starts at least GAP past the lane inside it: it grows
-- (its frame's scale) until it does, never below its own size. A lane that is
-- off (the AddOn says so from its settings, or never asked) takes no room, so
-- the lanes outside it move in. Never by an arc showing or hiding in a fight:
-- AddOns call SetActive from their settings only, and the layout waits out
-- combat (engine aura containers hang under lane frames).
--
-- A lane's frame is a plain frame of ours, centered on the ring, 2 x outer
-- square at its own size. Draw on it as on a widget centered on the caster
-- (relative to its CENTER, at the art's own size); the ring sets its scale.
-- Never call a method on a frame under an engine button after its
-- initializer; the ring only scales our own frames.
--
-- The ring's place and size are per character (DyresToolkitCharDB.arcRing).
-- The first time, it takes the place and size the proc arcs had (an AddOn
-- passes them as adopt), so a player's arcs stay where they put them.

DyresToolkit.ARC_RING_VERSION = 1
local LANES = {
    {key = "counter", inner = 51, outer = 86},
    {key = "shields", inner = 89, outer = 140},
    {key = "procs", inner = 122, outer = 162},
}
DyresToolkit.ARC_RING_LANES = {}
for index, lane in ipairs(LANES) do
    DyresToolkit.ARC_RING_LANES[index] = {key = lane.key, inner = lane.inner, outer = lane.outer}
end
local GAP = 3
local MIN_RADIUS = 120
local DEFAULT_PLACE = {point = "CENTER", relativePoint = "CENTER", x = 0, y = -20}
local WIDGET_KEY = "arcring"
local WIDGET_TITLE = "Arcs"

local ring = {lanes = {}, byKey = {}}

local function Store()
    local db = rawget(_G, "DyresToolkitCharDB")
    if type(db) ~= "table" then
        db = {}
        _G.DyresToolkitCharDB = db
    end
    if type(db.arcRing) ~= "table" then
        db.arcRing = {}
    end
    return db.arcRing
end

local function Copy(value)
    if type(value) ~= "table" then
        return value
    end
    local copy = {}
    for key, item in pairs(value) do
        copy[key] = Copy(item)
    end
    return copy
end

-- Each lane's scale and the ring's size, from which lanes are on.
local function Layout()
    local reach = 0
    local outermost = MIN_RADIUS
    for _, lane in ipairs(ring.lanes) do
        local scale = 1
        if lane.active then
            if reach > 0 then
                scale = math.max(1, (reach + GAP) / lane.inner)
            end
            reach = lane.outer * scale
            outermost = math.max(outermost, reach)
        end
        lane.scale = scale
        lane.frame:SetScale(scale)
    end
    local size = 2 * outermost
    if ring.widget and (size ~= ring.widget.dyre.contentWidth or size ~= ring.widget.dyre.contentHeight) then
        ring.widget:SetContentSize(size, size)
    end
end

local function Relayout()
    return DyresToolkit.OutOfCombat("DyresToolkit:arcring", Layout)
end

local function Unlock(_, unlocked)
    for _, lane in ipairs(ring.lanes) do
        for _, callback in ipairs(lane.onUnlock) do
            callback(unlocked)
        end
    end
end

local function Ring()
    if ring.widget then
        return ring.widget
    end
    local store = Store()
    local frame = CreateFrame("Frame", nil, UIParent)
    for _, spec in ipairs(LANES) do
        local lane = {key = spec.key, inner = spec.inner, outer = spec.outer, active = false, scale = 1,
            onUnlock = {}}
        lane.frame = CreateFrame("Frame", nil, frame)
        lane.frame:SetSize(2 * spec.outer, 2 * spec.outer)
        lane.frame:SetPoint("CENTER", frame, "CENTER", 0, 0)
        if type(lane.frame.EnableMouse) == "function" then
            lane.frame:EnableMouse(false)
        end
        ring.lanes[#ring.lanes + 1] = lane
        ring.byKey[spec.key] = lane
    end
    ring.widget = DyresToolkit.CreateWidget({addon = "DyresToolkit", key = WIDGET_KEY, title = WIDGET_TITLE,
        frame = frame, store = store, width = 2 * MIN_RADIUS, height = 2 * MIN_RADIUS, point = DEFAULT_PLACE,
        sizes = {scale = true}, mouse = "unlocked", onUnlock = Unlock})
    Layout()
    return ring.widget
end

local LaneMethods = {}

-- On (true) from the AddOn's settings: the lane takes room. Never call it
-- for an arc showing or hiding in a fight.
function LaneMethods.SetActive(lane, on)
    on = on == true
    if lane.active == on then
        return true
    end
    lane.active = on
    return Relayout()
end

-- callback(unlocked): the frames were unlocked or locked (show samples).
function LaneMethods.OnUnlock(lane, callback)
    if type(callback) == "function" then
        lane.onUnlock[#lane.onUnlock + 1] = callback
    end
end

function LaneMethods.Scale(lane)
    return lane.scale
end

-- The lane by key ("counter", "shields", "procs"), else nil. opts.adopt =
-- {position, scale}: the ring takes them once, while it has no place yet
-- (the proc arcs' saved place and size).
function DyresToolkit.ArcLane(key, opts)
    local widget = Ring()
    local lane = ring.byKey[key]
    if not lane then
        return nil
    end
    local adopt = type(opts) == "table" and opts.adopt
    local store = Store()
    if type(adopt) == "table" and not store.adopted and store.position == nil then
        store.adopted = true
        if type(adopt.position) == "table" then
            store.position = Copy(adopt.position)
        end
        if type(adopt.scale) == "number" then
            store.scale = adopt.scale
        end
        DyresToolkit.ReapplyWidgets("DyresToolkit")
    end
    if not lane.methods then
        lane.methods = true
        for name, method in pairs(LaneMethods) do
            lane[name] = method
        end
    end
    return lane, widget
end

function DyresToolkit.ArcRingWidget()
    return Ring()
end

-- The ring's size row and Reset, on an AddOn's page (each page its own
-- setting name: Blizzard refuses a variable twice). opts: owner (a short
-- name for this page's row, such as "DBR_PROCS"), variable, modify, watch.
function DyresToolkit.AddArcRingSettings(category, layout, opts)
    opts = type(opts) == "table" and opts or {}
    local owner = (type(opts.owner) == "string" and opts.owner or "ROW"):upper():gsub("[^%w_]", "_")
    return DyresToolkit.AddWidgetSettings(category, layout, Ring(), {
        labels = {scale = "Arc size"},
        tooltips = {scale = "How big all the arcs around your character are."},
        resetName = "Arcs",
        resetTooltip = "Puts the arcs around your character back to their normal size.",
        variable = function(name)
            name = name .. "_" .. owner
            return type(opts.variable) == "function" and opts.variable(name) or name
        end,
        modify = opts.modify,
        watch = opts.watch,
    })
end

-- For tests and /dyre debug: each lane's key, on or off, and scale.
function DyresToolkit.ArcRingReport()
    Ring()
    local parts = {}
    for _, lane in ipairs(ring.lanes) do
        parts[#parts + 1] = lane.key .. (lane.active and " on" or " off") .. string.format(" x%.2f", lane.scale)
    end
    return table.concat(parts, ", ")
end
