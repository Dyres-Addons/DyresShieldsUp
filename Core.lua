local addonName, DSU = ...

-- Dyre's Shields Up: the one shield display for every class and every Dyre's
-- AddOn (a Priest in the author's group asked for it; Mage Tools Forever and
-- Warlock Tools Forever use it since 1.2.0 and 1.3.0). Shield.lua is the
-- display; this file adapts it: saved settings, the lock, slash commands, and
-- startup. The ring
-- is a Dyre's Toolkit widget (contract 2, author: "all the widget layout,
-- snapping, modifier key move rules, etc., centralized in Dyre's Tools"): the
-- toolkit places, drags, snaps, sizes from the center, outlines, and saves
-- it; DSU never moves or scales it. Without contract 2 DSU stays off.
local DEFAULT_TITLE = "Dyre's Shields Up"
local READY_MESSAGE = "  Ready. Type /dsu to open the settings."
local SLASH_KEY = "DYRESSHIELDSUP"
local PRIMARY_SLASH = "/dsu"
local BACKUP_SLASH = "/shieldsup"
local MAX_SLASH_ALIASES = 10
local TOOLKIT_CONTRACT = 2
local TOOLKIT_FUNCTIONS = {"RegisterAddOn", "RegisterSettingsCategory", "IsLocked", "SetLocked", "OpenSettings",
    "CreateWidget", "AddWidgetSettings"}
local TOOLKIT_MISSING = "Dyre's Shields Up needs Dyre's Toolkit 2.0 or later: install or update it from "
    .. "CurseForge. DSU stays off until then."
local WIDGET_KEY = "shield"
-- The ring's name on its outline in layout mode (the hint; Dyre, 2026-11-28:
-- "DSU: Shields would be better"). Toolkit 2.20.0 shows "DSU: Shields" and
-- moves the instructions to a tooltip; an older toolkit shows its prefix and
-- the hint, "Shields Up: Shields", with no "drag to move".
local WIDGET_NAME = "Shields"
-- The lockout timers' widget (Dyre, 2026-12-05: movable and sizable, as Dyre's
-- Buff Reminders' Righteous Fury reminder): its own place and size in the
-- shield settings, under keys of its own, so the ring's stay as they are.
local LOCKOUT_WIDGET_KEY = "lockouts"
local LOCKOUT_WIDGET_NAME = "Lockout timers"
local LOCKOUT_KEYS = {position = "lockoutPosition", scale = "lockoutScale"}
-- The default places before Shield.lua v17 moved them right of your
-- character (Dyre, 2026-12-08: "make these the defaults for new players").
-- The toolkit saves a place only when you drag, so a save made before then
-- with no place would move to the new default. SanitizeDB writes these old
-- places into such a save once (placesKept), as DDT 1.10.0 keeps its old
-- look; a new save gets the new places, and "Reset position" uses them too.
DSU.OLD_PLACES = {
    position = {point = "CENTER", relativePoint = "CENTER", x = 20, y = -20},
    lockoutPosition = {point = "CENTER", relativePoint = "CENTER", x = -200, y = -20},
}

local function CopyPlace(place)
    return {point = place.point, relativePoint = place.relativePoint, x = place.x, y = place.y}
end

-- The ring's default place on each side, in its own units: the toolkit's is the
-- right side's, the left mirrors it, and both sides have the screen's middle
-- between them.
local SIDE_SIGNS = {right = 1, left = -1, both = 0}

local function SideDefault(side)
    local place = CopyPlace(DSU.ShieldDisplay.DEFAULT_PLACE)
    place.x = place.x * SIDE_SIGNS[side]
    return place
end
-- Mage Tools Forever and Warlock Tools Forever drew this display before DSU
-- drew it for everyone (author-approved, 1.2.0): a character's first DSU login
-- copies its class's AddOn's shield settings once, so no layout resets. By
-- class, since both AddOns make a default shield table on every class.
local SETTINGS_SOURCES = {
    MAGE = {addon = "MageToolsForever", title = "Mage Tools Forever", saved = "MageToolsForeverDB"},
    WARLOCK = {addon = "WarlockToolsForever", title = "Warlock Tools Forever", saved = "WarlockToolsForeverDB"},
}
-- The same keys in all three (the shared display's Sanitize); not locked,
-- which is the toolkit's lock.
local COPIED_KEYS = {"enabled", "number", "breakSound", "breakSoundKey", "scale", "textScale", "iconScale",
    "position"}
DSU.available = false

function DSU.Report(message)
    DEFAULT_CHAT_FRAME:AddMessage("DSU: " .. tostring(message))
end

-- Reads TOC fields so the banner follows the packaged version; never gates operations.
local function Metadata(field)
    if type(C_AddOns) ~= "table" or type(C_AddOns.GetAddOnMetadata) ~= "function" then
        return nil
    end
    local value = C_AddOns.GetAddOnMetadata(addonName, field)
    if type(value) == "string" and value:find("%S") then
        return value
    end
end

-- Dyre's Toolkit 2.14.0's "Welcome messages at login" switch (account-wide).
-- Without ShowWelcome (an older toolkit, or none), the welcome lines show.
local function WelcomeOff()
    local toolkit = DyresToolkit
    return type(toolkit) == "table" and type(toolkit.ShowWelcome) == "function" and toolkit.ShowWelcome() == false
end

local function ReportLoaded(available)
    -- Only the welcome is skipped: with a problem, the banner stays above it.
    if available and WelcomeOff() then
        return
    end
    local banner = Metadata("Title") or DEFAULT_TITLE
    local version, author = Metadata("Version"), Metadata("Author")
    if version then
        banner = banner .. " " .. version
    end
    if author then
        banner = banner .. " by " .. author
    end
    DSU.Report(banner)
    if available then
        DSU.Report(READY_MESSAGE)
    end
end

-- Functions other runtime files must define. A mixed install of old and new
-- files otherwise fails silently, because the client hides Lua errors by default.
local REQUIRED_NAMESPACE = {"ParseCommand", "HandleCommand", "InitializeOptions", "OpenSettings",
    "CreateAuraContainer", "AuraEngineKind", "NoteProcsMoved", "AddProcsMovedRow"}
local REQUIRED_SHIELD = {"Initialize", "Sanitize", "Refresh", "ApplyBreakSound", "PreviewBreakSound",
    "SanitizeBreakSound", "SoundChoices", "SetupSoundMenu", "ResetPosition", "ReportDebug", "IsOwner",
    "OwnerAddOn"}

local function CheckInstalledFiles()
    local display = DSU.ShieldDisplay
    for _, name in ipairs(REQUIRED_SHIELD) do
        if type(display) ~= "table" or type(display[name]) ~= "function" then
            return false, "AddOn files are from different versions (missing Shield.lua " .. name
                .. "). Reinstall every Dyre's Shields Up file, then restart the client."
        end
    end
    for _, name in ipairs(REQUIRED_NAMESPACE) do
        if type(DSU[name]) ~= "function" then
            return false, "AddOn files are from different versions (missing " .. name
                .. "). Reinstall every Dyre's Shields Up file, then restart the client."
        end
    end
    return true
end

-- Per-character settings in DyresShieldsUpDB, repaired on load so a damaged
-- or older table can never break the AddOn. The shield component owns its
-- defaults, its lock included.
function DSU.SanitizeDB(db)
    db = type(db) == "table" and db or {}
    local oldSave = type(db.shield) == "table"
    if DSU.ShieldDisplay then
        db.shield = DSU.ShieldDisplay.Sanitize(db.shield)
        if not db.placesKept and oldSave then
            for key, place in pairs(DSU.OLD_PLACES) do
                db.shield[key] = db.shield[key] or CopyPlace(place)
            end
        end
        db.placesKept = true
        if db.shield.side ~= "right" and not db.shield.position then
            db.shield.position = SideDefault(db.shield.side)
        end
    end
    if type(db.migratedFrom) ~= "string" then
        db.migratedFrom = nil
    end
    -- DSU 1.4.x's proc data (Procs.lua, DSU.LEGACY_PROC_KEYS) is left as it
    -- is: Dyre's Buff Reminders 1.13.0 reads it once to import it.
    db.procsMovedNoted = db.procsMovedNoted == true or nil
    return db
end

-- Once per character, only when DSU had no saved settings here: the class's
-- AddOn's shield settings, read (never written) and repaired. Saved variables
-- of every enabled AddOn are loaded by PLAYER_LOGIN.
function DSU.CopyShieldSettings()
    if not DSU.newCharacter or DSU.db.migratedFrom or type(UnitClass) ~= "function" then
        return
    end
    local _, class = UnitClass("player")
    local source = SETTINGS_SOURCES[class]
    local saved = source and rawget(_G, source.saved)
    local shield = type(saved) == "table" and saved.shield
    if type(shield) ~= "table" then
        return
    end
    local copy = {}
    for _, key in ipairs(COPIED_KEYS) do
        copy[key] = shield[key]
    end
    -- That AddOn drew the ring at the old default place until you dragged it.
    copy.position = copy.position or CopyPlace(DSU.OLD_PLACES.position)
    -- Sanitize builds new tables, the position too, so the source stays as it is.
    DSU.db.shield = DSU.ShieldDisplay.Sanitize(copy)
    DSU.db.migratedFrom = source.addon
    DSU.Report("Copied your shield settings from " .. source.title .. ".")
end

-- Another AddOn can register the same slash command; the last one loaded wins.
-- Returns the other command key, or nil when /dsu is ours alone.
local function FindSlashConflict()
    for key in pairs(SlashCmdList) do
        if key ~= SLASH_KEY then
            for index = 1, MAX_SLASH_ALIASES do
                local alias = _G["SLASH_" .. key .. index]
                if type(alias) == "string" and alias:lower() == PRIMARY_SLASH then
                    return key
                end
            end
        end
    end
end

-- With Mage Tools Forever or Warlock Tools Forever also running, only one copy
-- of the display draws (Shield.lua elects it), and DSU's settings then do
-- nothing. Says so, and returns true, when another AddOn shows it.
function DSU.ShownElsewhere()
    if DSU.ShieldDisplay.IsOwner() then
        return false
    end
    DSU.Report(DSU.ShieldDisplay.ShownByText(DSU.ShieldDisplay.OwnerAddOn()))
    return true
end

function DSU.RefreshShield()
    DSU.UpdateLane()
    DSU.ShieldDisplay.Refresh()
    DSU.ShieldDisplay.ApplyBreakSound()
end

-- Dyre's Toolkit's arc ring (Toolkit 2.30.0, ARC_RING_VERSION 1; Dyre,
-- 2026-12-17: one place and one size for every arc around your character,
-- and DSU's shields in their own lane): the toolkit with it, else nil. With
-- an older toolkit, the ring stays DSU's own widget.
function DSU.ArcRingToolkit(toolkit)
    toolkit = toolkit or DSU.toolkit or DSU.Toolkit()
    if toolkit and toolkit.ARC_RING_VERSION == 1 and type(toolkit.ArcLane) == "function"
            and type(toolkit.AddArcRingSettings) == "function" then
        return toolkit
    end
end

-- The shields lane takes room in the ring while "Shield display" is on and
-- DSU draws the display: from the settings only, never as a shield comes or
-- goes. Any character can wear a shield another player cast, so no class or
-- spell decides it.
function DSU.UpdateLane()
    local lane = DSU.arcLane
    if lane then
        lane:SetActive(DSU.db.shield.enabled == true and DSU.ShieldDisplay.IsOwner())
    end
end

-- Dyre's Toolkit with the contract and functions DSU uses, else nil.
function DSU.Toolkit()
    local toolkit = rawget(_G, "DyresToolkit")
    if type(toolkit) ~= "table" or type(toolkit.RequireContract) ~= "function" then
        return nil
    end
    toolkit = toolkit.RequireContract(TOOLKIT_CONTRACT)
    if type(toolkit) ~= "table" then
        return nil
    end
    for _, name in ipairs(TOOLKIT_FUNCTIONS) do
        if type(toolkit[name]) ~= "function" then
            return nil
        end
    end
    return toolkit
end

-- One layout mode for every Dyre's AddOn: the toolkit says one line for all,
-- draws the outline, and calls the widget's onUnlock, which shows the sample.
function DSU.SetLocked(locked)
    DSU.toolkit.SetLocked(locked)
    DSU.ShownElsewhere()
end

-- The display hands its built ring over (Shield.lua's layout.adopt), and the
-- ring becomes a widget whose store is DSU's shield settings: the saved place
-- and size (keys position and scale) carry over as they are. No widget
-- opacity: the ring's inner frame fades with the secret absorb.
local function PartSize(label)
    local display = DSU.ShieldDisplay
    return {min = display.SCALE_MIN, max = display.SCALE_MAX, step = display.SCALE_STEP,
        default = display.DEFAULT_SCALE, label = label, percent = label ~= nil or nil}
end

local function AdoptRing(frame)
    local display = DSU.ShieldDisplay
    DSU.shieldWidget = DSU.toolkit.CreateWidget({
        addon = addonName,
        key = WIDGET_KEY,
        title = Metadata("Title") or DEFAULT_TITLE,
        hint = WIDGET_NAME,
        frame = frame,
        store = DSU.db.shield,
        width = display.SIZE,
        height = display.SIZE,
        -- Wider with a side on each end, so one outline holds the pair.
        measure = function() return display.FrameWidth(DSU.db.shield), display.SIZE end,
        point = display.DEFAULT_PLACE,
        -- The crescents' size, then the number's and the icon row's, which
        -- the display keeps apart from it (author-approved).
        sizes = {scale = PartSize(), textScale = PartSize("Text size"), iconScale = PartSize("Icon size")},
        sizeOrder = {"scale", "textScale", "iconScale"},
        onLayout = function() DSU.ShieldDisplay.Refresh() end,
        onUnlock = function(_, unlocked)
            DSU.db.shield.locked = not unlocked
            DSU.RefreshShield()
        end,
    })
end

-- Puts the ring's center at an offset from the screen's, in UIParent units, and
-- saves it as the toolkit does. The widget takes a new place from its store only
-- at creation and in ReapplyWidgets, which also sets up the lockout timers
-- again, so the ring (a plain frame, also in combat) is moved here.
local function MoveRing(x, y)
    local ring = DSU.shieldWidget
    local scale = ring:GetEffectiveScale() / UIParent:GetEffectiveScale()
    local place = {point = "CENTER", relativePoint = "BOTTOMLEFT", x = (UIParent:GetWidth() / 2 + x) / scale,
        y = (UIParent:GetHeight() / 2 + y) / scale}
    ring:ClearAllPoints()
    ring:SetPoint(place.point, UIParent, place.relativePoint, place.x, place.y)
    DSU.db.shield.position = place
end

-- The ring's center from the screen's, in UIParent units, and the ring's scale
-- there. Read from its anchor, as the toolkit does (Layout.lua Center): a
-- GetCenter call can make the client lay out Blizzard's frames inside ours
-- and taint them. Only a place saved some other way needs it.
local function RingOffset(ring)
    local scale = ring:GetEffectiveScale() / UIParent:GetEffectiveScale()
    local point, relative, relativePoint, x, y = ring:GetPoint(1)
    if point == "CENTER" and (relative == UIParent or relative == nil) and relativePoint == "CENTER" then
        return x * scale, y * scale, scale
    elseif point ~= "CENTER" or relative ~= UIParent or relativePoint ~= "BOTTOMLEFT" then
        x, y = ring:GetCenter()
    end
    return x * scale - UIParent:GetWidth() / 2, y * scale - UIParent:GetHeight() / 2, scale
end

-- The default place of the side shown; the other sides' kept places go.
local function ResetRing()
    local side = DSU.db.shield.side
    DSU.db.shield.places = nil
    DSU.shieldWidget:ResetPosition()
    if side ~= "right" then
        local place = SideDefault(side)
        local scale = DSU.shieldWidget:GetEffectiveScale() / UIParent:GetEffectiveScale()
        MoveRing(place.x * scale, place.y * scale)
    end
end

-- "Crescent side" (a player's request on CurseForge; right, left, or both,
-- Dyre, 2026-12-16): the display draws the side, and the ring moves there.
-- Each choice keeps its own place: the one you leave is saved in places and
-- comes back when you choose it again. The first time, left and right go to
-- the same spot across the screen's middle, unless the ring is on the wanted
-- side already (one you had dragged to the left stays there), and both go to
-- their default place. Offsets in UIParent units, so a size change in between
-- moves nothing.
function DSU.SetSide(side)
    local settings, ring = DSU.db.shield, DSU.shieldWidget
    local sign, old = SIDE_SIGNS[side], settings.side
    if not sign or old == side then
        return
    end
    settings.side = side
    -- No ring (another AddOn draws it, and the row is greyed): the place stays.
    if ring then
        local x, y, scale = RingOffset(ring)
        local places = settings.places or {}
        places[old] = {x = x, y = y}
        local place = places[side]
        local across = side ~= "both" and places[side == "left" and "right" or "left"]
        if not place and across then
            place = {x = across.x * sign < 0 and -across.x or across.x, y = across.y}
        elseif not place then
            local default = SideDefault(side)
            place = {x = default.x * scale, y = default.y * scale}
        end
        places[side] = nil
        settings.places = places
        MoveRing(place.x, place.y)
        -- The toolkit measures the ring again, from its center.
        ring:SetContentSize(DSU.ShieldDisplay.SIZE, DSU.ShieldDisplay.SIZE)
    end
    DSU.RefreshShield()
end

-- The shields lane's frame, for the display to draw in (Shield.lua's
-- layout.lane), once DSU draws the display. The first time, the ring takes a
-- place and size from the proc arcs or from here, whichever asks first: the
-- ring's center is your crescents' center, so the place moves by the half's
-- offset (none with both sides). Only a place you had saved; a ring that
-- never moved starts at its own default.
local function ArcLane()
    local settings, display = DSU.db.shield, DSU.ShieldDisplay
    local adopt
    if type(settings.position) == "table" then
        local position = CopyPlace(settings.position)
        if position.point == "CENTER" and type(position.x) == "number" then
            position.x = position.x - SIDE_SIGNS[settings.side] * display.LANE_OFFSET
        end
        adopt = {position = position, scale = settings.scale}
    end
    local lane, ring = DSU.toolkit.ArcLane("shields", adopt and {adopt = adopt} or nil)
    DSU.arcLane, DSU.arcRing = lane, ring
    lane:OnUnlock(function(unlocked)
        DSU.db.shield.locked = not unlocked
        DSU.RefreshShield()
    end)
    DSU.UpdateLane()
    return lane.frame
end

local function ReleaseLane()
    if DSU.arcLane then
        DSU.arcLane:SetActive(false)
    end
end

-- /dsu reset with the arc ring: the ring back to its place, and the timers.
local function ResetArcRing()
    if DSU.arcRing then
        DSU.arcRing:ResetPosition()
    end
end

-- The display hands over the lockout timers' frame too (layout.adoptLockouts).
-- Its onUnlock sets the lock as the ring's does, whichever the toolkit calls
-- first, and the display shows the sample.
local function AdoptLockouts(frame)
    local display = DSU.ShieldDisplay
    DSU.lockoutWidget = DSU.toolkit.CreateWidget({
        addon = addonName,
        key = LOCKOUT_WIDGET_KEY,
        title = LOCKOUT_WIDGET_NAME,
        hint = LOCKOUT_WIDGET_NAME,
        frame = frame,
        store = DSU.db.shield,
        keys = LOCKOUT_KEYS,
        width = display.LOCKOUT_WIDTH,
        height = display.LOCKOUT_HEIGHT,
        point = display.LOCKOUT_PLACE,
        sizes = {scale = PartSize()},
        onUnlock = function(_, unlocked)
            DSU.db.shield.locked = not unlocked
            DSU.ShieldDisplay.Refresh()
        end,
    })
end

local function ResetLockouts()
    DSU.lockoutWidget:ResetPosition()
end

-- Dyre's Toolkit Profile (Toolkit 2.10.0, Dyre: one profile per character
-- that holds "every setting for every Dyre addon"): DSU's part is
-- DyresShieldsUpDB, whose shield table holds every setting, the ring's place,
-- and its sizes. migratedFrom stays per character: it records this
-- character's one-time copy from MTF or WTF, not a setting. DSU 1.4.x's proc
-- data (procs, procIDs, procsWithSAO) stays per character too, since 1.5.0:
-- it is no longer a setting here, only what Dyre's Buff Reminders imports
-- from this character, so a profile copy never overwrites it. So is
-- procsMovedNoted, the one-time "moved" line.
local PROFILE_CHARACTER_KEYS = {"migratedFrom", "procIDs", "procs", "procsWithSAO", "procsMovedNoted"}

-- A copy or import was written into DyresShieldsUpDB in place: the lock is
-- the toolkit's, the ring's place and sizes come back through the toolkit,
-- and the display and its sound read the settings again.
function DSU.ApplyProfile()
    DSU.db.shield.locked = DSU.toolkit.IsLocked()
    if type(DSU.toolkit.ReapplyWidgets) == "function" then
        DSU.toolkit.ReapplyWidgets(addonName)
    end
    DSU.RefreshShield()
end

-- With a toolkit older than 2.10.0 nothing changes.
local function JoinProfile(toolkit)
    if type(toolkit.RegisterProfilePart) ~= "function" then
        return
    end
    toolkit.RegisterProfilePart({
        addon = addonName,
        title = Metadata("Title") or DEFAULT_TITLE,
        current = function() return DSU.db end,
        sanitize = function(settings) return DSU.SanitizeDB(settings) end,
        characterKeys = PROFILE_CHARACTER_KEYS,
        refresh = DSU.ApplyProfile,
    })
end

function DSU.Unlock()
    DSU.SetLocked(false)
end

function DSU.Lock()
    DSU.SetLocked(true)
end

-- A plain frame, so it moves back at once, also in combat.
function DSU.ResetPosition()
    DSU.ShieldDisplay.ResetPosition()
    if not DSU.ShownElsewhere() then
        DSU.Report("Shield display moved back to its default place.")
    end
end

function DSU.ReportShieldDebug()
    if type(DSU.ShieldDisplay) ~= "table" or type(DSU.ShieldDisplay.ReportDebug) ~= "function" then
        DSU.Report("debug_shield: Shield.lua is missing.")
        return
    end
    DSU.ShieldDisplay.ReportDebug(DSU.Report)
end

SLASH_DYRESSHIELDSUP1 = PRIMARY_SLASH
SLASH_DYRESSHIELDSUP2 = BACKUP_SLASH
SlashCmdList[SLASH_KEY] = function(message) DSU.HandleCommand(message) end

local function LoadDB()
    -- No saved settings: DSU has never run on this character.
    DSU.newCharacter = DyresShieldsUpDB == nil
    DyresShieldsUpDB = DSU.SanitizeDB(DyresShieldsUpDB)
    DSU.db = DyresShieldsUpDB
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(self, event, loadedName)
    if event == "ADDON_LOADED" then
        if loadedName == addonName then
            self:UnregisterEvent("ADDON_LOADED")
            LoadDB()
            -- Mage Tools Forever's and Warlock Tools Forever's Shield pages
            -- show DSU's shield settings (Toolkit 2.17.0); they build their
            -- pages at their own PLAYER_LOGIN, which can come before DSU's.
            if type(DSU.RegisterSettingsSection) == "function" then
                DSU.RegisterSettingsSection()
            end
        end
        return
    end
    self:UnregisterEvent("PLAYER_LOGIN")
    local available, message = CheckInstalledFiles()
    if available and not DSU.db then
        LoadDB()
    end
    DSU.available = available
    -- From here a host page's shield section knows whether DSU runs.
    DSU.loginDone = true
    ReportLoaded(available)
    local conflict = FindSlashConflict()
    if conflict then
        DSU.Report("Another AddOn (" .. conflict .. ") also uses " .. PRIMARY_SLASH
            .. ". Use " .. BACKUP_SLASH .. " instead.")
    end
    if not available then
        DSU.Report(message)
        return
    end
    -- Before the display reads its settings; also when DSU then stays off, so
    -- the copy is there once the toolkit is.
    DSU.CopyShieldSettings()
    -- Where the proc cues went (1.5.0), also when DSU then stays off.
    DSU.NoteProcsMoved()
    local toolkit = DSU.Toolkit()
    if not toolkit then
        DSU.available = false
        DSU.Report(TOOLKIT_MISSING)
        return
    end
    DSU.toolkit = toolkit
    -- After the settings copy from MTF or WTF and before the ring is built, so
    -- a profile part copied or imported while DSU was not loaded is written first.
    JoinProfile(toolkit)
    -- The toolkit's frames start locked at login; DSU's follow.
    DSU.db.shield.locked = toolkit.IsLocked()
    -- Any class: the display shows every absorb on you, and its icon row
    -- holds your own class's shields and the ones anyone can put on you.
    -- Called here rather than from each file's own PLAYER_LOGIN handler, so
    -- startup never depends on event handler order.
    -- With the arc ring the crescents draw in its shields lane, and DSU's own
    -- ring widget is not made; the lockout timers stay a widget of DSU's.
    local layout = {adopt = AdoptRing, resetPosition = ResetRing, adoptLockouts = AdoptLockouts,
        resetLockouts = ResetLockouts}
    if DSU.ArcRingToolkit(toolkit) then
        layout = {lane = ArcLane, release = ReleaseLane, resetPosition = ResetArcRing,
            adoptLockouts = AdoptLockouts, resetLockouts = ResetLockouts}
    end
    DSU.ShieldDisplay.Initialize({settings = function() return DSU.db.shield end, report = DSU.Report,
        layout = layout})
    DSU.InitializeOptions()
    toolkit.RegisterAddOn({addon = addonName, title = Metadata("Title") or DEFAULT_TITLE,
        openSettings = DSU.OpenSettings})
end)
