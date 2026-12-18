local addonName, DSU = ...

-- One settings page in Blizzard's vertical layout, with proxy settings that
-- read and write DyresShieldsUpDB.shield directly, under Dyre's Toolkit's
-- "Dyre's AddOns" (its own top-level page only if the toolkit offers none).
local TITLE = "Dyre's Shields Up"
local UNAVAILABLE = "The AddOn settings page is unavailable on this client. Use /dsu unlock, /dsu lock, "
    .. "and /dsu reset."

local REQUIRED_SETTINGS = {
    "RegisterVerticalLayoutCategory", "RegisterProxySetting", "RegisterAddOnCategory", "CreateCheckbox",
    "CreateSlider", "CreateSliderOptions", "CreateDropdown", "CreateControlTextContainer", "OpenToCategory",
}

-- The shield section's key, for Dyre's Toolkit's settings sections (2.17.0):
-- Mage Tools Forever's and Warlock Tools Forever's Shield pages show these
-- same rows and pass each change through to DSU (Dyre, 2026-11-26).
local SECTION_KEY = "shield"
-- The section's one name (Dyre, 2026-11-27: "the same name used consistently
-- everywhere"): its switch here, the title hosts read with
-- SettingsSectionTitle for their sub-page, and their top page's switch.
local SECTION_TITLE = "Shield display"
-- The ring's three sizes, in the widget's order, for a host page.
local SIZE_NAMES = {"scale", "textScale", "iconScale"}
local SIZE_LABELS = {scale = "Display size", textScale = "Text size", iconScale = "Icon size"}
local SIZE_TOOLTIPS = {
    scale = "How big the crescents are.",
    textScale = "How big the absorb number is.",
    iconScale = "How big the icons under the number are.",
}
local SIDE_LABELS = {right = "Right", left = "Left", both = "Both"}
local RESET_TOOLTIP = "Puts the crescents, the number, and the icons back to their normal size."
-- With Dyre's Toolkit's arc ring, its "Arc size" row sizes the crescents, so
-- DSU's own rows size the number and the icons only.
local LANE_SIZE_NAMES = {"textScale", "iconScale"}
local LANE_RESET_TOOLTIP = "Puts the number and the icons back to their normal size."
-- The arc ring's row on DSU's page: its own setting name (each page needs one).
local ARC_RING_OWNER = "DSU"
local LOCKOUT_SIZE_LABEL = "Timer size"
-- The toolkit's names for the ring widget's size settings (Widgets.lua
-- VariableName: DYRE_<ADDON>_<KEY>_<NAME>, upper case).
local WIDGET_VARIABLE = "DYRE_DYRESSHIELDSUP_SHIELD_"

local category

local function HasSettingsAPI()
    if type(Settings) ~= "table" or type(Settings.VarType) ~= "table" then
        return false
    end
    for _, name in ipairs(REQUIRED_SETTINGS) do
        if type(Settings[name]) ~= "function" then
            return false
        end
    end
    return true
end

local function Proxy(page, variable, variableType, name, default, getValue, setValue)
    return Settings.RegisterProxySetting(page, variable, variableType, name, default, getValue, setValue)
end

-- A checkbox for one saved shield flag.
local function Flag(page, variable, name, key, default, tooltip)
    local setting = Proxy(page, variable, Settings.VarType.Boolean, name, default,
        function() return DSU.db.shield[key] end,
        function(value)
            DSU.db.shield[key] = value == true
            DSU.RefreshShield()
        end)
    return Settings.CreateCheckbox(page, setting, tooltip)
end

local function SliderOptions(minValue, maxValue, step, format)
    local options = Settings.CreateSliderOptions(minValue, maxValue, step)
    if type(MinimalSliderWithSteppersMixin) == "table" and type(options.SetLabelFormatter) == "function" then
        -- The value shows the % sign, so the label has none (as the toolkit's sliders).
        options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right,
            function(value) return string.format(format or "%d%%", value) end)
    end
    return options
end

-- The shield display draws in one AddOn only (Shield.lua's election); in the
-- others its settings do nothing, so they are greyed out (author-approved) with
-- a note naming the AddOn that draws it. Checked each time the page shows.
local function ShieldOwnerNote(display)
    if display.IsOwner() then
        return ""
    end
    return " " .. display.ShownByText(display.OwnerAddOn())
end

-- Whether a row can be changed: DSU draws the ring, and every switch above
-- the row is on (Dyre, 2026-11-27: "when the top-level is off, the settings
-- that are controlling a disabled feature should be disabled too"). The whole
-- chain is checked, also on a host's sub-page where "Shield display" itself
-- is on the host's top page.
local function Allowed(display, switches)
    if not display.IsOwner() then
        return false
    end
    for _, key in ipairs(switches or {}) do
        if not DSU.db.shield[key] then
            return false
        end
    end
    return true
end

-- Blizzard checks a row's modify predicates again only when its direct
-- parent's setting changes (Blizzard_SettingControls.lua 297-302), so each
-- greyed row also watches its switches' variables (Toolkit 2.17.0's
-- WatchSettings, the initializer's own AddEvaluateStateCVar): it greys the
-- moment a switch is clicked, not only when the page draws again.
local function Watch(initializer, variables)
    local toolkit = DSU.toolkit or DSU.Toolkit()
    if variables and toolkit and type(toolkit.WatchSettings) == "function" then
        toolkit.WatchSettings(initializer, variables)
    end
    return initializer
end

local function GreyUnlessOwner(initializer, display, switches, watch)
    if type(initializer) == "table" and type(initializer.AddModifyPredicate) == "function" then
        initializer:AddModifyPredicate(function() return Allowed(display, switches) end)
    end
    return Watch(initializer, watch)
end

-- The switches above each kind of row.
local UNDER_DISPLAY = {"enabled"}
local UNDER_SOUND = {"enabled", "breakSound"}
local UNDER_ICONS = {"enabled", "icons"}
local UNDER_LOCKOUT = {"enabled", "lockout"}

-- The gold default mark, as on the toolkit's own sliders (2.2.0).
local function AddDefaultTick(slider, display)
    local toolkit = DSU.toolkit or DSU.Toolkit()
    if toolkit and type(toolkit.AddDefaultTick) == "function" then
        toolkit.AddDefaultTick(slider,
            {min = display.SCALE_MIN, max = display.SCALE_MAX, default = display.DEFAULT_SCALE})
    end
end

-- One size of the ring, through its widget when it is built (the widget
-- clamps, saves, and applies), else straight into the saved settings: a host
-- page can draw before DSU's own PLAYER_LOGIN builds the ring.
local function GetSize(name)
    local widget = DSU.shieldWidget
    if widget then
        return widget:GetSetting(name)
    end
    return DSU.db.shield[name]
end

local function SetSize(name, value)
    local widget = DSU.shieldWidget
    if widget then
        widget:SetSetting(name, value)
    else
        DSU.db.shield[name] = DSU.ShieldDisplay.SanitizeScale(value)
    end
    DSU.RefreshShield()
end

-- The Reset size row's name on a host page (Dyre, 2026-11-27: one name per
-- section, as WTF's Crowd Control page): "Shield display" with a toolkit
-- that can rename the row (WIDGET_RESET_NAME); else the AddOn's title, as
-- the toolkit's own row says.
local function HostResetName(toolkit)
    if toolkit and toolkit.WIDGET_RESET_NAME then
        return SECTION_TITLE
    end
    return TITLE
end

-- The three size sliders and "Reset size" on a host page drawn before DSU's
-- PLAYER_LOGIN has made the ring a widget, or with a toolkit whose
-- AddWidgetSettings cannot rename its variables (sections version 1). The
-- variables are the widget's own names through ctx.variable, as the
-- toolkit's would be, on the same saved sizes.
local function AddHostSizes(page, layout, ctx, display, note, watch, watchIcons, names, resetTooltip)
    names = names or SIZE_NAMES
    local variables = {}
    for _, name in ipairs(names) do
        local variable = ctx.variable(WIDGET_VARIABLE .. name:upper())
        variables[#variables + 1] = variable
        local setting = Proxy(page, variable, Settings.VarType.Number, SIZE_LABELS[name], display.DEFAULT_SCALE,
            function() return GetSize(name) end,
            function(value) SetSize(name, value) end)
        local icons = name == "iconScale"
        local slider = GreyUnlessOwner(Settings.CreateSlider(page, setting,
            SliderOptions(display.SCALE_MIN, display.SCALE_MAX, display.SCALE_STEP), SIZE_TOOLTIPS[name] .. note),
            display, icons and UNDER_ICONS or UNDER_DISPLAY, icons and watchIcons or watch)
        AddDefaultTick(slider, display)
    end
    if type(CreateSettingsButtonInitializer) == "function" and type(layout) == "table"
            and type(layout.AddInitializer) == "function" then
        local reset = GreyUnlessOwner(CreateSettingsButtonInitializer(HostResetName(DSU.toolkit or DSU.Toolkit()),
                "Reset size", function()
            for _, name in ipairs(names) do
                SetSize(name, display.DEFAULT_SCALE)
            end
            for _, variable in ipairs(variables) do
                Settings.NotifyUpdate(variable)
            end
        end, resetTooltip or RESET_TOOLTIP, true), display, UNDER_DISPLAY, watch)
        -- A greyed button row keeps a gold label on Forever while checkbox
        -- and slider rows grey theirs; the toolkit greys it too (2.17.0).
        local toolkit = DSU.toolkit or DSU.Toolkit()
        if toolkit and type(toolkit.GreyButtonLabel) == "function" then
            toolkit.GreyButtonLabel(reset)
        end
        layout:AddInitializer(reset)
    end
end

-- Icon size greys with "Show shield icons" (lead, 2026-11-28). The
-- toolkit's AddWidgetSettings gives every slider one predicate, so DSU finds
-- its Icon size row in the page's layout (the client's public
-- GetInitializers; Settings.CreateSlider adds each row there) by its
-- variable and adds the switch's predicate and watch to that row only.
local function GreyIconSize(layout, variable, display, watchIcons)
    if type(layout) ~= "table" or type(layout.GetInitializers) ~= "function" then
        return
    end
    for _, initializer in ipairs(layout:GetInitializers() or {}) do
        local setting = type(initializer) == "table" and type(initializer.GetSetting) == "function"
            and initializer:GetSetting()
        if type(setting) == "table" and type(setting.GetVariable) == "function"
                and setting:GetVariable() == variable then
            GreyUnlessOwner(initializer, display, UNDER_ICONS, watchIcons)
            return
        end
    end
end

-- Every shield-display setting, for DSU's own page and for a host's page
-- (ctx: Dyre's Toolkit's settings section context). Every variable is named
-- through ctx.variable. Settings are read only in get, set, and predicates,
-- since a host can build its page before DSU's PLAYER_LOGIN. The display is
-- the same for every class, so ctx.class and ctx.filter change nothing.
-- ctx.part (sections version 3; Dyre, 2026-11-27: "the top-level disable for
-- each section should be on the top-level MTF panel"): "master" is "Shield
-- display" alone, for a host's top page; "rest" is every other row, for the
-- host's Shield page; "all" (or none, before version 3) is both.
local function BuildShieldSection(page, layout, ctx)
    if not HasSettingsAPI() or type(DSU.db) ~= "table" or (DSU.loginDone and not DSU.available) then
        return false
    end
    local part = (ctx.part == "master" or ctx.part == "rest") and ctx.part or "all"
    local display = DSU.ShieldDisplay
    local V = ctx.variable
    local note = ShieldOwnerNote(display)
    -- The switches' variables on this host (on a host's Shield page,
    -- "Shield display" is on its top page, under the same prefix).
    local watchDisplay = {V("DSU_SHIELD_ENABLED")}
    local watchSound = {V("DSU_SHIELD_ENABLED"), V("DSU_SHIELD_BREAK_SOUND")}
    local watchIcons = {V("DSU_SHIELD_ENABLED"), V("DSU_SHIELD_ICONS")}
    if part ~= "rest" then
        GreyUnlessOwner(Flag(page, V("DSU_SHIELD_ENABLED"), SECTION_TITLE, "enabled", true,
            "A crescent beside your character that shows how much of your shield is left: full when it "
                .. "lands, empty when it breaks." .. note), display)
        if part == "master" then
            return true
        end
    end
    GreyUnlessOwner(Flag(page, V("DSU_SHIELD_NUMBER"), "Show the absorb amount", "number", true,
        "Show your remaining absorb as a number under the crescent." .. note), display, UNDER_DISPLAY, watchDisplay)
    -- The Seal of Fury minimum (Dyre, 2026-12-18): Paladins only; greyed for
    -- other classes, never hidden.
    local fury = Proxy(page, V("DSU_SHIELD_FURY_MINIMUM"), Settings.VarType.Number, "Seal of Fury minimum",
        display.DEFAULT_FURY_MINIMUM,
        function() return DSU.db.shield.furyMinimum end,
        function(value)
            DSU.db.shield.furyMinimum = display.SanitizeFuryMinimum(value)
            DSU.RefreshShield()
        end)
    local furyRow = GreyUnlessOwner(Settings.CreateSlider(page, fury,
        SliderOptions(display.FURY_MINIMUM_MIN, display.FURY_MINIMUM_MAX, display.FURY_MINIMUM_STEP, "%d"),
        "While Seal of Fury is up, hide shields smaller than this many points." .. note),
        display, UNDER_DISPLAY, watchDisplay)
    if type(furyRow) == "table" and type(furyRow.AddModifyPredicate) == "function" then
        furyRow:AddModifyPredicate(function()
            local _, class = UnitClass("player")
            return class == "PALADIN"
        end)
    end
    local soundSwitch = GreyUnlessOwner(Flag(page, V("DSU_SHIELD_BREAK_SOUND"), "Sound when a shield ends",
        "breakSound", false, "Play a sound when one of your shields ends or breaks, also in combat." .. note),
        display, UNDER_DISPLAY, watchDisplay)
    -- Which sound, under its switch (author-approved: a default you can change).
    local sound = Proxy(page, V("DSU_SHIELD_BREAK_SOUND_CHOICE"), Settings.VarType.String, "Sound",
        display.DEFAULT_BREAK_SOUND,
        function() return DSU.db.shield.breakSoundKey end,
        function(value)
            DSU.db.shield.breakSoundKey = display.SanitizeBreakSound(value)
            DSU.RefreshShield()
            display.PreviewBreakSound()
        end)
    -- The sounds come from Dyre's Sounds; without it the list is empty.
    local dropdown = Settings.CreateDropdown(page, sound, display.SoundChoices,
        "The sound to play when a shield ends. If the list is empty, install "
            .. "Dyre's Sounds." .. note)
    display.SetupSoundMenu(dropdown)
    GreyUnlessOwner(dropdown, display, UNDER_SOUND, watchSound)
    -- Its switch is always on the same page; the predicate above also checks
    -- "Shield display", which can be on another page.
    if type(dropdown.SetParentInitializer) == "function" then
        dropdown:SetParentInitializer(soundSwitch, function() return DSU.db.shield.breakSound end)
    end
    -- A player's request on CurseForge; three choices (Dyre, 2026-12-16).
    local side = Proxy(page, V("DSU_SHIELD_SIDE"), Settings.VarType.String, "Crescent side", display.DEFAULT_SIDE,
        function() return DSU.db.shield.side end,
        function(value) DSU.SetSide(value) end)
    GreyUnlessOwner(Settings.CreateDropdown(page, side, function()
        local choices = Settings.CreateControlTextContainer()
        for _, key in ipairs(display.SIDES) do
            choices:Add(key, SIDE_LABELS[key])
        end
        return choices:GetData()
    end, "Which side of your character the crescents are on." .. note), display, UNDER_DISPLAY, watchDisplay)
    -- Right above the sizes, so it sits by Icon size (a CurseForge player's
    -- request; Dyre, 2026-11-28: "I agree with this one").
    GreyUnlessOwner(Flag(page, V("DSU_SHIELD_ICONS"), "Show shield icons", "icons", true,
        "Shows the icon of each shield under the crescent." .. note), display, UNDER_DISPLAY, watchDisplay)
    -- The Weakened Soul and Forbearance timers (a player's request; Dyre,
    -- 2026-12-05): their own frame, with a switch for it, and under it one
    -- for your target on the top line and one for the group rows. Greyed,
    -- not hidden, until you know a spell that puts one on (family rule), so
    -- no class decides whether the rows are there.
    local lockoutRow = GreyUnlessOwner(Flag(page, V("DSU_SHIELD_LOCKOUT"), "Weakened Soul and Forbearance",
        "lockout", true, "Shows a timer for how long until you can cast Power Word: Shield (Priest) or "
            .. "your bubbles (Paladin) on yourself again." .. note), display, UNDER_DISPLAY, watchDisplay)
    local underLockout = {V("DSU_SHIELD_ENABLED"), V("DSU_SHIELD_LOCKOUT")}
    local targetRow = GreyUnlessOwner(Flag(page, V("DSU_SHIELD_LOCKOUT_TARGET"), "Also on your target",
        "lockoutTarget", true, "When your friendly target has one, the big timer shows theirs instead of "
            .. "yours." .. note), display, UNDER_LOCKOUT, underLockout)
    local groupRow = GreyUnlessOwner(Flag(page, V("DSU_SHIELD_LOCKOUT_GROUP"), "Group members",
        "lockoutGroup", true, "Lists everyone else who has one under the big timer, soonest first."
            .. note), display, UNDER_LOCKOUT, underLockout)
    for _, row in ipairs({lockoutRow, targetRow, groupRow}) do
        if type(row) == "table" and type(row.AddModifyPredicate) == "function"
                and type(display.KnowsLockout) == "function" then
            row:AddModifyPredicate(function() return display.KnowsLockout() end)
        end
    end
    for _, row in ipairs({targetRow, groupRow}) do
        if type(row.SetParentInitializer) == "function" then
            row:SetParentInitializer(lockoutRow, function() return DSU.db.shield.lockout end)
        end
    end
    local toolkit = DSU.toolkit or DSU.Toolkit()
    local renames = toolkit and type(toolkit.SETTINGS_SECTIONS_VERSION) == "number"
        and toolkit.SETTINGS_SECTIONS_VERSION >= 2
    local arcRing = DSU.ArcRingToolkit(toolkit)
    if arcRing then
        -- The crescents are in the arc ring: its one size for every arc
        -- around your character (also on a host page, with the host's prefix),
        -- then the number's and the icons' sizes, DSU's own.
        arcRing.AddArcRingSettings(page, layout, {
            owner = ARC_RING_OWNER,
            variable = not ctx.own and ctx.variable or nil,
            modify = function() return Allowed(display, UNDER_DISPLAY) end,
            watch = watchDisplay,
        })
        AddHostSizes(page, layout, ctx, display, note, watchDisplay, watchIcons, LANE_SIZE_NAMES,
            LANE_RESET_TOOLTIP)
    elseif DSU.shieldWidget and (ctx.own or renames) then
        -- The ring is a widget: the toolkit's size sliders (from the center,
        -- with their default marks) and "Reset size"; on a host page with
        -- the host's prefix (opts.variable, sections version 2) and the
        -- section's name on the Reset row (opts.resetName; an older toolkit
        -- ignores it and names the row "Dyre's Shields Up").
        toolkit.AddWidgetSettings(page, layout, DSU.shieldWidget, {
            labels = {scale = SIZE_LABELS.scale},
            tooltips = SIZE_TOOLTIPS,
            resetTooltip = RESET_TOOLTIP,
            resetName = not ctx.own and SECTION_TITLE or nil,
            variable = not ctx.own and ctx.variable or nil,
            -- Sections version 3; an older toolkit ignores it.
            modify = function() return Allowed(display, UNDER_DISPLAY) end,
            watch = watchDisplay,
        })
        local iconVariable = WIDGET_VARIABLE .. "ICONSCALE"
        -- The toolkit's row already watches "Shield display".
        GreyIconSize(layout, ctx.own and iconVariable or V(iconVariable), display, {V("DSU_SHIELD_ICONS")})
    elseif not ctx.own then
        AddHostSizes(page, layout, ctx, display, note, watchDisplay, watchIcons)
    else
        -- Another AddOn draws the ring, so this only keeps the saved size.
        local scale = Proxy(page, V("DSU_SHIELD_SCALE"), Settings.VarType.Number, SIZE_LABELS.scale,
            display.DEFAULT_SCALE,
            function() return DSU.db.shield.scale end,
            function(value)
                DSU.db.shield.scale = display.SanitizeScale(value)
                DSU.RefreshShield()
            end)
        local slider = GreyUnlessOwner(Settings.CreateSlider(page, scale,
            SliderOptions(display.SCALE_MIN, display.SCALE_MAX, display.SCALE_STEP),
            SIZE_TOOLTIPS.scale .. note), display, UNDER_DISPLAY, watchDisplay)
        AddDefaultTick(slider, display)
    end
    -- The lockout timers' size, on DSU's own page only: only a Priest or a
    -- Paladin has them, and the host pages are Mage Tools Forever's and
    -- Warlock Tools Forever's.
    if ctx.own and DSU.lockoutWidget and toolkit then
        toolkit.AddWidgetSettings(page, layout, DSU.lockoutWidget, {
            labels = {scale = LOCKOUT_SIZE_LABEL},
            tooltips = {scale = "How big the Weakened Soul and Forbearance timers are."},
            resetTooltip = "Puts the timers back to their normal size.",
            modify = function()
                return Allowed(display, UNDER_LOCKOUT) and type(display.KnowsLockout) == "function"
                    and display.KnowsLockout()
            end,
            watch = {V("DSU_SHIELD_ENABLED"), V("DSU_SHIELD_LOCKOUT")},
        })
    end
    return true
end

-- The toolkit with settings sections (2.17.0), else nil: with an older
-- toolkit, DSU's page stays as it was and MTF and WTF keep their link to it.
local function SectionToolkit()
    local toolkit = DSU.Toolkit()
    if toolkit and type(toolkit.SETTINGS_SECTIONS_VERSION) == "number" and toolkit.SETTINGS_SECTIONS_VERSION >= 1
            and type(toolkit.RegisterSettingsSection) == "function"
            and type(toolkit.OwnSettingsContext) == "function" then
        return toolkit
    end
end

-- From Core at ADDON_LOADED, after the saved settings are repaired: a host
-- builds its page at its own PLAYER_LOGIN, which can come before DSU's.
function DSU.RegisterSettingsSection()
    local toolkit = SectionToolkit()
    if not toolkit then
        return false
    end
    return toolkit.RegisterSettingsSection({addon = addonName, key = SECTION_KEY, title = SECTION_TITLE,
        build = BuildShieldSection}) == true
end

function DSU.InitializeOptions()
    if not HasSettingsAPI() then
        return
    end
    local display = DSU.ShieldDisplay
    local nested, layout = DSU.toolkit.RegisterSettingsCategory(TITLE)
    category = nested or Settings.RegisterVerticalLayoutCategory(TITLE)
    -- The same builder as on a host page, with the variables as named.
    local toolkit = SectionToolkit()
    local ctx = toolkit and toolkit.OwnSettingsContext(addonName, SECTION_KEY)
        or {own = true, owner = addonName, host = addonName, key = SECTION_KEY,
            variable = function(name) return name end}
    BuildShieldSection(category, layout, ctx)
    -- Proc cues moved to Dyre's Buff Reminders (1.5.0): a link to its page.
    DSU.AddProcsMovedRow(category, layout)
    -- A page under the toolkit's home is registered with it, and the toolkit's
    -- "Unlock frames" switch there unlocks every Dyre's AddOn (author-approved:
    -- no unlock switch of DSU's own then).
    if nested then
        return
    end
    local unlocked = Proxy(category, "DSU_UNLOCKED", Settings.VarType.Boolean, "Unlock to move it", false,
        function() return not DSU.db.shield.locked end,
        function(value) DSU.SetLocked(value ~= true) end)
    GreyUnlessOwner(Settings.CreateCheckbox(category, unlocked,
        "Show the whole display so you can drag it; untick to lock it." .. ShieldOwnerNote(display)), display)
    Settings.RegisterAddOnCategory(category)
end

function DSU.OpenSettings()
    if not category then
        DSU.Report(UNAVAILABLE)
        return
    end
    DSU.ShownElsewhere()
    -- The toolkit's opener says so in combat instead.
    DSU.toolkit.OpenSettings(category)
end
