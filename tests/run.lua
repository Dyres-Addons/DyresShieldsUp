-- Run from the repository root: lua tests/run.lua
-- These mocks test AddOn logic, not Forever compatibility, protected actions,
-- secret-value behavior, layout, or taint.
-- Every test gets its own globals, clock, event frames, and namespace.
if _VERSION ~= "Lua 5.1" then
    io.stderr:write("This suite requires Lua 5.1; found " .. tostring(_VERSION) .. "\n")
    os.exit(1)
end

local tests = {}
local function test(name, body)
    tests[#tests + 1] = {name = name, body = body}
end
local function equal(actual, expected, context)
    if actual ~= expected then
        error((context or "value") .. ": expected " .. tostring(expected)
            .. ", got " .. tostring(actual), 2)
    end
end
local function contains(actual, fragment, context)
    if type(actual) ~= "string" or not actual:find(fragment, 1, true) then
        error((context or "text") .. ": expected text containing " .. fragment
            .. ", got " .. tostring(actual), 2)
    end
end

local ADDON = "DyresShieldsUp"
local RUNTIME_FILES = {"Commands.lua", "Core.lua", "AuraEngine.lua", "Shield.lua", "Procs.lua", "Options.lua"}
-- Dyre's Toolkit's runtime files, without the minimap (it needs the embedded
-- libraries): the real toolkit from ../DyresToolkit when that checkout is
-- there, else the copy in tests/toolkit (as in CI, which has only this repo).
-- In the toolkit's TOC order; the arc ring (Toolkit 2.30.0) and the
-- OutOfCombat queue it uses (Macros.lua) load when the folder has them.
local TOOLKIT_FILES = {"Core.lua", "Layout.lua", "Widgets.lua", "Settings.lua", "Profiles.lua", "ArcRing.lua",
    "Macros.lua"}
local TOOLKIT_OPTIONAL = {["ArcRing.lua"] = true, ["Macros.lua"] = true}
local function ToolkitFolder()
    local probe = io.open("../DyresToolkit/Core.lua", "rb")
    if probe then
        probe:close()
        return "../DyresToolkit/"
    end
    return "tests/toolkit/"
end
local TOOLKIT_FOLDER = ToolkitFolder()
print("Dyre's Toolkit from " .. TOOLKIT_FOLDER)
local WIDGET_SCALE = "DYRE_DYRESSHIELDSUP_SHIELD_SCALE"
local PAGE = "Shields Up"
local SPELLS = {
    [11426] = "Ice Barrier", [13031] = "Ice Barrier", [1463] = "Mana Shield", [543] = "Fire Ward",
    [6143] = "Frost Ward", [17] = "Power Word: Shield", [592] = "Power Word: Shield", [6229] = "Shadow Ward",
    [7812] = "Sacrifice", [642] = "Divine Shield", [498] = "Divine Protection",
    [1022] = "Blessing of Protection", [11958] = "Ice Block", [585] = "Smite", [25217] = "Power Word: Shield",
    [20163] = "Seal of Fury", [1311649] = "Seal of Fury", [6788] = "Weakened Soul",
    [25771] = "Forbearance", [1020] = "Divine Shield", [1311015] = "Templar's Bulwark",
}
local POWER_WORD_SHIELD, ICE_BARRIER, SMITE, SEAL_OF_FURY = 17, 11426, 585, 1311649
local WEAKENED_SOUL, FORBEARANCE, DIVINE_SHIELD, TEMPLARS_BULWARK = 6788, 25771, 642, 1311015

-- A secret stands in for the client's opaque combat values; tests mark them with
-- issecretvalue, and any comparison or concatenation with one raises an error.
local function secret()
    return setmetatable({}, {
        __eq = function() error("compared a secret value") end,
        __lt = function() error("compared a secret value") end,
        __le = function() error("compared a secret value") end,
        __concat = function() error("concatenated a secret value") end,
        __tostring = function() error("printed a secret value") end,
        __index = function() error("indexed a secret value") end,
    })
end

local function fixture(options)
    options = options or {}
    local state = {frames = {}, messages = {}, now = 100, combat = false, secrets = {}, settings = {},
        categories = {}, opened = nil, buffs = {}, debuffs = {}}
    local env = setmetatable({}, {__index = _G})
    env._G = env
    env.SlashCmdList = options.slashCmdList or {}
    for key, value in pairs(options.globals or {}) do env[key] = value end
    env.DEFAULT_CHAT_FRAME = {AddMessage = function(_, message)
        state.messages[#state.messages + 1] = message
    end}
    state.toc = {}
    for text in io.lines(ADDON .. ".toc") do
        local key, value = text:match("^##%s*([^:]+):%s*(.-)%s*$")
        if key then state.toc[key] = value end
    end
    env.C_AddOns = {GetAddOnMetadata = function(name, field)
        if name ~= ADDON then
            -- Another AddOn's title, for the note naming the AddOn that draws the ring.
            local titles = {MageToolsForever = "Mage Tools Forever", WarlockToolsForever = "Warlock Tools Forever"}
            return field == "Title" and titles[name] or nil
        end
        return state.toc[field] or ""
    end}
    env.UnitClass = function(unit)
        equal(unit, "player")
        local class = options.class or "PRIEST"
        return class:sub(1, 1) .. class:sub(2):lower(), class
    end
    -- The spells you know: a Priest knows Power Word: Shield unless options.known says otherwise.
    local class = options.class or "PRIEST"
    state.known = options.known or (class == "PRIEST" and {[POWER_WORD_SHIELD] = true})
        or (class == "PALADIN" and {[DIVINE_SHIELD] = true}) or {}
    env.IsPlayerSpell = function(spellID) return state.known[spellID] == true end
    env.GetTime = function() return state.now end
    -- The toolkit's profile key, "Name - Realm". state.group: your party or
    -- raid, {unit, name, realm, debuffs}; state.target: {friendly, name, realm}
    -- (named Bryn unless given).
    state.group = {}
    local function member(unit)
        for _, entry in ipairs(state.group) do
            if entry.unit == unit then return entry end
        end
    end
    state.member = member
    -- state.surname: the player's, as Forever gives it (UnitName's second value).
    env.UnitName = function(unit)
        if unit == "player" then return "Samara", state.surname end
        if unit == "target" and state.target then return state.target.name or "Bryn", state.target.realm end
        local entry = member(unit)
        if entry then return entry.name, entry.realm end
    end
    env.IsInRaid = function() return state.raid == true end
    env.GetNumGroupMembers = function() return #state.group > 0 and #state.group + 1 or 0 end
    env.GetRealmName = function() return "Forever" end
    env.InCombatLockdown = function() return state.combat end
    env.issecretvalue = function(value) return state.secrets[value] == true end
    env.C_Spell = {
        GetSpellName = function(id) if SPELLS[id] then return SPELLS[id] end end,
        GetSpellTexture = function(id) return 2000 + id end,
    }
    state.timers = {}
    env.C_Timer = {After = function(seconds, callback)
        state.timers[#state.timers + 1] = {at = state.now + seconds, callback = callback}
    end}
    function state.runTimers()
        local due = {}
        for index = #state.timers, 1, -1 do
            if state.timers[index].at <= state.now then
                due[#due + 1] = table.remove(state.timers, index)
            end
        end
        for _, timer in ipairs(due) do timer.callback() end
    end
    env.C_XMLUtil = {GetTemplateInfo = function(name)
        if name == "CustomAuraContainerTemplate" and not options.noAuraContainer and not options.classic then
            return {}
        end
    end}
    env.C_AddOns.IsAddOnLoaded = function(name) return state.loadedAddOns and state.loadedAddOns[name] end
    env.C_AddOns.LoadAddOn = function(name)
        state.loadedAddOns = state.loadedAddOns or {}
        state.loadedAddOns[name] = true
    end
    env.Enum = {StatusBarTimerDirection = {ElapsedTime = 0, RemainingTime = 1},
        AddOnRestrictionType = {Combat = 0, Encounter = 1, ChallengeMode = 2, PvPMatch = 3, Map = 4, Chat = 5},
        UnitAuraSoundTrigger = {Added = 0, ApplicationsIncreased = 1, Removed = 2}}
    -- state.pvp: an active battleground match; state.map: the Map restriction.
    env.C_RestrictedActions = {IsAddOnRestrictionActive = function(kind)
        return (kind == 1 and state.encounter == true) or (kind == 3 and state.pvp == true)
            or (kind == 4 and state.map == true)
    end}
    -- Absorbs: always secret, as the client's UnitGetTotalAbsorbs is.
    state.absorb = secret()
    state.secrets[state.absorb] = true
    -- Classic Era and Anniversary: no engine aura slots, aura reads by index (also
    -- in combat), and nothing secret. state.auras is the player's buffs.
    state.auras = {}
    state.harmful = {}
    if options.classic then
        options.noAuraContainer = true
        state.absorb = 0
        state.secrets = {}
    end
    state.targetDebuffs = {}
    env.UnitExists = function(unit)
        return unit == "player" or (unit == "target" and state.target ~= nil) or member(unit) ~= nil
    end
    env.UnitCanAssist = function(unit, other)
        equal(unit, "player")
        equal(other, "target")
        return state.target ~= nil and state.target.friendly == true
    end
    state.maxHealth = 1500
    env.UnitGetTotalAbsorbs = function(unit) equal(unit, "player") return state.absorb end
    env.UnitHealthMax = function(unit) equal(unit, "player") return state.maxHealth end
    env.AbbreviateNumbers = function(value) return {abbreviated = value} end
    env.PlaySoundFile = function(file, channel) state.played = {file = file, channel = channel} end
    -- Dyre's Sounds, faked with a few sounds of each kind (the library has its
    -- own suite); options.noSounds leaves it out.
    if not options.noSounds then
        local catalog = {
            fadingslow = {label = "Dyre's Picks: Fading slow disappear", file = "FadingSlowDisappear.mp3"},
            magical = {label = "Dyre's Picks: Magical disappear", file = "MagicalDisappear.mp3"},
            impspell = {label = "Imp: Spell chirp", id = 639156},
            talent = {label = "Interface: Talent ready"},
        }
        local order = {"fadingslow", "magical", "impspell", "talent"}
        local aliases = {effectmagical = "magical", pickmagical = "magical"}
        local library = {}
        function library.RequireContract(minimum)
            if minimum <= 1 then return library end
        end
        function library.Resolve(key)
            key = aliases[key] or key
            return catalog[key] and key or nil
        end
        function library.AuraSound(key)
            local sound = catalog[library.Resolve(key) or ""]
            if sound and sound.file then
                return {soundFileName = "Interface\\AddOns\\DyresSounds\\Sounds\\" .. sound.file}
            elseif sound and sound.id then
                return {soundFileID = sound.id}
            end
        end
        function library.Play(key)
            state.soundsPlayed = state.soundsPlayed or {}
            state.soundsPlayed[#state.soundsPlayed + 1] = key
        end
        function library.Choices(filter)
            return function()
                local list = {}
                for _, key in ipairs(order) do
                    if filter ~= "aura" or library.AuraSound(key) then
                        list[#list + 1] = {value = key, label = catalog[key].label}
                    end
                end
                return list
            end
        end
        function library.SetupMenu(initializer, filter) initializer.soundMenu = filter or "all" end
        env.DyresSounds = library
    end
    env.C_UnitAuras = {
        -- As in client, aura sound changes are refused during an encounter.
        AddAuraSound = function(trigger, info)
            if state.encounter then error("AddAuraSound during an encounter") end
            state.auraSoundCount = (state.auraSoundCount or 0) + 1
            state.auraSounds = state.auraSounds or {}
            state.auraSounds[state.auraSoundCount] = {trigger = trigger, info = info}
            return state.auraSoundCount
        end,
        RemoveAuraSound = function(id)
            if state.encounter then error("RemoveAuraSound during an encounter") end
            state.auraSounds[id] = nil
        end,
        -- As in client, AddOn code cannot read auras in combat.
        GetAuraDataBySpellName = function(unit, name, filter)
            equal(unit == "player" or unit == "target" or member(unit) ~= nil, true, "you, your target, or your group")
            equal(filter == "HELPFUL" or filter == "HARMFUL", true, "a buff or a debuff")
            if state.combat then error("Auras cannot be accessed when secret while tainted") end
            -- As in client (DBR 1.13.2, an encounter): nothing comes back under
            -- an aura restriction, though the buff is up.
            if state.encounter or state.pvp then return nil end
            if unit == "target" then
                equal(filter, "HARMFUL", "only the target's debuffs are read")
                return state.target and state.targetDebuffs[name]
            end
            if member(unit) then
                equal(filter, "HARMFUL", "only a group member's debuffs are read")
                return (member(unit).debuffs or {})[name]
            end
            if filter == "HARMFUL" then return state.debuffs[name] end
            return state.buffs[name]
        end,
    }
    if options.classic then
        -- Classic reads auras by index, also in combat.
        env.C_UnitAuras.GetAuraDataByIndex = function(unit, index, filter)
            if unit == "target" then
                equal(filter, "HARMFUL")
                return state.target and state.targetHarmful and state.targetHarmful[index]
            end
            equal(unit, "player")
            if filter == "HARMFUL" then return state.harmful[index] end
            equal(filter, "HELPFUL")
            return state.auras[index]
        end
        env.C_UnitAuras.AddAuraSound, env.C_UnitAuras.RemoveAuraSound = nil, nil
        -- Readable in combat too, from the same buffs.
        env.C_UnitAuras.GetAuraDataBySpellName = function(unit, name, filter)
            if unit == "target" then
                for _, aura in ipairs(state.target and state.targetHarmful or {}) do
                    if aura.name == name then return aura end
                end
                return nil
            end
            if member(unit) then return (member(unit).debuffs or {})[name] end
            equal(unit, "player")
            if filter == "HARMFUL" then
                for _, aura in ipairs(state.harmful) do
                    if aura.name == name then return aura end
                end
                return state.debuffs[name]
            end
            equal(filter, "HELPFUL")
            for _, aura in ipairs(state.auras) do
                if aura.name == name then return aura end
            end
            return state.buffs[name]
        end
        env.UnitGUID = function(unit) return unit == "player" and "Player-1" or nil end
        env.CombatLogGetCurrentEventInfo = function() return unpack(state.combatLog or {}) end
        env.C_DurationUtil = {CreateDuration = function()
            local duration = {}
            function duration:SetTimeFromEnd(ends, length) self.ends, self.length = ends, length end
            return duration
        end}
    end

    -- Settings: proxy settings with getters and setters, as the client builds them.
    if not options.noSettings then
        local function newCategory(name, parent)
            local category = {name = name, initializers = {}, parent = parent, buttons = {}}
            function category:GetID() return "id:" .. name end
            state.categories[name] = category
            return category
        end
        state.newCategory = newCategory
        local function initializer(category, setting, extra, tooltip)
            local object = {setting = setting, options = extra, tooltip = tooltip}
            function object:GetSetting() return self.setting end
            function object:SetParentInitializer(parent, predicate)
                self.parentInitializer, self.predicate = parent, predicate
            end
            object.modifyPredicates = {}
            function object:AddModifyPredicate(predicate)
                self.modifyPredicates[#self.modifyPredicates + 1] = predicate
            end
            -- The toolkit's AddDefaultTick wraps InitFrame (and saves its range).
            function object:InitFrame() end
            -- The variables whose change makes the row check its predicates again.
            object.evaluateVariables = {}
            function object:AddEvaluateStateCVar(variable)
                self.evaluateVariables[#self.evaluateVariables + 1] = variable
            end
            object.shownPredicates = {}
            function object:AddShownPredicate(predicate)
                self.shownPredicates[#self.shownPredicates + 1] = predicate
            end
            category.initializers[#category.initializers + 1] = object
            return object
        end
        env.CreateSettingsListSectionHeaderInitializer = function(name)
            local header = {header = name, shownPredicates = {}}
            function header:AddShownPredicate(predicate)
                self.shownPredicates[#self.shownPredicates + 1] = predicate
            end
            return header
        end
        env.MinimalSliderWithSteppersMixin = {Label = {Right = "right"}}
        env.Settings = {
            VarType = {Boolean = "boolean", Number = "number", String = "string"},
            RegisterVerticalLayoutCategory = function(name) return newCategory(name) end,
            -- Returns the page and its layout, as the client does.
            RegisterVerticalLayoutSubcategory = function(parent, name)
                local page = newCategory(name, parent)
                local layout = {}
                function layout:AddInitializer(button) page.buttons[#page.buttons + 1] = button end
                -- As the client's: Settings.CreateSlider and the others add their rows here.
                function layout:GetInitializers() return page.initializers end
                return page, layout
            end,
            NotifyUpdate = function() end,
            RegisterProxySetting = function(category, variable, variableType, name, default, getValue, setValue)
                equal(state.settings[variable], nil, "setting variables are unique")
                local setting = {category = category, variable = variable, type = variableType, name = name,
                    default = default}
                function setting:GetValue() return getValue() end
                function setting:GetVariable() return self.variable end
                function setting:SetValue(value) setValue(value) end
                state.settings[variable] = setting
                return setting
            end,
            RegisterAddOnCategory = function(category) state.registered = category end,
            CreateCheckbox = function(category, setting, tooltip)
                return initializer(category, setting, nil, tooltip)
            end,
            CreateSlider = function(category, setting, sliderOptions, tooltip)
                return initializer(category, setting, sliderOptions, tooltip)
            end,
            CreateSliderOptions = function(minValue, maxValue, step)
                local object = {minValue = minValue, maxValue = maxValue, step = step}
                function object:SetLabelFormatter(label, formatter) self.label, self.formatter = label, formatter end
                return object
            end,
            CreateControlTextContainer = function()
                local container = {data = {}}
                function container:Add(value, label) self.data[#self.data + 1] = {value = value, label = label} end
                function container:GetData() return self.data end
                return container
            end,
            CreateDropdown = function(category, setting, choices, tooltip)
                local object = initializer(category, setting, nil, tooltip)
                object.choices = choices
                return object
            end,
            OpenToCategory = function(id) state.opened = id end,
        }
    end

    local function widget(kind, name, parent, template)
        local object = {kind = kind, name = name, parent = parent, template = template, events = {},
            unitEvents = {}, scripts = {}, points = {}, shown = true, text = "", children = {}}
        if parent and parent.children then parent.children[#parent.children + 1] = object end
        function object:SetBackdropBorderColor(...) self.backdropBorder = {...} end
        function object:SetBackdrop(backdrop) self.backdrop = backdrop end
        function object:SetStatusBarColor(...) self.barColor = {...} end
        function object:SetMinMaxValues(minValue, maxValue) self.minValue, self.maxValue = minValue, maxValue end
        function object:SetStatusBarTexture(texture) self.statusBarTexture = texture end
        function object:SetValue(value) self.value = value end
        function object:SetTimerDuration(duration, interpolation, direction)
            self.timer = {duration = duration, interpolation = interpolation, direction = direction}
        end
        function object:GetStatusBarTexture()
            self.fill = self.fill or widget("Texture", nil, self)
            return self.fill
        end
        function object:SetOrientation(value) self.orientation = value end
        function object:SetClipsChildren(value) self.clips = value end
        function object:EnableMouse(value) self.mouse = value == true end
        function object:SetAlpha(value) self.alpha = value end
        function object:GetAlpha() return self.alpha or 1 end
        function object:SetScale(value) self.scale = value end
        function object:GetScale() return self.scale or 1 end
        function object:GetEffectiveScale()
            local parentScale = 1
            if self.parent and self.parent.GetEffectiveScale then parentScale = self.parent:GetEffectiveScale() end
            return (self.scale or 1) * parentScale
        end
        function object:SetSize(width, height) self.width, self.height = width, height end
        function object:GetWidth() return self.width or 0 end
        function object:GetHeight() return self.height or 0 end
        function object:GetNumPoints() return #self.points end
        -- As in client, in the frame's own units; nothing while unplaced.
        function object:GetCenter()
            if self ~= env.UIParent and #self.points == 0 then return end
            local x, y = state.absCenter(self)
            local scale = self:GetEffectiveScale()
            return x / scale, y / scale
        end
        function object:IsProtected() return false end
        function object:SetShown(value)
            if value then self:Show() else self:Hide() end
        end
        function object:RegisterEvent(event)
            -- As on Forever; Classic allows it.
            if event == "COMBAT_LOG_EVENT_UNFILTERED" and not options.classic then
                error("COMBAT_LOG_EVENT_UNFILTERED is restricted")
            end
            self.events[event] = true
        end
        function object:RegisterUnitEvent(event, ...)
            self.unitEvents[event] = {}
            for _, unit in ipairs({...}) do self.unitEvents[event][unit] = true end
        end
        function object:UnregisterEvent(event) self.events[event] = nil end
        function object:UnregisterAllEvents() self.events, self.unitEvents = {}, {} end
        function object:SetScript(script, callback) self.scripts[script] = callback end
        function object:Show() self.shown = true end
        function object:Hide() self.shown = false end
        function object:IsShown() return self.shown end
        function object:SetPoint(...) self.points[#self.points + 1] = {...} end
        function object:ClearAllPoints() self.points = {} end
        function object:GetPoint()
            -- As in client, a frame with no points returns nothing.
            local point = self.points[#self.points]
            if not point then return end
            return point[1], point[2], point[3], point[4], point[5]
        end
        function object:StartMoving() self.moving = true end
        function object:StopMovingOrSizing() self.moving = false end
        function object:SetText(text) self.text = text end
        function object:GetText() return self.text end
        function object:SetTexture(texture) self.texture = texture end
        function object:CreateTexture() return widget("Texture", nil, self) end
        function object:CreateFontString() return widget("FontString", nil, self) end
        function object:AddAuraSlot(key, filter, slotOptions)
            self.slots = self.slots or {}
            -- As the lockout timer showed in client (Dyre, 2026-12-05): a slot
            -- added after the container has its unit is never drawn.
            if self.unit ~= nil then self.slotAfterUnit = true end
            local button = widget("Button", nil, self)
            button.display = {}
            function button:SetIcon(region) self.display.icon = region end
            function button:SetDurationCooldown(region) self.display.cooldown = region end
            function button:SetDurationBar(region, barOptions)
                self.display.bar, self.display.barOptions = region, barOptions
            end
            function button:SetMouseClickEnabled(value) self.clicks = value end
            slotOptions.initializeFrame(button)
            self.slots[#self.slots + 1] = {key = key, filter = filter, button = button,
                ids = slotOptions.candidateFilters.includeSpellIDs}
            return button
        end
        function object:SetAuraSlotCandidateFilters(key, filters)
            for _, slot in ipairs(self.slots or {}) do
                if slot.key == key then slot.ids = filters.includeSpellIDs end
            end
        end
        function object:SetHideCountdownNumbers(hide) self.hideNumbers = hide end
        function object:SetCooldown(start, duration) self.started, self.length = start, duration end
        function object:SetTexCoord() end
        function object:SetUnit(unit) self.unit = unit end
        function object:UpdateAllAuras() self.updates = (self.updates or 0) + 1 end
        -- Unknown methods (layout, colors, and so on) do nothing here.
        return setmetatable(object, {__index = function(_, key)
            if type(key) == "string" and key:match("^%u") then return function() end end
        end})
    end
    env.CreateFrame = function(kind, name, parent, template)
        local frame = widget(kind, name, parent, template)
        if name then env[name] = frame end
        if kind == "AuraContainer" then
            equal(template, "CustomAuraContainerTemplate")
            equal(state.loadedAddOns and state.loadedAddOns.Blizzard_AuraContainer, true, "container AddOn loaded")
        end
        state.frames[#state.frames + 1] = frame
        return frame
    end
    env.UIParent = widget("Frame", "UIParent")
    env.UIParent.width, env.UIParent.height = 1000, 800
    env.IsShiftKeyDown = function() return state.shift == true end
    env.IsControlKeyDown = function() return state.ctrl == true end
    env.CreateSettingsButtonInitializer = function(name, buttonText, onClick, tooltip)
        local button = {button = true, name = name, buttonText = buttonText, onClick = onClick,
            tooltip = tooltip, modifyPredicates = {}, evaluateVariables = {}}
        function button:AddEvaluateStateCVar(variable)
            self.evaluateVariables[#self.evaluateVariables + 1] = variable
        end
        function button:AddModifyPredicate(predicate)
            self.modifyPredicates[#self.modifyPredicates + 1] = predicate
        end
        return button
    end
    local SPOTS = {CENTER = {0.5, 0.5}, BOTTOMLEFT = {0, 0}, TOP = {0.5, 1}, TOPLEFT = {0, 1}, LEFT = {0, 0.5},
        BOTTOMRIGHT = {1, 0}, RIGHT = {1, 0.5}, BOTTOM = {0.5, 0}}
    -- Screen position of a frame's center, from its last point.
    function state.absCenter(frame)
        if frame == env.UIParent or frame == nil then return 500, 400 end
        local point = frame.points[#frame.points]
        local relative = point[2] or env.UIParent
        local relativeScale = relative == env.UIParent and 1 or relative:GetEffectiveScale()
        local rx, ry = state.absCenter(relative)
        local spot = SPOTS[point[3]] or SPOTS.CENTER
        local width = (relative.width or 0) * relativeScale
        local height = (relative.height or 0) * relativeScale
        local scale = frame:GetEffectiveScale()
        return rx + (spot[1] - 0.5) * width + (point[4] or 0) * scale,
            ry + (spot[2] - 0.5) * height + (point[5] or 0) * scale
    end
    function state.emit(event, ...)
        for _, frame in ipairs(state.frames) do
            local units = frame.unitEvents[event]
            local first = ...
            if frame.events[event] or (units and units[first]) then
                frame.scripts.OnEvent(frame, event, ...)
            end
        end
    end

    for _, name in ipairs(options.remove or {}) do env[name] = nil end
    -- Dyre's Toolkit, its real files: DSU requires contract 2. options.noToolkit
    -- leaves it out; options.oldToolkit offers contract 1 only.
    if not options.noToolkit then
        state.toolkitNS = {InitializeMinimap = function() end}
        -- Toolkit 2.2.1 snaps to the grid by default; these tests drop frames without it.
        env.DyresToolkitDB = env.DyresToolkitDB or {snapToGrid = false}
        for _, path in ipairs(TOOLKIT_FILES) do
            local chunk = loadfile(TOOLKIT_FOLDER .. path)
            if chunk or not TOOLKIT_OPTIONAL[path] then
                chunk = assert(chunk or loadfile(TOOLKIT_FOLDER .. path))
                setfenv(chunk, env)
                chunk("DyresToolkit", state.toolkitNS)
            end
        end
        state.toolkit = env.DyresToolkit
        -- options.arcRing: the arc ring (Toolkit 2.30.0). Without it, a
        -- toolkit older than 2.30.0, where the ring is DSU's own widget.
        state.hasArcRing = env.DyresToolkit.ARC_RING_VERSION == 1
        if not options.arcRing then
            env.DyresToolkit.ARC_RING_VERSION = nil
        end
        -- The toolkit's family check lives in HealthBars.lua, which these
        -- tests do not load: the same rule, the TOC's ## Group.
        state.toolkitNS.InFamily = state.toolkitNS.InFamily or function(addon)
            return env.C_AddOns.GetAddOnMetadata(addon, "Group") == "DyresToolkit"
        end
        -- options.noSections: a Toolkit older than 2.17.0 (no settings sections).
        if options.noSections then
            env.DyresToolkit.SETTINGS_SECTIONS_VERSION = nil
            env.DyresToolkit.RegisterSettingsSection, env.DyresToolkit.AddSettingsSection = nil, nil
            env.DyresToolkit.OwnSettingsContext = nil
        end
        if options.noProfiles then
            -- A toolkit from before 2.10.0.
            env.DyresToolkit.RegisterProfilePart, env.DyresToolkit.ReapplyWidgets = nil, nil
        end
        -- options.noLink: a Toolkit older than 2.3.0 (no AddSettingsLink).
        -- Toolkit 2.16.0 calls it itself at its PLAYER_LOGIN, so it goes
        -- after the toolkit's frames have handled that and before DSU's.
        if options.noLink then
            for _, frame in ipairs(state.frames) do
                local onEvent = frame.scripts.OnEvent
                if onEvent then
                    frame.scripts.OnEvent = function(self, event, ...)
                        onEvent(self, event, ...)
                        if event == "PLAYER_LOGIN" then env.DyresToolkit.AddSettingsLink = nil end
                    end
                end
            end
        end
        -- options.noTick: a Toolkit older than 2.2.0 (no AddDefaultTick).
        if options.noTick then
            env.DyresToolkit.AddDefaultTick = nil
        end
        -- options.welcome: "absent" (a Toolkit older than 2.14.0, no
        -- ShowWelcome), or what ShowWelcome returns.
        if options.welcome == "absent" then
            env.DyresToolkit.ShowWelcome = nil
        elseif options.welcome ~= nil then
            env.DyresToolkit.ShowWelcome = function() return options.welcome end
        end
        if options.oldToolkit then
            local require = env.DyresToolkit.RequireContract
            env.DyresToolkit.RequireContract = function(n)
                if n >= 2 then return nil end
                return require(n)
            end
        end
    end
    -- Other AddOns shipping Shield.lua, loaded in folder order: {addon, version,
    -- before, runs, layout}; each gets its own namespace. A copy whose AddOn runs
    -- (MTF on a Mage) initializes it at login, before or after DSU as given;
    -- layout "v9" passes the toolkit's RegisterMovable, BeginDrag, and EndDrag,
    -- as MTF 1.1.0 and WTF 1.1.0 do.
    state.copies = {}
    local function loadShieldCopy(spec)
        local source = assert(io.open("Shield.lua")):read("*a")
        if spec.version then
            source = source:gsub("local VERSION = %d+", "local VERSION = " .. spec.version)
        end
        local chunk = assert(loadstring(source, "=" .. spec.addon .. "/Shield.lua"))
        setfenv(chunk, env)
        local namespace = {}
        chunk(spec.addon, namespace)
        state.copies[spec.addon] = namespace
        if spec.runs then
            local login = env.CreateFrame("Frame")
            login:RegisterEvent("PLAYER_LOGIN")
            login:SetScript("OnEvent", function()
                namespace.said = {}
                local layout
                if spec.layout == "v9" then
                    local toolkit = env.DyresToolkit
                    layout = {register = toolkit.RegisterMovable, beginDrag = toolkit.BeginDrag,
                        endDrag = toolkit.EndDrag}
                end
                namespace.ShieldDisplay.Initialize({settings = function() return namespace.settings end,
                    report = function(message) namespace.said[#namespace.said + 1] = message end,
                    layout = layout})
            end)
            namespace.settings = namespace.ShieldDisplay.Sanitize(spec.settings or {})
        end
    end
    for _, spec in ipairs(options.shieldCopies or {}) do
        if spec.before then loadShieldCopy(spec) end
    end
    state.suf = {}
    for _, path in ipairs(options.files or RUNTIME_FILES) do
        local chunk, message = loadfile(path)
        if path == "Shield.lua" and options.classicAmount then
            -- The one-word switch for the Classic amount.
            local source = assert(io.open(path)):read("*a")
            local switched, count = source:gsub('local CLASSIC_AMOUNT = "auto"',
                'local CLASSIC_AMOUNT = "' .. options.classicAmount .. '"')
            equal(count, 1, "the switch")
            chunk, message = loadstring(switched, "=Shield.lua")
        end
        if not chunk then error(message) end
        setfenv(chunk, env)
        chunk(ADDON, state.suf)
    end
    for _, spec in ipairs(options.shieldCopies or {}) do
        if not spec.before then loadShieldCopy(spec) end
    end
    env.DyresShieldsUpDB = options.db
    state.env = env
    state.emit("ADDON_LOADED", "DyresToolkit")
    state.emit("ADDON_LOADED", ADDON)
    state.emit("PLAYER_LOGIN")

    function state.slash(text) env.SlashCmdList.DYRESSHIELDSUP(text) end
    function state.cast(spellID)
        state.emit("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-" .. spellID, spellID)
    end
    -- A cast as the client sends it: SENT with the target's name (nil for a
    -- spell only for yourself), then SUCCEEDED with the same cast GUID.
    state.castCount = 0
    function state.castOn(spellID, target)
        state.castCount = state.castCount + 1
        local guid = "Cast-" .. state.castCount
        state.emit("UNIT_SPELLCAST_SENT", "player", target, guid, spellID)
        state.emit("UNIT_SPELLCAST_SUCCEEDED", "player", guid, spellID)
    end
    function state.lockFrame() return state.suf.ShieldDisplay.lockFrame end
    function state.ring() return state.suf.ShieldDisplay.frame end
    -- A frame's center on screen.
    function state.center(frame)
        local x, y = frame:GetCenter()
        local scale = frame:GetEffectiveScale()
        return x * scale, y * scale
    end
    function state.last() return state.messages[#state.messages] end
    function state.clear() state.messages = {} end
    function state.said(fragment)
        for _, message in ipairs(state.messages) do
            if message:find(fragment, 1, true) then return true end
        end
        return false
    end
    return state
end

-- Startup and commands ----------------------------------------------------------

test("texture paths follow the AddOn's folder", function()
    local source = assert(io.open("Shield.lua")):read("*a")
    contains(source, 'local ARC_TEXTURE = "Interface\\\\AddOns\\\\" .. addonName .. "\\\\Textures\\\\ShieldArc"')
    local state = fixture()
    state.cast(POWER_WORD_SHIELD)
    equal(state.ring().halves[1].bar.statusBarTexture, "Interface\\AddOns\\DyresShieldsUp\\Textures\\ShieldArc")
end)
test("login prints the banner from the TOC and the ready hint", function()
    local state = fixture()
    -- The version from the TOC, so a release changes no test.
    equal(state.messages[1], "DSU: Dyre's Shields Up " .. state.toc.Version .. " by Dyre")
    equal(state.messages[2], "DSU:   Ready. Type /dsu to open the settings.")
    equal(#state.messages, 2, "nothing else at login")
    equal(state.toc.Category, "Buffs & Debuffs")
end)
test("the welcome follows Dyre's Toolkit's switch; problems always show", function()
    local BANNER = "DSU: Dyre's Shields Up " .. fixture().toc.Version .. " by Dyre"
    -- Shown: no toolkit (then the install line follows), a toolkit without
    -- ShowWelcome, and ShowWelcome true.
    equal(fixture({noToolkit = true}).messages[1], BANNER, "no toolkit")
    for _, welcome in ipairs({"absent", true}) do
        local state = fixture({welcome = welcome})
        equal(state.messages[1], BANNER, tostring(welcome))
        equal(state.messages[2], "DSU:   Ready. Type /dsu to open the settings.", tostring(welcome))
    end
    -- Hidden: ShowWelcome false, and DSU still runs.
    local quiet = fixture({welcome = false})
    equal(#quiet.messages, 0, "no welcome lines")
    equal(quiet.suf.available, true)
    equal(quiet.ring() ~= nil, true)
    -- Problems show with ShowWelcome false, the banner with them.
    local mixed = fixture({welcome = false, files = {"Commands.lua", "Core.lua", "Options.lua"}})
    equal(mixed.messages[1], BANNER, "the banner names the version with a problem")
    contains(mixed.last(), "missing Shield.lua")
    local old = fixture({welcome = false, oldToolkit = true})
    contains(old.last(), "needs Dyre's Toolkit 2.0")
    local copied = fixture({welcome = false, class = "MAGE",
        shieldCopies = {{addon = "MageToolsForever", before = true, runs = true}}})
    equal(copied.said("Mage Tools Forever shows the shield display right now, so change it there."), true,
        "other lines are not welcome lines")
end)
test("the TOC loads the toolkit first and nests under it in the AddOn list", function()
    local state = fixture()
    -- The family rule (Dyre's Toolkit AGENTS.md, "The family"): never
    -- Dependencies, so DSU still loads and says what to install.
    equal(state.toc.Dependencies, nil)
    equal(state.toc.OptionalDeps, "DyresToolkit, DyresSounds", "the toolkit places and sizes the ring")
    equal(state.toc.Group, "DyresToolkit")
end)
test("every class runs it", function()
    for _, class in ipairs({"PRIEST", "WARRIOR", "MAGE", "WARLOCK", "PALADIN", "ROGUE", "DRUID", "HUNTER",
        "SHAMAN"}) do
        local state = fixture({class = class})
        equal(state.suf.available, true, class)
        equal(state.ring() ~= nil, true, class .. " draws the ring")
    end
end)
test("commands are one word; extra words and unknown commands show usage", function()
    local state = fixture()
    for _, text in ipairs({"what", "unlock now", "debug"}) do
        state.slash(text)
        contains(state.last(), "Use /dsu, /dsu options")
    end
end)
test("/dsu and /dsu options open the settings page", function()
    local state = fixture()
    state.slash("")
    equal(state.opened, "id:" .. PAGE)
    state.opened = nil
    state.slash("  OPTIONS ")
    equal(state.opened, "id:" .. PAGE)
    equal(state.categories[PAGE].parent, state.categories["Dyre's AddOns"], "under Dyre's AddOns")
    equal(state.registered, state.categories["Dyre's AddOns"], "no top-level page of its own")
end)
test("/shieldsup is a backup slash command", function()
    local state = fixture()
    equal(state.env.SLASH_DYRESSHIELDSUP1, "/dsu")
    equal(state.env.SLASH_DYRESSHIELDSUP2, "/shieldsup")
end)
test("another AddOn registering /dsu is reported once at login", function()
    local state = fixture({slashCmdList = {OTHER = function() end}, globals = {SLASH_OTHER1 = "/DSU"}})
    contains(state.messages[3], "Another AddOn (OTHER) also uses /dsu. Use /shieldsup instead.")
end)
test("a mixed install of old and new files is reported at login", function()
    local state = fixture({files = {"Commands.lua", "Core.lua", "Options.lua"}})
    equal(state.suf.available, false)
    contains(state.last(), "missing Shield.lua")
    state.slash("unlock")
    contains(state.last(), "Dyre's Shields Up is unavailable")
    state.slash("debug_shield")
    contains(state.last(), "Shield.lua is missing")
    local noOptions = fixture({files = {"Commands.lua", "Core.lua", "Shield.lua"}})
    contains(noOptions.last(), "missing InitializeOptions")
    equal(noOptions.ring(), nil, "the display stays off")
end)
test("saved settings get defaults and are repaired on load", function()
    local fresh = fixture()
    local shield = fresh.suf.db.shield
    equal(shield.enabled, true)
    equal(shield.locked, true)
    equal(shield.number, true)
    equal(shield.breakSound, false)
    equal(shield.scale, 100)
    equal(shield.position, nil)
    local damaged = fixture({db = {shield = {enabled = "yes", scale = 999, number = false,
        position = {point = "LEFT", relativePoint = 3, x = 1, y = 2}}}})
    shield = damaged.suf.db.shield
    equal(shield.enabled, true)
    equal(shield.scale, 150)
    equal(shield.number, false)
    equal(shield.position.x, 20, "a broken position: the old default place, where it showed")
    equal(fixture({db = "broken"}).suf.db.shield.scale, 100)
    equal(fixture({db = {shield = {scale = 72}}}).suf.db.shield.scale, 70, "sizes step by 5")
end)
test("without the Settings API DSU runs and /dsu explains", function()
    local state = fixture({noSettings = true})
    equal(state.suf.available, true)
    state.slash("")
    contains(state.last(), "settings page is unavailable")
end)

-- The display ----------------------------------------------------------------------

test("a Priest's own Power Word: Shield shows the live absorb in its color", function()
    local state = fixture()
    local ring = state.ring()
    equal(ring.shown, false)
    equal(ring.mouse, false, "never blocks world clicks")
    state.cast(SMITE)
    equal(ring.shown, false, "other spells do nothing")
    state.cast(POWER_WORD_SHIELD)
    equal(ring.shown, true)
    equal(ring.halves[1].bar.value, state.absorb, "the secret absorb, passed on unread")
    equal(ring.halves[1].bar.maxValue, state.absorb, "measured against the shield's size as it landed")
    equal(ring.text.text.abbreviated, state.absorb)
    equal(ring.visible.alpha, state.absorb, "the ring's opacity is the absorb, so it drops at zero")
    equal(ring.halves[1].bar.barColor[3], 0.85, "Power Word: Shield white")
    state.now = state.now + 31
    state.runTimers()
    equal(ring.shown, false, "hidden when the shield ends")
end)
test("a Priest's icon row holds Power Word: Shield and Blessing of Protection", function()
    local state = fixture()
    local ring = state.ring()
    equal(#ring.icons.slots, 2, "no class has its own shields on a Priest")
    equal(ring.icons.slots[1].key, "powerwordshield")
    equal(ring.icons.slots[1].ids[592], true, "a set of every rank")
    equal(ring.icons.slots[2].key, "blessingofprotection")
    equal(ring.iconButtons.blessingofprotection.display.icon ~= nil, true, "an icon in the icon row")
    equal(ring.icons.parent, ring.iconHolder, "the icons are the icon row's size")
    equal(#ring.halves[1].crescents.slots, 1, "the timed crescent is a slot of its own")
    local bubble = ring.halves[1].crescents.slots[1]
    equal(bubble.key, "blessingofprotection")
    equal(bubble.button.display.barOptions.direction, 1, "a bubble drains with time")
    contains(bubble.button.display.bar.statusBarTexture, "ShieldArcInnermost")
    equal(bubble.button.display.icon, nil, "no icon there")
    equal(ring.halves[1].crescents.parent, ring.halves[1].anchor, "the crescents' size")
end)
test("each class's row holds its own shields first, then the shared ones", function()
    local rows = {WARRIOR = {"powerwordshield", "blessingofprotection"},
        WARLOCK = {"shadowward", "sacrifice", "powerwordshield", "blessingofprotection"},
        PALADIN = {"divineshield", "divineprotection", "templarsbulwark", "powerwordshield", "blessingofprotection"},
        MAGE = {"icebarrier", "manashield", "fireward", "frostward", "iceblock", "powerwordshield",
            "blessingofprotection"}}
    -- An icon's place left to right.
    local function spotX(ring, key)
        return ring.iconButtons[key].points[1][4]
    end
    for class, keys in pairs(rows) do
        local ring = fixture({class = class}).ring()
        equal(#ring.icons.slots, #keys, class)
        for index = 2, #keys do
            equal(spotX(ring, keys[index]) - spotX(ring, keys[index - 1]), 21, class .. " spot " .. index)
        end
    end
end)
test("a shield another player puts on you shows, also after a reload", function()
    local state = fixture({class = "WARRIOR"})
    state.emit("UNIT_ABSORB_AMOUNT_CHANGED", "player")
    equal(state.ring().shown, true, "an absorb it cannot name, in the neutral color")
    equal(state.ring().halves[1].bar.barColor[2], 0.85)
    local reloaded = fixture({class = "WARRIOR"})
    reloaded.buffs["Power Word: Shield"] = {name = "Power Word: Shield", expirationTime = reloaded.now + 25}
    reloaded.emit("PLAYER_ENTERING_WORLD")
    equal(reloaded.ring().shown, true)
    equal(reloaded.ring().halves[1].bar.barColor[3], 0.85, "Power Word: Shield white")
end)
test("a shield stays shown until its buff ends, never cut short by the cast's own time", function()
    -- The buff read before the cast event, lasting longer than the table's 30 s.
    local state = fixture({class = "PRIEST"})
    state.buffs["Power Word: Shield"] = {name = "Power Word: Shield", expirationTime = state.now + 45}
    state.emit("UNIT_AURA", "player")
    state.cast(POWER_WORD_SHIELD)
    state.now = state.now + 35
    state.runTimers()
    equal(state.ring().shown, true, "the buff's 45 s, not the cast's 30 s")
    state.now = state.now + 11
    state.buffs["Power Word: Shield"] = nil
    state.emit("UNIT_AURA", "player")
    equal(state.ring().shown, false, "gone with its buff")
    -- A buff still up with no end to read: the passed cast time does not hide it.
    local other = fixture({class = "PRIEST"})
    other.cast(POWER_WORD_SHIELD)
    other.now = other.now + 31
    other.buffs["Power Word: Shield"] = {name = "Power Word: Shield"}
    other.emit("UNIT_AURA", "player")
    equal(other.ring().shown, true, "the buff is still up")
end)
test("every crescent is centered on the ring, also the outer one inside the taller clip", function()
    local ring = fixture({class = "PALADIN"}).ring()
    local bubble
    for _, slot in ipairs(ring.halves[1].crescents.slots) do
        if slot.key == "blessingofprotection" then bubble = slot.button.display.bar end
    end
    for name, region in pairs({background = ring.halves[1].background, bar = ring.halves[1].bar, bubble = bubble}) do
        local top, bottom = region.points[1], region.points[2]
        equal(top[2], ring.halves[1].anchor, name .. " anchored to the ring, not its parent")
        equal(bottom[2], ring.halves[1].anchor, name .. " anchored to the ring, not its parent")
        equal(top[5], -bottom[5], name .. " is as far from the top as from the bottom")
    end
    local half = ring.halves[1].anchor.points[1]
    equal(half[1] == "CENTER" and half[2] == ring and half[4] == 0 and half[5] == 0, true, "the half is the ring's")
    equal(ring.halves[1].bar.points[2][5], 160 * (1 - 118 / 128) / 2)
    equal(bubble.points[2][5], 160 * (1 - 70 / 128) / 2)
end)
test("with Seal of Fury up a tiny absorb stays hidden: a gate bar ending at the minimum clips the ring", function()
    local state = fixture({class = "PALADIN"})
    state.cast(SEAL_OF_FURY)
    state.emit("UNIT_ABSORB_AMOUNT_CHANGED", "player")
    local ring = state.ring()
    equal(ring.shown, true)
    equal(ring.gate.value, state.absorb, "the secret absorb, passed on unread")
    equal(ring.gate.minValue, 74, "one point wide, so the fill is empty or full")
    equal(ring.gate.maxValue, 75, "5% of 1500 health beats 25 points")
    equal(ring.gate.alpha, 0, "the gate itself is never seen")
    equal(ring.gated.clips, true)
    local corner = ring.gated.points[2]
    equal(corner[2], ring.gate:GetStatusBarTexture(), "the clipping frame ends where the gate's fill ends")
    equal(ring.halves[1].bar.parent.parent, ring.gated)
    equal(ring.halves[1].background.parent.parent, ring.gated)
    equal(ring.gated.parent, ring.visible, "the opacity still follows the absorb")
    -- The number, at its own size, has a gate of its own.
    equal(ring.textGate.value, state.absorb)
    equal(ring.textGate.minValue, 74)
    equal(ring.textGate.maxValue, 75)
    equal(ring.textGate.alpha, 0)
    equal(ring.textGated.clips, true)
    equal(ring.textGated.points[2][2], ring.textGate:GetStatusBarTexture())
    equal(ring.text.parent, ring.textGated)
    equal(ring.textHolder.parent, ring.visible, "the number fades with the absorb too")
end)
test("the minimum is 25 points when health is low or secret", function()
    local state = fixture({class = "PALADIN"})
    state.cast(SEAL_OF_FURY)
    state.maxHealth = 200
    state.emit("UNIT_MAXHEALTH", "player")
    equal(state.ring().gate.maxValue, 25, "5% of 200 is below 25 points")
    state.maxHealth = secret()
    state.secrets[state.maxHealth] = true
    state.emit("UNIT_MAXHEALTH", "player")
    equal(state.ring().gate.minValue, 24, "secret health is never read")
    equal(state.ring().gate.maxValue, 25)
end)
test("the Seal of Fury minimum: the player's points replace the 25, stepped by 5 from 5 to 200", function()
    -- Dyre, 2026-12-18: a player's seal shield flickered; let them raise the floor.
    local state = fixture({class = "PALADIN"})
    local display = state.suf.ShieldDisplay
    equal(state.suf.db.shield.furyMinimum, 25, "25 by default")
    equal(display.SanitizeFuryMinimum(62), 60, "stepped by 5")
    equal(display.SanitizeFuryMinimum(1), 5)
    equal(display.SanitizeFuryMinimum(900), 200)
    equal(display.SanitizeFuryMinimum("x"), 25)
    state.suf.db.shield.furyMinimum = 60
    state.cast(SEAL_OF_FURY)
    state.maxHealth = secret()
    state.secrets[state.maxHealth] = true
    state.emit("UNIT_MAXHEALTH", "player")
    equal(state.ring().gate.minValue, 59, "secret health: the player's 60 points")
    equal(state.ring().gate.maxValue, 60)
    state.maxHealth = 4000
    state.emit("UNIT_MAXHEALTH", "player")
    equal(state.ring().gate.maxValue, 200, "5% of 4000 health is still larger")
    state.suf.db.shield.furyMinimum = 150
    state.maxHealth = 1500
    state.emit("UNIT_MAXHEALTH", "player")
    equal(state.ring().gate.maxValue, 150, "the player's 150 beats 5% of 1500")
end)
test("every absorb shows to its last point; the minimum holds only while Seal of Fury is up", function()
    -- A player's report: Power Word: Shield vanished with a fifth of it left,
    -- under 5% of max health.
    local state = fixture({class = "PRIEST"})
    state.maxHealth = 4000
    state.cast(POWER_WORD_SHIELD)
    local ring = state.ring()
    equal(ring.shown, true)
    equal(ring.gate.minValue, 0, "any point left fills the gate")
    equal(ring.gate.maxValue, 1)
    equal(ring.textGate.minValue, 0, "and the number stays too")
    equal(ring.textGate.maxValue, 1)
    state.combat = true
    state.emit("PLAYER_REGEN_DISABLED")
    state.emit("UNIT_ABSORB_AMOUNT_CHANGED", "player")
    equal(ring.gate.maxValue, 1, "also in combat, as damage wears it down")
    -- An absorb it cannot name, on a Paladin without the seal.
    local paladin = fixture({class = "PALADIN"})
    paladin.maxHealth = 4000
    paladin.emit("UNIT_ABSORB_AMOUNT_CHANGED", "player")
    equal(paladin.ring().gate.maxValue, 1, "no Seal of Fury, no minimum")
    -- The seal, read from your buffs out of combat (up before a reload).
    paladin.buffs["Seal of Fury"] = {name = "Seal of Fury", expirationTime = paladin.now + 30}
    paladin.emit("UNIT_AURA", "player")
    equal(paladin.ring().gate.maxValue, 200, "5% of 4000 health while the seal is up")
    paladin.buffs["Seal of Fury"] = nil
    paladin.emit("UNIT_AURA", "player")
    equal(paladin.ring().gate.maxValue, 1, "the seal gone, the minimum goes")
    -- Cast in combat: buffs cannot be read, so the cast turns it on.
    paladin.combat = true
    paladin.emit("PLAYER_REGEN_DISABLED")
    paladin.cast(SEAL_OF_FURY)
    paladin.emit("UNIT_ABSORB_AMOUNT_CHANGED", "player")
    equal(paladin.ring().gate.maxValue, 200, "the cast, read in combat")
    -- Out of combat, the buff says it has gone.
    paladin.combat = false
    paladin.emit("PLAYER_REGEN_ENABLED")
    paladin.emit("UNIT_ABSORB_AMOUNT_CHANGED", "player")
    equal(paladin.ring().gate.maxValue, 1, "read again after combat")
end)
test("unlocked, the gate is open so the sample shows", function()
    local state = fixture()
    state.slash("unlock")
    local gate = state.ring().gate
    equal(gate.minValue, 0)
    equal(gate.maxValue, 1)
    equal(gate.value, 1)
end)
test("in combat buffs are not read, and the display stays up", function()
    local state = fixture()
    state.cast(POWER_WORD_SHIELD)
    state.combat = true
    state.emit("PLAYER_REGEN_DISABLED")
    state.emit("UNIT_AURA", "player")
    equal(state.ring().shown, true)
    state.combat = false
    state.emit("PLAYER_REGEN_ENABLED")
    equal(state.ring().shown, false, "out of combat the broken shield is seen")
end)
test("in a battleground match buffs are not read out of combat, and the display stays up", function()
    local state = fixture({class = "PRIEST"})
    local PWS = "Power Word: Shield"
    state.pvp = true
    state.emit("ADDON_RESTRICTION_STATE_CHANGED")
    state.buffs[PWS] = {name = PWS, expirationTime = state.now + 30}
    state.cast(POWER_WORD_SHIELD)
    -- The shield's own UNIT_AURA: the read finds nothing, and the shield stays.
    state.emit("UNIT_AURA", "player")
    equal(state.ring().shown, true, "shown out of combat during the match")
    equal(state.ring().visible.alpha, state.absorb, "its opacity is the absorb")
    -- The shield is still known (its color and end), not ended by the empty read.
    local function knownLine()
        state.clear()
        state.slash("debug_shield")
        return table.concat(state.messages, "|")
    end
    contains(knownLine(), "powerwordshield name=Power Word: Shield left=")
    equal(knownLine():find("powerwordshield name=Power Word: Shield left=none", 1, true), nil, "still known")
    -- In and out of combat: still up.
    state.combat = true
    state.emit("PLAYER_REGEN_DISABLED")
    state.combat = false
    state.emit("PLAYER_REGEN_ENABLED")
    equal(state.ring().shown, true, "leaving combat ends nothing")
    equal(knownLine():find("powerwordshield name=Power Word: Shield left=none", 1, true), nil,
        "still known after combat")
    -- Even with no known shield (a secret cast), the display stays up.
    state.now = state.now + 60
    state.runTimers()
    equal(state.ring().shown, true, "up for the whole match, invisible with no absorb")
    state.clear()
    state.slash("debug_shield")
    contains(table.concat(state.messages, "|"), "auraRestriction=PvPMatch aurasHidden=true")
    -- The match ends: the buffs are read again, and the gone shield is seen.
    state.buffs[PWS] = nil
    state.pvp = false
    state.emit("ADDON_RESTRICTION_STATE_CHANGED")
    equal(state.ring().shown, false, "hidden once the reads work and no shield is up")
end)
test("the Map restriction does not hide buffs, so a broken shield is seen", function()
    local state = fixture({class = "PRIEST"})
    state.map = true
    state.emit("ADDON_RESTRICTION_STATE_CHANGED")
    state.cast(POWER_WORD_SHIELD)
    state.emit("UNIT_AURA", "player")
    equal(state.ring().shown, false, "no buff up, so the shield ended")
end)
test("the settings page changes the display", function()
    local state = fixture()
    local ring = state.ring()
    state.settings.DSU_SHIELD_NUMBER:SetValue(false)
    state.cast(POWER_WORD_SHIELD)
    equal(ring.text.text, "")
    state.settings[WIDGET_SCALE]:SetValue(83)
    equal(state.suf.db.shield.scale, 85)
    equal(ring.scale, 0.85)
    state.settings.DSU_SHIELD_BREAK_SOUND:SetValue(true)
    equal(state.auraSoundCount, 13, "every rank of Power Word: Shield and Blessing of Protection")
    equal(state.auraSounds[1].trigger, 2, "on removal")
    equal(state.auraSounds[1].info.soundFileName,
        "Interface\\AddOns\\DyresSounds\\Sounds\\FadingSlowDisappear.mp3",
        "Dyre's Sounds' file: DSU ships no sounds")
    equal(table.concat(state.soundsPlayed, ","), "fadingslow", "turning it on plays it once")
    state.settings[WIDGET_SCALE]:SetValue(90)
    equal(#state.soundsPlayed, 1, "other settings do not play it")
    state.settings.DSU_SHIELD_ENABLED:SetValue(false)
    equal(ring.shown, false)
    local left = 0
    for _ in pairs(state.auraSounds) do left = left + 1 end
    equal(left, 0, "no sounds while the display is off")
end)
test("the break sound is chosen in a dropdown under its switch; choosing one plays it", function()
    local state = fixture()
    local page = state.categories[PAGE]
    local dropdown
    for _, initializer in ipairs(page.initializers) do
        if initializer.setting.variable == "DSU_SHIELD_BREAK_SOUND_CHOICE" then dropdown = initializer end
    end
    equal(dropdown.parentInitializer.setting.variable, "DSU_SHIELD_BREAK_SOUND", "under the sound switch")
    local labels = {}
    for _, choice in ipairs(dropdown.choices()) do labels[#labels + 1] = choice.label end
    equal(table.concat(labels, ", "), "Dyre's Picks: Fading slow disappear, Dyre's Picks: Magical disappear, "
        .. "Imp: Spell chirp", "Dyre's Sounds' aura sounds only: a sound kit cannot be an aura sound")
    equal(dropdown.soundMenu, "aura", "with Dyre's Sounds' nested menu")
    equal(state.suf.db.shield.breakSoundKey, "fadingslow", "the default")
    state.settings.DSU_SHIELD_BREAK_SOUND:SetValue(true)
    state.settings.DSU_SHIELD_BREAK_SOUND_CHOICE:SetValue("magical")
    equal(state.suf.db.shield.breakSoundKey, "magical")
    equal(state.soundsPlayed[#state.soundsPlayed], "magical", "previewed")
    local live
    for _, sound in pairs(state.auraSounds) do live = sound end
    equal(live.info.soundFileName, "Interface\\AddOns\\DyresSounds\\Sounds\\MagicalDisappear.mp3",
        "registered again with the new sound")
    state.settings.DSU_SHIELD_BREAK_SOUND_CHOICE:SetValue("impspell")
    for _, sound in pairs(state.auraSounds) do live = sound end
    equal(live.info.soundFileID, 639156, "a game sound by file ID")
    equal(live.info.soundFileName, nil)
    for _, key in ipairs({"nonsense", "talent"}) do
        state.settings.DSU_SHIELD_BREAK_SOUND_CHOICE:SetValue(key)
        equal(state.suf.db.shield.breakSoundKey, "fadingslow", key .. " falls back to the default")
    end
    equal(fixture({db = {shield = {breakSoundKey = 7}}}).suf.db.shield.breakSoundKey, "fadingslow", "repaired on load")
    equal(fixture({db = {shield = {breakSoundKey = "effectmagical"}}}).suf.db.shield.breakSoundKey, "magical",
        "a v6 key is mapped by Dyre's Sounds")
end)
test("without Dyre's Sounds the display works, keeps the choice, and says once what to install", function()
    local state = fixture({noSounds = true, db = {shield = {breakSoundKey = "magical"}}})
    equal(state.suf.db.shield.breakSoundKey, "magical", "a missing library never resets a choice")
    state.cast(POWER_WORD_SHIELD)
    equal(state.ring().shown, true)
    state.clear()
    state.settings.DSU_SHIELD_BREAK_SOUND:SetValue(true)
    equal(state.auraSoundCount, nil, "no sound to register")
    contains(state.last(), "Install Dyre's Sounds")
    contains(state.last(), "Get it from CurseForge.")
    equal(state.last():find("github", 1, true), nil, "CurseForge only, for now")
    state.settings[WIDGET_SCALE]:SetValue(90)
    local count = 0
    for _, message in ipairs(state.messages) do
        if message:find("Install Dyre's Sounds", 1, true) then count = count + 1 end
    end
    equal(count, 1, "once per session")
end)
test("/dsu unlock shows the sample and outline to drag; /dsu lock locks every Dyre's AddOn", function()
    local state = fixture()
    local ring = state.ring()
    equal(ring.mouse, false, "locked: clicks pass through")
    state.clear()
    state.slash("unlock")
    equal(state.toolkit.IsLocked(), false, "/dsu unlock is the toolkit's lock")
    equal(state.suf.db.shield.locked, false)
    equal(ring.shown, true)
    equal(ring.mouse, true)
    equal(ring.text.text, 1234, "a sample number, no \"drag me\"")
    equal(ring.halves[1].sample.shown, true)
    equal(ring.dyre.mover.shown, true, "the toolkit's gold outline")
    -- The outline's label: the AddOn's short form and "Shields" (2.20.0), or
    -- an older toolkit's prefix and the hint; never the move instructions.
    local label = ring.dyre.mover.hint.text
    equal(label, state.toolkit.OUTLINE_LABEL_VERSION and "DSU: Shields" or "Shields Up: Shields")
    equal(label:lower():find("drag", 1, true), nil, "no move instructions on the label: " .. label)
    equal(ring.mover, nil, "no outline of the display's own")
    for _, message in ipairs(state.messages) do
        equal(message:find("^DSU:"), nil, "only the toolkit's line: " .. message)
    end
    ring.scripts.OnDragStart(ring)
    equal(ring.moving, true)
    ring:ClearAllPoints()
    ring:SetPoint("CENTER", state.env.UIParent, "CENTER", 200, 100)
    ring.scripts.OnDragStop(ring)
    local position = state.suf.db.shield.position
    equal(position.point, "CENTER")
    equal(position.relativePoint, "BOTTOMLEFT", "saved by the toolkit, from UIParent's corner")
    equal(position.x, 700)
    equal(position.y, 500)
    state.slash("lock")
    equal(state.toolkit.IsLocked(), true)
    equal(state.suf.db.shield.locked, true)
    equal(ring.shown, false)
    equal(ring.mouse, false)
    equal(ring.dyre.mover.shown, false)
    state.slash("reset")
    equal(state.suf.db.shield.position, nil)
    equal(ring.points[1][1], "CENTER")
    equal(ring.points[1][4], 129, "the display's default place")
    equal(ring.points[1][5], -196)
    contains(state.last(), "default place")
end)
test("without the absorb API the display stays off with one message", function()
    local state = fixture({remove = {"UnitGetTotalAbsorbs"}})
    equal(state.ring(), nil)
    equal(state.said("The shield display stays off"), true)
end)
test("/dsu debug_shield runs every step", function()
    local state = fixture()
    state.clear()
    state.slash("debug_shield")
    local text = table.concat(state.messages, "|")
    contains(text, "owner=DyresShieldsUp copies=DyresShieldsUp v20 (running)")
    contains(text, "minimumAbsorb=75")
    contains(text, "the absorb total shows above your character")
    equal(text:find("failed", 1, true), nil, "every debug step ran")
end)

-- Dyre's Toolkit ------------------------------------------------------------------

test("the ring is a toolkit widget, and the saved place and size carry over", function()
    local state = fixture({db = {shield = {position = {point = "CENTER", relativePoint = "CENTER", x = 100, y = 50},
        scale = 120}}})
    local ring = state.ring()
    local widgets = state.toolkit.Widgets("DyresShieldsUp")
    equal(#widgets, 2, "the ring and the lockout timers")
    equal(widgets[1], ring, "the display's own frame")
    equal(ring.dyre.store, state.suf.db.shield, "its store is DSU's shield settings")
    equal(ring.scale, 1.2)
    equal(ring.width, 160)
    local point = ring.points[#ring.points]
    equal(point[1], "CENTER")
    equal(point[3], "CENTER")
    equal(point[4], 100)
    equal(point[5], 50)
    equal(state.settings[WIDGET_SCALE]:GetValue(), 120, "the toolkit's size slider")
    equal(state.settings.DSU_SHIELD_SCALE, nil, "no slider of DSU's own")
    local members = state.toolkit.AddOns()
    equal(#members, 1)
    equal(members[1].title, "Dyre's Shields Up")
end)
test("a size change keeps the ring's center and saves its place", function()
    local state = fixture({db = {shield = {position = {point = "CENTER", relativePoint = "CENTER", x = 100, y = 50}}}})
    local ring = state.ring()
    local x, y = state.center(ring)
    state.settings[WIDGET_SCALE]:SetValue(150)
    equal(ring.scale, 1.5)
    local afterX, afterY = state.center(ring)
    equal(math.abs(afterX - x) < 0.01 and math.abs(afterY - y) < 0.01, true, "the center stays put")
    equal(state.suf.db.shield.position.relativePoint, "BOTTOMLEFT", "the new place is saved")
    equal(state.suf.db.shield.scale, 150)
    local page = state.categories[PAGE]
    equal(page.buttons[1].buttonText, "Reset size")
    equal(page.buttons[1].name, "Dyre's Shields Up", "DSU's own page: its own name")
    page.buttons[1].onClick()
    equal(state.suf.db.shield.scale, 100)
    afterX, afterY = state.center(ring)
    equal(math.abs(afterX - x) < 0.01 and math.abs(afterY - y) < 0.01, true, "and back, from the center")
end)
test("the crescents grow; the number and the icons keep their own sizes", function()
    local state = fixture({class = "MAGE"})
    local ring = state.ring()
    local textScale, iconScale = ring.text:GetEffectiveScale(), ring.iconButtons.icebarrier:GetEffectiveScale()
    equal(textScale, 1)
    equal(iconScale, 1)
    state.settings[WIDGET_SCALE]:SetValue(150)
    equal(ring:GetEffectiveScale(), 1.5, "the crescents grow")
    equal(math.abs(ring.text:GetEffectiveScale() - 1) < 1e-9, true, "the number stays its size")
    equal(math.abs(ring.iconButtons.icebarrier:GetEffectiveScale() - 1) < 1e-9, true, "the icons stay their size")
    local timed
    for _, slot in ipairs(ring.halves[1].crescents.slots) do
        if slot.key == "manashield" then timed = slot.button end
    end
    equal(timed:GetEffectiveScale(), 1.5, "Mana Shield's crescent grows with the outer one")
    state.settings.DYRE_DYRESSHIELDSUP_SHIELD_TEXTSCALE:SetValue(130)
    equal(math.abs(ring.text:GetEffectiveScale() - 1.3) < 1e-9, true, "the number has its own size")
    state.settings.DYRE_DYRESSHIELDSUP_SHIELD_ICONSCALE:SetValue(70)
    equal(math.abs(ring.iconButtons.icebarrier:GetEffectiveScale() - 0.7) < 1e-9, true, "and so do the icons")
    equal(state.suf.db.shield.textScale, 130, "saved with DSU's settings")
    equal(state.suf.db.shield.iconScale, 70)
    -- The number follows the crescent's foot, with no offsets in its own units.
    local anchor = ring.textHolder.points[1]
    equal(anchor[2], ring.foot)
    equal(anchor[4], nil)
    -- The sample's icons are the icon row's size.
    equal(ring.sampleIcons.parent, ring.iconHolder)
    -- Reset size: all three back to 100%.
    state.categories[PAGE].buttons[1].onClick()
    equal(state.suf.db.shield.scale, 100)
    equal(state.suf.db.shield.textScale, 100)
    equal(state.suf.db.shield.iconScale, 100)
    equal(math.abs(ring.text:GetEffectiveScale() - 1) < 1e-9, true)
end)
test("the size sliders: crescents, then the number, then the icons", function()
    local state = fixture()
    local order = {}
    for _, initializer in ipairs(state.categories[PAGE].initializers) do
        if initializer.setting.variable:find("^DYRE_") then order[#order + 1] = initializer.setting.name end
    end
    equal(table.concat(order, ", "), "Display size, Text size, Icon size, Timer size", "no (%): the values show it")
    -- While another AddOn draws the ring, DSU's own greyed slider shows the % too.
    local elsewhere = fixture({class = "MAGE",
        shieldCopies = {{addon = "MageToolsForever", before = true, runs = true}}})
    local own = elsewhere.settings.DSU_SHIELD_SCALE
    equal(own.name, "Display size")
    for _, initializer in ipairs(elsewhere.categories[PAGE].initializers) do
        if initializer.setting == own then equal(initializer.options.formatter(85), "85%") end
    end
    equal(fixture({db = {shield = {textScale = 999, iconScale = "big"}}}).suf.db.shield.textScale, 150,
        "repaired on load")
end)
test("a v9-style host keeps the number and icons at 100% while its crescents grow", function()
    local state = fixture({class = "MAGE",
        shieldCopies = {{addon = "MageToolsForever", before = true, runs = true, layout = "v9"}}})
    local copy = state.copies.MageToolsForever
    local ring = copy.ShieldDisplay.frame
    copy.settings.scale = 140
    copy.ShieldDisplay.Refresh()
    equal(math.abs(ring:GetEffectiveScale() - 1.4) < 1e-9, true)
    equal(math.abs(ring.text:GetEffectiveScale() - 1) < 1e-9, true)
    equal(math.abs(ring.iconButtons.icebarrier:GetEffectiveScale() - 1) < 1e-9, true)
end)
test("no widget opacity: the ring's inner frame still fades with the secret absorb", function()
    local state = fixture()
    local ring = state.ring()
    equal(state.settings.DYRE_DYRESSHIELDSUP_SHIELD_OPACITY, nil, "no opacity slider")
    state.cast(POWER_WORD_SHIELD)
    equal(ring.visible.alpha, state.absorb, "the secret absorb, passed on unread")
    equal(ring.alpha, nil, "the widget itself is never faded")
end)
test("the icon row's engine slots are set up only when the engine makes them", function()
    local state = fixture()
    local ring = state.ring()
    local before = {}
    for _, slot in ipairs(ring.icons.slots) do before[slot.key] = slot.button.points[1] end
    state.settings[WIDGET_SCALE]:SetValue(150)
    state.slash("unlock")
    state.slash("lock")
    for _, slot in ipairs(ring.icons.slots) do
        equal(slot.button.points[1], before[slot.key], slot.key .. " untouched")
    end
end)
test("/dsu opens DSU's page through the toolkit, never in combat", function()
    local state = fixture()
    state.combat = true
    state.slash("options")
    equal(state.opened, nil)
    state.combat = false
    state.toolkit.AddOns()[1].openSettings()
    equal(state.opened, "id:" .. PAGE, "the toolkit's menu opens it too")
end)
test("without Dyre's Toolkit 2.0 DSU stays off and says once what to install", function()
    for _, options in ipairs({{noToolkit = true}, {oldToolkit = true}}) do
        local state = fixture(options)
        equal(state.suf.available, false)
        equal(state.ring(), nil, "no ring")
        local count = 0
        for _, message in ipairs(state.messages) do
            if message:find("needs Dyre's Toolkit 2.0", 1, true) then count = count + 1 end
        end
        equal(count, 1)
        contains(state.last(), "CurseForge")
        equal(state.last():find("github", 1, true), nil, "CurseForge only")
        state.slash("unlock")
        contains(state.last(), "unavailable")
    end
end)
test("the toolkit the tests load offers contract 2 and what DSU calls", function()
    local state = fixture()
    local toolkit = state.toolkit.RequireContract(2)
    equal(type(toolkit), "table", "contract 2 from " .. TOOLKIT_FOLDER)
    for _, name in ipairs({"RegisterAddOn", "RegisterSettingsCategory", "IsLocked", "SetLocked", "OpenSettings",
        "CreateWidget", "AddWidgetSettings"}) do
        equal(type(toolkit[name]), "function", name)
    end
    equal(state.suf.toolkit, toolkit, "DSU joined it")
end)

-- Classic Era and Anniversary: the icon row without the engine ------------------------

local function classicAura(state, spellID, duration)
    state.auras[#state.auras + 1] = {spellId = spellID, name = SPELLS[spellID], icon = 3000 + spellID,
        duration = duration or 0, expirationTime = duration and state.now + duration or 0}
end
local function slotButton(container, key)
    for _, slot in ipairs(container.slots) do
        if slot.key == key then return slot.button end
    end
end

test("on Classic the icon row and timed crescents come from plain aura reads", function()
    local state = fixture({class = "MAGE", classic = true})
    local ring = state.ring()
    equal(ring.icons.kind, "Frame", "the plain-Lua container, not the engine's")
    equal(ring.halves[1].crescents.kind, "Frame")
    local iceBarrier = slotButton(ring.icons, "icebarrier")
    local manaIcon = slotButton(ring.icons, "manashield")
    local manaCrescent = slotButton(ring.halves[1].crescents, "manashield")
    equal(iceBarrier.shown, false)
    equal(manaCrescent.shown, false)
    classicAura(state, ICE_BARRIER, 60)
    classicAura(state, 1463, 60)
    state.combat = true
    state.emit("UNIT_AURA", "player")
    equal(iceBarrier.shown, true, "shown from the aura, also in combat")
    equal(iceBarrier.display.icon.texture, 3000 + ICE_BARRIER)
    equal(manaIcon.shown, true)
    equal(manaCrescent.shown, true, "Mana Shield's inner crescent")
    equal(manaCrescent.display.bar.maxValue, 60)
    equal(manaCrescent.display.bar.value, 60, "full when it lands")
    equal(manaCrescent.display.icon, nil, "no icon in the crescent slot")
    state.auras = {}
    state.emit("UNIT_AURA", "player")
    equal(iceBarrier.shown, false, "gone the moment the buff goes")
    equal(manaCrescent.shown, false)
    equal(ring.iconHolder:GetEffectiveScale(), 1, "the icons keep their own size")
end)
test("a Mage's Ice Block is a bubble: the innermost crescent in pale ice, draining over 10 s", function()
    local state = fixture({class = "MAGE", classic = true})
    local ring = state.ring()
    local icon = slotButton(ring.icons, "iceblock")
    local bubble = slotButton(ring.halves[1].crescents, "iceblock")
    equal(bubble.shown, false)
    contains(bubble.display.bar.statusBarTexture, "ShieldArcInnermost")
    classicAura(state, 11958, 10)
    state.combat = true
    state.emit("UNIT_AURA", "player")
    equal(icon.shown, true, "its icon in the row")
    equal(icon.display.icon.texture, 3000 + 11958)
    equal(bubble.shown, true, "the innermost crescent, also in combat")
    equal(bubble.display.bar.maxValue, 10)
    equal(bubble.display.bar.value, 10, "full when it lands")
    equal(slotButton(ring.halves[1].crescents, "manashield").shown, false, "Mana Shield's crescent stays empty")
    state.auras = {}
    state.emit("UNIT_AURA", "player")
    equal(bubble.shown, false, "gone the moment the block ends")
    equal(icon.shown, false)
    equal(#fixture({class = "PRIEST"}).ring().halves[1].crescents.slots, 1, "only Mages get it")
end)
test("on Classic a plain absorb fills the ring with no secret tricks needed", function()
    local state = fixture({class = "PRIEST", classic = true})
    state.absorb = 300
    state.cast(POWER_WORD_SHIELD)
    local ring = state.ring()
    equal(ring.shown, true)
    equal(ring.halves[1].bar.value, 300)
    equal(ring.visible.alpha, 300, "the opacity is the absorb, capped at 1 by the client")
    equal(ring.gate.value, 300)
    state.clear()
    state.slash("debug_shield")
    local text = table.concat(state.messages, "|")
    contains(text, "absorb=300 secret=false")
    contains(text, "engine=lua")
    equal(text:find("failed", 1, true), nil, "every debug step ran")
end)
test("on Classic the amount comes from the shield buff's points when the total is 0", function()
    local state = fixture({class = "MAGE", classic = true})
    local ring = state.ring()
    classicAura(state, ICE_BARRIER, 60)
    state.auras[1].points = {438}
    state.cast(ICE_BARRIER)
    equal(ring.shown, true)
    equal(ring.halves[1].bar.shown, true)
    equal(ring.halves[1].timeBar.shown, false)
    equal(ring.halves[1].bar.value, 438)
    equal(ring.halves[1].bar.maxValue, 438, "its size when it landed")
    equal(ring.visible.alpha, 438, "visible")
    equal(ring.text.text.abbreviated, 438)
    state.combat = true
    state.auras[1].points = {200}
    state.emit("UNIT_AURA", "player")
    equal(ring.halves[1].bar.value, 200, "drawn down, also in combat")
    equal(ring.halves[1].bar.maxValue, 438, "against the size it landed with")
    equal(ring.gate.value, 200)
    state.auras = {}
    state.emit("UNIT_AURA", "player")
    equal(ring.shown, false, "broken early: gone at once, also in combat")
end)
test("on Classic with no amount anywhere, the crescent drains with the time left", function()
    local state = fixture({classic = true})
    local ring = state.ring()
    -- A rank BASE_ABSORB does not know (Anniversary's rank 11), with empty points.
    classicAura(state, 25217, 30)
    state.auras[1].points = {}
    state.cast(25217)
    equal(ring.shown, true)
    equal(ring.halves[1].bar.shown, false)
    equal(ring.halves[1].timeBar.shown, true, "the time crescent")
    equal(ring.visible.alpha, 1)
    equal(ring.text.text, "", "no number")
    equal(ring.halves[1].timeBar.timer.duration.length, 30)
    equal(ring.halves[1].timeBar.timer.duration.ends, state.now + 30)
    equal(ring.halves[1].timeBar.timer.direction, 1, "draining")
    equal(ring.halves[1].timeBar.barColor[3], 0.85, "in the shield's color")
    local timer = ring.halves[1].timeBar.timer
    state.emit("UNIT_AURA", "player")
    equal(ring.halves[1].timeBar.timer, timer, "set once per shield, not again each refresh")
    local forced = fixture({class = "MAGE", classic = true, classicAmount = "time"})
    classicAura(forced, ICE_BARRIER, 60)
    forced.auras[1].points = {438}
    forced.cast(ICE_BARRIER)
    equal(forced.ring().halves[1].timeBar.shown, true, "\"time\" ignores points")
end)
test("on Classic \"log\" takes a cast's base absorb less what the combat log absorbed", function()
    local state = fixture({classic = true, classicAmount = "log"})
    local ring = state.ring()
    classicAura(state, 592, 30)
    state.cast(592)
    equal(ring.halves[1].bar.value, 88, "rank 2's base absorb")
    -- A melee hit: the absorbing spell and the amount are the last fields.
    state.combatLog = {1, "SPELL_ABSORBED", false, "Creature-1", "Wolf", 0, 0, "Player-1", "Me", 0, 0,
        "Player-2", "Priest", 0, 0, 592, "Power Word: Shield", 2, 30}
    state.emit("COMBAT_LOG_EVENT_UNFILTERED")
    equal(ring.halves[1].bar.value, 58)
    -- A spell hit, with a trailing critical flag.
    state.combatLog = {1, "SPELL_ABSORBED", false, "Creature-1", "Wolf", 0, 0, "Player-1", "Me", 0, 0,
        133, "Fireball", 4, "Player-2", "Priest", 0, 0, 592, "Power Word: Shield", 2, 20, false}
    state.emit("COMBAT_LOG_EVENT_UNFILTERED")
    equal(ring.halves[1].bar.value, 38)
    state.combatLog = {1, "SPELL_ABSORBED", false, "Creature-1", "Wolf", 0, 0, "Player-9", "Other", 0, 0,
        "Player-2", "Priest", 0, 0, 592, "Power Word: Shield", 2, 30}
    state.emit("COMBAT_LOG_EVENT_UNFILTERED")
    equal(ring.halves[1].bar.value, 38, "someone else's absorb is not yours")
    local function listens(fixtureState)
        for _, frame in ipairs(fixtureState.frames) do
            if frame.events.COMBAT_LOG_EVENT_UNFILTERED then return true end
        end
        return false
    end
    equal(listens(fixture({classic = true})), true, "\"auto\" listens on Classic too")
    equal(listens(fixture({classic = true, classicAmount = "time"})), false)
    equal(listens(fixture({classic = true, classicAmount = "points"})), false)
end)
test("on Era (absorb 0, empty points) \"auto\" shows the base absorb less what the log took", function()
    -- Found in client, Era 1.15.9: UnitGetTotalAbsorbs 0, Fire Ward's points {}.
    local state = fixture({class = "MAGE", classic = true})
    local ring = state.ring()
    classicAura(state, 543, 30)
    state.auras[1].points = {}
    state.cast(543)
    equal(ring.halves[1].bar.shown, true)
    equal(ring.halves[1].bar.value, 165, "Fire Ward rank 1")
    equal(ring.text.text.abbreviated, 165)
    state.combatLog = {1, "SPELL_ABSORBED", false, "Creature-1", "Imp", 0, 0, "Player-1", "Me", 0, 0,
        133, "Firebolt", 4, "Player-1", "Me", 0, 0, 543, "Fire Ward", 4, 40, false}
    state.emit("COMBAT_LOG_EVENT_UNFILTERED")
    equal(ring.halves[1].bar.value, 125, "a fire hit takes from the ward")
    equal(ring.halves[1].bar.maxValue, 165)
    -- A Power Word: Shield another player put on you: no cast of yours, so the buff's rank.
    local priest = fixture({class = "WARRIOR", classic = true})
    classicAura(priest, 592, 30)
    priest.emit("UNIT_AURA", "player")
    equal(priest.ring().shown, true)
    equal(priest.ring().halves[1].bar.value, 88, "rank 2 from the buff's spell ID")
end)
test("Forever keeps the client's secret absorb and never reads the Classic amount", function()
    local state = fixture({class = "MAGE", classicAmount = "log"})
    local ring = state.ring()
    state.cast(ICE_BARRIER)
    equal(ring.halves[1].bar.value, state.absorb, "the secret total, unread")
    equal(ring.halves[1].timeBar.shown, false)
    for _, frame in ipairs(state.frames) do
        equal(frame.events.COMBAT_LOG_EVENT_UNFILTERED, nil, "never the combat log on Forever")
    end
end)
test("Forever keeps Blizzard's engine for the icon row", function()
    local ring = fixture({class = "MAGE"}).ring()
    equal(ring.icons.kind, "AuraContainer")
    equal(ring.icons.template, "CustomAuraContainerTemplate")
    equal(ring.halves[1].crescents.kind, "AuraContainer")
end)

-- Dyre's Toolkit Profile (Toolkit 2.10.0) ------------------------------------------

local function otherProfile(shield, extra)
    local part = {shield = shield}
    for key, value in pairs(extra or {}) do part[key] = value end
    return {profiles = {["Alt - Forever"] = {class = "Mage", seen = 1, parts = {DyresShieldsUp = part},
        pending = {}}}}
end

test("DSU joins the toolkit's profile when the toolkit offers it", function()
    local state = fixture()
    local parts = state.toolkit.ProfileParts()
    equal(#parts, 1)
    equal(parts[1], "DyresShieldsUp")
    local saved = state.toolkitNS.db.profiles["Samara - Forever"].parts.DyresShieldsUp
    equal(saved.shield.scale, 100, "this character's settings saved in its profile")
    equal(saved.migratedFrom, nil)
end)
test("with a toolkit that has no profiles, DSU works as before", function()
    local state = fixture({noProfiles = true})
    equal(state.suf.available, true)
    equal(state.ring() ~= nil, true)
    equal(state.said("error"), false)
end)
test("Defaults for the profile are DSU's own defaults", function()
    local state = fixture({class = "MAGE", db = {migratedFrom = "MageToolsForever",
        shield = {scale = 140, textScale = 70, number = false}}})
    local ok, reload = state.toolkitNS.profile:CopyFrom(state.toolkit.PROFILE_DEFAULTS)
    equal(ok, true)
    equal(#reload, 0, "applied live, no reload")
    local shield = state.suf.db.shield
    equal(shield.scale, 100)
    equal(shield.textScale, 100)
    equal(shield.number, true)
    equal(shield.breakSoundKey, "fadingslow")
    equal(state.suf.db.migratedFrom, "MageToolsForever", "a character key stays")
    equal(state.ring().scale, 1, "the ring is its default size again")
end)
test("a copy from another character applies live and keeps this character's keys", function()
    local state = fixture({class = "MAGE", db = {migratedFrom = "MageToolsForever"},
        globals = {DyresToolkitDB = otherProfile({scale = 140, textScale = 120, iconScale = 80, number = false,
            breakSound = true, breakSoundKey = "magical", locked = false,
            position = {point = "CENTER", relativePoint = "BOTTOMLEFT", x = 300, y = 200}},
            {migratedFrom = "WarlockToolsForever"})}})
    local shield = state.suf.db.shield
    local ring = state.ring()
    equal(ring.dyre.store, shield)
    local ok, reload = state.toolkitNS.profile:CopyFrom("Alt - Forever")
    equal(ok, true)
    equal(#reload, 0, "applied live, no reload")
    equal(state.suf.db.shield, shield, "written in place: the widget's store is the same table")
    equal(shield.scale, 140)
    equal(shield.textScale, 120)
    equal(shield.number, false)
    equal(shield.breakSoundKey, "magical")
    equal(shield.locked, true, "the lock stays the toolkit's")
    equal(state.suf.db.migratedFrom, "MageToolsForever", "this character's own copy record stays")
    equal(ring.scale, 1.4, "the ring takes the copied size at once")
    equal(math.abs(ring.text:GetEffectiveScale() - 1.2) < 1e-9, true, "and the number its own")
    local point = ring.points[#ring.points]
    equal(point[3], "BOTTOMLEFT")
    equal(point[4], 300, "and the copied place")
    state.cast(ICE_BARRIER)
    equal(ring.text.text, "", "the number setting is live")
    equal(state.auraSoundCount ~= nil, true, "and the break sound")
    equal(state.auraSounds[state.auraSoundCount].info.soundFileName,
        "Interface\\AddOns\\DyresSounds\\Sounds\\MagicalDisappear.mp3")
end)
test("export and import carry DSU's settings, and a bad line changes nothing", function()
    local state = fixture({class = "MAGE", db = {shield = {scale = 130, iconScale = 60}}})
    local profile = state.toolkitNS.profile
    local line = profile:Export()
    contains(line, "DYRE2:profile:")
    state.settings[WIDGET_SCALE]:SetValue(70)
    equal(state.suf.db.shield.scale, 70)
    local ok = profile:Import(line)
    equal(ok, true)
    equal(state.suf.db.shield.scale, 130, "imported back")
    equal(state.suf.db.shield.iconScale, 60)
    equal(state.ring().scale, 1.3)
    local bad, why = profile:Import(line:sub(1, -3) .. "00")
    equal(bad, nil)
    equal(type(why), "string")
    equal(state.suf.db.shield.scale, 130, "a damaged line changes nothing")
    state.combat = true
    local refused = profile:CopyFrom(state.toolkit.PROFILE_DEFAULTS)
    equal(refused, nil)
    equal(state.suf.db.shield.scale, 130, "never in combat")
end)
test("a profile part that is not a settings table changes nothing", function()
    local state = fixture({class = "MAGE", db = {shield = {scale = 130}}})
    local line = state.toolkitNS.SerializeSettings("profile", {DyresShieldsUp = "not a table"})
    local ok = state.toolkitNS.profile:Import(line)
    equal(ok, nil)
    equal(state.suf.db.shield.scale, 130)
    local fine = state.toolkitNS.profile:Apply({DyresShieldsUp = {shield = {scale = 999, enabled = "yes"}}})
    equal(fine, true, "damaged values are repaired, not refused")
    equal(state.suf.db.shield.scale, 150)
    equal(state.suf.db.shield.enabled, true)
end)

-- Settings from Mage Tools Forever and Warlock Tools Forever -------------------------

local function mtfShield()
    return {enabled = false, locked = false, number = false, breakSound = true, breakSoundKey = "magical",
        scale = 130, textScale = 120, iconScale = 80,
        position = {point = "CENTER", relativePoint = "BOTTOMLEFT", x = 300, y = 200}}
end
local function copied(state, fragment)
    local count = 0
    for _, message in ipairs(state.messages) do
        if message:find("Copied your shield settings", 1, true) then
            count = count + 1
            contains(message, fragment)
        end
    end
    return count
end

test("a Mage's first DSU login copies MTF's shield settings once", function()
    local source = {shield = mtfShield(), locked = false}
    local state = fixture({class = "MAGE", globals = {MageToolsForeverDB = source}})
    local shield = state.suf.db.shield
    equal(shield.enabled, false)
    equal(shield.number, false)
    equal(shield.breakSound, true)
    equal(shield.breakSoundKey, "magical")
    equal(shield.scale, 130)
    equal(shield.textScale, 120)
    equal(shield.iconScale, 80)
    equal(shield.position.x, 300)
    equal(shield.locked, true, "the lock is the toolkit's, not copied")
    equal(state.suf.db.migratedFrom, "MageToolsForever")
    equal(copied(state, "from Mage Tools Forever."), 1, "said once")
    equal(state.ring().scale, 1.3, "the widget uses the copied size")
    local point = state.ring().points[#state.ring().points]
    equal(point[3], "BOTTOMLEFT")
    equal(point[4], 300, "and the copied place")
    -- The source is read, never written.
    equal(source.shield.locked, false)
    equal(source.shield.scale, 130)
    shield.position.x = 1
    equal(source.shield.position.x, 300, "a new table, not MTF's")
    -- The next login: DSU has its own settings now.
    local again = fixture({class = "MAGE", globals = {MageToolsForeverDB = {shield = mtfShield()}},
        db = state.suf.db})
    equal(copied(again, ""), 0, "never twice")
end)
test("a Warlock's first DSU login copies WTF's shield settings", function()
    local state = fixture({class = "WARLOCK", globals = {WarlockToolsForeverDB = {shield = mtfShield()}}})
    equal(state.suf.db.shield.scale, 130)
    equal(state.suf.db.migratedFrom, "WarlockToolsForever")
    equal(copied(state, "from Warlock Tools Forever."), 1)
end)
test("settings DSU already has win, and nothing is copied", function()
    local state = fixture({class = "MAGE", globals = {MageToolsForeverDB = {shield = mtfShield()}},
        db = {shield = {scale = 70}}})
    equal(state.suf.db.shield.scale, 70)
    equal(state.suf.db.migratedFrom, nil)
    equal(copied(state, ""), 0)
end)
test("only the player's class's AddOn counts", function()
    -- Both AddOns make a default shield table on every class.
    local state = fixture({class = "WARLOCK", globals = {MageToolsForeverDB = {shield = mtfShield()}}})
    equal(state.suf.db.shield.scale, 100, "a Mage AddOn's table on a Warlock is ignored")
    equal(copied(state, ""), 0)
    local priest = fixture({globals = {MageToolsForeverDB = {shield = mtfShield()},
        WarlockToolsForeverDB = {shield = mtfShield()}}})
    equal(priest.suf.db.shield.scale, 100, "no source for a Priest")
    equal(copied(priest, ""), 0)
end)
test("damaged copied settings are repaired", function()
    local state = fixture({class = "MAGE", globals = {MageToolsForeverDB = {shield = {enabled = "yes",
        scale = 999, textScale = "big", breakSoundKey = 7, position = {point = "LEFT", x = "far"}}}}})
    local shield = state.suf.db.shield
    equal(shield.enabled, true)
    equal(shield.scale, 150)
    equal(shield.textScale, 100)
    equal(shield.breakSoundKey, "fadingslow")
    equal(shield.position, nil, "a broken place is dropped")
    equal(state.suf.db.migratedFrom, "MageToolsForever")
    for _, broken in ipairs({"text", 5, {shield = "nope"}}) do
        local other = fixture({class = "MAGE", globals = {MageToolsForeverDB = broken}})
        equal(other.suf.db.shield.scale, 100, "no usable source: DSU's defaults")
        equal(copied(other, ""), 0)
    end
end)
test("with no source, a new character starts at DSU's defaults", function()
    local state = fixture({class = "MAGE"})
    equal(state.suf.db.shield.scale, 100)
    equal(state.suf.db.migratedFrom, nil)
    equal(copied(state, ""), 0)
    equal(fixture({db = {migratedFrom = 5}}).suf.db.migratedFrom, nil, "repaired on load")
end)

-- Default places (Dyre, 2026-12-08: his Priest's places, "make these the
-- defaults for new players"; existing players keep theirs).
local function placedAt(frame, x, y, what)
    local point = frame.points[#frame.points]
    equal(point[1], "CENTER", what)
    equal(point[3], "CENTER", what)
    equal(point[4], x, what)
    equal(point[5], y, what)
end

test("a new save starts with the ring and the lockout timers right of your character", function()
    local state = fixture({class = "PRIEST"})
    equal(state.suf.db.shield.position, nil, "no place saved: the default")
    equal(state.suf.db.shield.lockoutPosition, nil)
    equal(state.suf.db.placesKept, true)
    placedAt(state.ring(), 129, -196, "the ring")
    placedAt(state.lockFrame(), 245, 0, "the lockout timers")
end)

test("an older save with no place keeps the old default places, written once", function()
    local state = fixture({class = "PRIEST", db = {shield = {scale = 120}}})
    local shield = state.suf.db.shield
    equal(shield.position.x, 20, "the place it showed at")
    equal(shield.position.y, -20)
    equal(shield.lockoutPosition.x, -200)
    equal(shield.lockoutPosition.y, -20)
    placedAt(state.ring(), 20, -20, "the ring stays")
    placedAt(state.lockFrame(), -200, -20, "the lockout timers stay")
    -- /dsu reset goes to the new places, and the next login keeps them there.
    state.slash("reset")
    placedAt(state.ring(), 129, -196, "reset: the new place")
    placedAt(state.lockFrame(), 245, 0, "reset: the new place")
    local again = fixture({class = "PRIEST", db = state.suf.db})
    equal(again.suf.db.shield.position, nil, "written once, never again")
    equal(again.suf.db.shield.lockoutPosition, nil)
    placedAt(again.ring(), 129, -196, "after a reset and a reload")
end)

test("an older save with places keeps them; one with only the ring's place keeps the old timer place", function()
    local saved = {point = "CENTER", relativePoint = "BOTTOMLEFT", x = 1195.33, y = 403.89}
    local state = fixture({class = "PRIEST", db = {shield = {position = saved,
        lockoutPosition = {point = "CENTER", relativePoint = "BOTTOMLEFT", x = 1311.67, y = 600}}}})
    local shield = state.suf.db.shield
    equal(shield.position.x, 1195.33)
    equal(shield.position.relativePoint, "BOTTOMLEFT")
    equal(shield.lockoutPosition.x, 1311.67)
    local ringOnly = fixture({class = "PRIEST", db = {shield = {position = saved}}}).suf.db.shield
    equal(ringOnly.position.x, 1195.33, "the dragged ring stays")
    equal(ringOnly.lockoutPosition.x, -200, "the timers stay where they showed")
end)

test("profile Defaults use the new places", function()
    local state = fixture({class = "PRIEST", db = {shield = {scale = 140}}})
    placedAt(state.ring(), 20, -20, "before: the old place")
    local ok = state.toolkitNS.profile:CopyFrom(state.toolkit.PROFILE_DEFAULTS)
    equal(ok, true)
    equal(state.suf.db.shield.position, nil)
    equal(state.suf.db.shield.lockoutPosition, nil)
    placedAt(state.ring(), 129, -196, "Defaults")
    placedAt(state.lockFrame(), 245, 0, "Defaults")
end)

test("a first DSU login that copies MTF with no place keeps the ring at the old place", function()
    local source = mtfShield()
    source.position = nil
    local state = fixture({class = "MAGE", globals = {MageToolsForeverDB = {shield = source}}})
    equal(state.suf.db.shield.position.x, 20, "where Mage Tools Forever drew it")
    equal(state.suf.db.shield.lockoutPosition, nil, "MTF had no lockout timers: the new place")
end)

-- "Crescent side": right, left, or both (a player's request on CurseForge) ----------

local ARCS = "Interface\\AddOns\\DyresShieldsUp\\Textures\\ShieldArc"
local PAIR = 129

local function near(actual, expected, what)
    equal(math.abs(actual - expected) < 1e-6, true, (what or "value") .. ": " .. actual .. " for " .. expected)
end

-- A frame's center from the screen's (the mock's UIParent is 1000 x 800).
local function centerAt(state, frame, x, y, what)
    local centerX, centerY = state.absCenter(frame)
    near(centerX - 500, x, what)
    near(centerY - 400, y, what)
end

local function ringAt(state, x, y, what)
    centerAt(state, state.ring(), x, y, what)
end

local function choose(state, side)
    state.settings.DSU_SHIELD_SIDE:SetValue(side)
end

-- The halves shown, the outer crescent and the parent of the timed ones alike.
local function shownSides(state)
    local sides = {}
    for _, half in ipairs(state.ring().halves) do
        equal(half.anchor.shown, half.outer.shown, "both parts of a half")
        if half.anchor.shown then sides[#sides + 1] = half.side end
    end
    return table.concat(sides, ",")
end

-- Drops the ring there through the toolkit's own drag code.
local function dragRing(state, x, y)
    local ring = state.ring()
    local scale = ring:GetEffectiveScale()
    state.slash("unlock")
    ring.scripts.OnDragStart(ring)
    ring:ClearAllPoints()
    ring:SetPoint("CENTER", state.env.UIParent, "CENTER", x / scale, y / scale)
    ring.scripts.OnDragStop(ring)
    state.slash("lock")
end

test("the crescents are on the right by default, and an update changes nothing", function()
    local state = fixture({class = "PRIEST"})
    equal(state.suf.db.shield.side, "right")
    equal(state.suf.db.shield.places, nil)
    equal(shownSides(state), "right")
    local ring = state.ring()
    equal(ring.width, 160)
    centerAt(state, ring.halves[1].anchor, 129, -196, "the right half is the whole ring")
    centerAt(state, ring.foot, 129 + 48, -196 - 80 + 3.2, "the number under the foot on the right")
    local older = fixture({class = "PRIEST", db = {shield = {position = {point = "CENTER",
        relativePoint = "BOTTOMLEFT", x = 700, y = 300}}, placesKept = true}})
    equal(older.suf.db.shield.side, "right")
    ringAt(older, 200, -100, "an older save stays in place")
    local broken = fixture({db = {shield = {side = "up", places = {left = {x = "far"}, top = {x = 1, y = 1}}}}})
    equal(broken.suf.db.shield.side, "right", "repaired")
    equal(broken.suf.db.shield.places, nil, "repaired")
end)

test("a test build's mirror switch is read once as the left side, its other place kept", function()
    local state = fixture({class = "PRIEST", db = {placesKept = true, shield = {mirror = true,
        position = {point = "CENTER", relativePoint = "CENTER", x = -160, y = 40}, otherPlace = {x = 210, y = -90}}}})
    local shield = state.suf.db.shield
    equal(shield.side, "left")
    equal(shield.mirror, nil)
    equal(shield.otherPlace, nil)
    ringAt(state, -160, 40)
    choose(state, "right")
    ringAt(state, 210, -90)
    equal(fixture({db = {shield = {mirror = false}}}).suf.db.shield.side, "right")
    equal(fixture({db = {shield = {side = "both", mirror = true}}}).suf.db.shield.side, "both", "the new choice wins")
end)

test("each half has every crescent, track, and timed bar in its own shape, filled from the bottom", function()
    for _, classic in ipairs({false, true}) do
        local state = fixture({class = "MAGE", classic = classic or nil})
        local ring = state.ring()
        for _, half in ipairs(ring.halves) do
            local suffix = half.side == "left" and "Left" or ""
            equal(half.background.texture, ARCS .. suffix)
            for _, bar in ipairs({half.bar, half.timeBar}) do
                equal(bar.statusBarTexture, ARCS .. suffix)
                equal(bar.orientation, "VERTICAL")
            end
            equal(half.sample.children[1].texture, ARCS .. "Inner" .. suffix, "the sample's")
            equal(half.sample.children[2].texture, ARCS .. "Innermost" .. suffix)
            equal(#half.crescents.slots, 3, "Mana Shield, Ice Block, and Blessing of Protection")
            for _, entry in ipairs({{"manashield", "Inner"}, {"iceblock", "Innermost"},
                {"blessingofprotection", "Innermost"}}) do
                local button = slotButton(half.crescents, entry[1])
                local bar = button.display.bar
                equal(button.children[1].texture, ARCS .. entry[2] .. suffix, "its track")
                equal(bar.statusBarTexture, ARCS .. entry[2] .. suffix)
                equal(bar.orientation, "VERTICAL")
                equal(bar.parent, button, "the engine takes only a bar inside its button")
                equal(bar.points[1][2], half.anchor)
                equal(table.concat(bar.barColor, ","),
                    table.concat(slotButton(ring.halves[1].crescents, entry[1]).display.bar.barColor, ","))
            end
            equal(half.crescents.slotAfterUnit, nil, "every slot is there before the unit")
            equal(half.crescents.unit, "player")
        end
        choose(state, "left")
        equal(shownSides(state), "left")
        centerAt(state, ring.foot, -129 - 48, -272.8, "the number's foot, as far from the other edge")
    end
end)

test("on both sides the same shield fills each, and the number and the icons show once, in the middle", function()
    local state = fixture({class = "PRIEST"})
    state.cast(POWER_WORD_SHIELD)
    state.combat = true
    choose(state, "both")
    local ring = state.ring()
    equal(shownSides(state), "right,left")
    for _, half in ipairs(ring.halves) do
        equal(half.bar.value, state.absorb, "the secret absorb, passed on unread")
        equal(half.bar.maxValue, state.absorb)
        equal(half.bar.barColor[3], 0.85, "Power Word: Shield white")
        centerAt(state, half.anchor, half.sign * PAIR, -196, "where that side's default is")
    end
    centerAt(state, ring.foot, 0, -272.8, "the one number, between the feet")
    equal(ring.textHolder.points[1][2], ring.foot)
    equal(ring.iconButtons.powerwordshield.points[1][2], ring.text, "the one icon row hangs from it")
    equal(ring.gate.points[1][2], ring.halves[2].anchor, "the minimum's clip spans from the left half")
    equal(ring.gate.points[2][2], ring.halves[1].anchor, "to the right one")
    -- The sample, on both.
    state.combat = false
    state.slash("unlock")
    for _, half in ipairs(ring.halves) do
        equal(half.sample.shown, true)
        equal(half.bar.value, 1)
    end
    state.slash("lock")
    equal(ring.halves[2].sample.shown, false)
end)

test("on Classic both sides drain Mana Shield and a timed outer crescent alike", function()
    local state = fixture({class = "MAGE", classic = true, db = {shield = {side = "both"}}})
    classicAura(state, 1463, 60)
    state.emit("UNIT_AURA", "player")
    for _, half in ipairs(state.ring().halves) do
        local button = slotButton(half.crescents, "manashield")
        equal(button.shown, true)
        equal(button.display.bar.value, 60)
    end
    local timed = fixture({class = "MAGE", classic = true, classicAmount = "time", db = {shield = {side = "both"}}})
    timed.cast(ICE_BARRIER)
    for _, half in ipairs(timed.ring().halves) do
        equal(half.timeBar.shown, true)
        equal(half.bar.shown, false)
        equal(half.timeBar.timer ~= nil or half.timeBar.value ~= nil, true, "its time left")
    end
end)

test("each choice keeps its own place, also across a drag, a size change, and a reload", function()
    local state = fixture({class = "PRIEST"})
    dragRing(state, 210, -90)
    choose(state, "left")
    ringAt(state, -210, -90, "across the screen's middle")
    dragRing(state, -160, 40)
    choose(state, "both")
    ringAt(state, 0, -196, "the pair's default place")
    dragRing(state, 30, 60)
    choose(state, "right")
    ringAt(state, 210, -90, "the right side's place comes back")
    state.settings[WIDGET_SCALE]:SetValue(150)
    choose(state, "left")
    ringAt(state, -160, 40, "the left side's, at the new size")
    choose(state, "both")
    ringAt(state, 30, 60, "and the pair's")
    local again = fixture({class = "PRIEST", db = state.suf.db})
    equal(shownSides(again), "right,left")
    ringAt(again, 30, 60, "after a reload")
    choose(again, "left")
    ringAt(again, -160, 40)
    choose(again, "right")
    ringAt(again, 210, -90)
end)

test("the pair is one frame: it drags together, and its gap holds at every size", function()
    local state = fixture({class = "PRIEST"})
    choose(state, "both")
    local ring = state.ring()
    dragRing(state, 40, -20)
    for _, size in ipairs({100, 50, 150, 100}) do
        state.settings[WIDGET_SCALE]:SetValue(size)
        ringAt(state, 40, -20, "the middle stays")
        for _, half in ipairs(ring.halves) do
            centerAt(state, half.anchor, 40 + half.sign * PAIR, -20, "each side's center stays, at " .. size)
        end
        near(ring.width * ring.scale, 2 * PAIR + 160 * size / 100, "the outline holds the pair")
        equal(ring.height, 160)
    end
    local again = fixture({class = "PRIEST", db = state.suf.db})
    equal(again.ring().width, 160 + 2 * PAIR, "from the login on")
    choose(again, "right")
    equal(again.ring().width, 160, "and back to one side")
    centerAt(again, again.ring().halves[1].anchor, 129, -196, "the right side's place")
end)

test("a ring already dragged to the left stays there as Left", function()
    local state = fixture({class = "PRIEST"})
    dragRing(state, -180, -60)
    choose(state, "left")
    ringAt(state, -180, -60, "already on the left")
    choose(state, "right")
    ringAt(state, -180, -60, "back: where it was")
    -- By way of both, the other single side's place still decides.
    local byBoth = fixture({class = "PRIEST"})
    dragRing(byBoth, 210, -90)
    choose(byBoth, "both")
    choose(byBoth, "left")
    ringAt(byBoth, -210, -90)
    -- A pair from the start has neither: the side's default.
    local pair = fixture({class = "PRIEST", db = {placesKept = true, shield = {side = "both"}}})
    ringAt(pair, 0, -196)
    choose(pair, "left")
    ringAt(pair, -129, -196)
end)

test("the older default place and a free-form saved place change sides too", function()
    local state = fixture({class = "PRIEST", db = {shield = {scale = 150}}})
    ringAt(state, 30, -30, "20, -20 in the ring's own units")
    choose(state, "left")
    ringAt(state, -30, -30)
    local free = fixture({class = "PRIEST", db = {shield = {position = {point = "CENTER", relativePoint = "LEFT",
        x = 600, y = 10}}}})
    choose(free, "left")
    ringAt(free, -100, 10)
    choose(free, "right")
    ringAt(free, 100, 10)
end)

test("changing sides reads the ring's place from its anchor, never with GetCenter", function()
    -- GetCenter can make the client lay out Blizzard's frames and taint them.
    local state = fixture({class = "PRIEST"})
    local calls = 0
    for _, frame in ipairs({state.ring(), state.env.UIParent}) do
        frame.GetCenter = function() calls = calls + 1 end
    end
    for _, side in ipairs({"both", "left", "both", "right"}) do choose(state, side) end
    equal(calls, 0)
    ringAt(state, 129, -196)
end)

test("/dsu reset uses the shown side's default place; profile Defaults go back to the right", function()
    local state = fixture({class = "PRIEST"})
    dragRing(state, 210, -90)
    for side, x in pairs({left = -129, both = 0}) do
        choose(state, side)
        dragRing(state, 55, 66)
        state.slash("reset")
        ringAt(state, x, -196, side)
        equal(state.suf.db.shield.places, nil)
        equal(state.suf.db.shield.side, side, "the choice stays")
    end
    choose(state, "both")
    equal(state.toolkitNS.profile:CopyFrom(state.toolkit.PROFILE_DEFAULTS), true)
    equal(state.suf.db.shield.side, "right")
    equal(shownSides(state), "right")
    equal(state.ring().width, 160)
    ringAt(state, 129, -196, "Defaults")
    -- A save with a side and no place (hand-edited or imported).
    ringAt(fixture({class = "PRIEST", db = {shield = {side = "left"}, placesKept = true}}), -129, -196)
end)

test("the lockout timers stay in place, clear of every side's default place", function()
    local function clear(state, what)
        local boxX, boxY = state.absCenter(state.lockFrame())
        for _, half in ipairs(state.ring().halves) do
            if half.anchor.shown then
                local x, y = state.absCenter(half.anchor)
                equal(math.abs(x - boxX) >= (160 + 170) / 2 or math.abs(y - boxY) >= (160 + 164) / 2, true,
                    what .. " " .. half.side)
            end
        end
    end
    for _, case in ipairs({{"new", nil, 245, 0}, {"older", {shield = {}}, -200, -20}}) do
        local state = fixture({class = "PRIEST", db = case[2]})
        if case[1] == "older" then state.slash("reset") end
        state.suf.db.shield.lockoutPosition = {point = "CENTER", relativePoint = "CENTER", x = case[3], y = case[4]}
        state.toolkit.ReapplyWidgets("DyresShieldsUp")
        for _, side in ipairs({"right", "left", "both"}) do
            choose(state, side)
            clear(state, case[1] .. " " .. side)
            placedAt(state.lockFrame(), case[3], case[4], "the timers do not move")
        end
    end
end)

test("Crescent side is a dropdown of three that greys with the display", function()
    local state = fixture({class = "PRIEST"})
    local row
    for _, page in pairs(state.categories) do
        for _, initializer in ipairs(page.initializers) do
            if initializer.setting.variable == "DSU_SHIELD_SIDE" then row = initializer end
        end
    end
    equal(row ~= nil, true, "its row")
    local labels = {}
    for index, choice in ipairs(row.choices()) do labels[index] = choice.value .. "=" .. choice.label end
    equal(table.concat(labels, ","), "right=Right,left=Left,both=Both")
    equal(state.settings.DSU_SHIELD_SIDE:GetValue(), "right")
    equal(row.modifyPredicates[1](), true)
    state.settings.DSU_SHIELD_ENABLED:SetValue(false)
    equal(row.modifyPredicates[1](), false)
end)

-- Dyre's Toolkit's arc ring (Toolkit 2.30.0) ---------------------------------------

local function laneFixture(options)
    options = options or {}
    options.arcRing = true
    local state = fixture(options)
    equal(state.hasArcRing, true, "the toolkit folder has the arc ring")
    return state
end

local function shieldsLane(state)
    return (state.toolkit.ArcLane("shields"))
end

local function laneReport(state)
    return state.toolkit.ArcRingReport():match("shields (%a+)")
end

test("with the arc ring the crescents draw in its shields lane, and DSU makes no ring widget", function()
    local state = laneFixture({class = "PRIEST"})
    local ring, lane = state.ring(), shieldsLane(state)
    equal(ring.inLane, true)
    equal(ring.parent, lane.frame, "drawn on the lane's frame")
    equal(ring.points[1][1], "CENTER")
    equal(ring.points[1][2], lane.frame)
    equal(ring.width, 160, "at the art's own size")
    equal(ring:GetScale(), 1, "the ring sizes it, not DSU")
    local widgets = state.toolkit.Widgets("DyresShieldsUp")
    equal(#widgets, 1, "only the lockout timers")
    equal(widgets[1], state.lockFrame())
    equal(state.suf.shieldWidget, nil)
    equal(laneReport(state), "on")
    -- The crescents' ring center is your character, the ring's center (0, -20).
    local display = state.suf.ShieldDisplay
    equal(display.LANE_OFFSET, 77.5)
    centerAt(state, ring, 0, -20, "the display on the ring's center")
    equal(shownSides(state), "right")
    centerAt(state, ring.halves[1].anchor, 77.5, -20, "the right half's square")
    centerAt(state, ring.foot, 125.5, -96.8, "the number under the right foot")
    choose(state, "left")
    equal(shownSides(state), "left")
    centerAt(state, ring.halves[2].anchor, -77.5, -20, "the left half's square, mirrored")
    centerAt(state, ring.foot, -125.5, -96.8, "the number under the left foot")
    choose(state, "both")
    equal(shownSides(state), "right,left")
    centerAt(state, ring.halves[1].anchor, 77.5, -20)
    centerAt(state, ring.halves[2].anchor, -77.5, -20)
    centerAt(state, ring.foot, 0, -96.8, "the one number, between the feet")
    centerAt(state, ring, 0, -20, "no side moves the ring")
    equal(state.suf.db.shield.position, nil, "no place of DSU's saved")
end)

test("the shields lane's numbers are the crescents' reach from your character", function()
    local state = laneFixture()
    local display = state.suf.ShieldDisplay
    local spec
    for _, lane in ipairs(state.toolkit.ARC_RING_LANES) do
        if lane.key == "shields" then spec = lane end
    end
    equal(spec ~= nil, true, "the toolkit's shields lane")
    near(display.LANE_INNER, 96.25, "the innermost crescent's inside, 77 texels")
    near(display.LANE_OUTER, 147.5, "the outer crescent's outside, 118 texels")
    -- Past the lane's own numbers, into the room the proc arcs' art leaves:
    -- the nearest look (Shadow) starts 122 lane units out, at 143 / 122.
    equal(display.LANE_INNER >= spec.inner, true, "clear of the counter's lane")
    near(display.LANE_OUTER - spec.outer, 7.5)
    near(display.LANE_OFFSET, (64 - 2) * 160 / 128)
end)

test("the shields lane takes room only while Shield display is on and DSU draws it", function()
    local state = laneFixture({class = "PRIEST"})
    equal(laneReport(state), "on")
    state.cast(POWER_WORD_SHIELD)
    equal(laneReport(state), "on", "a shield coming changes nothing")
    state.settings.DSU_SHIELD_ENABLED:SetValue(false)
    equal(laneReport(state), "off")
    state.settings.DSU_SHIELD_ENABLED:SetValue(true)
    equal(laneReport(state), "on")
    -- In combat the toolkit lays the ring out once combat ends.
    state.combat = true
    state.settings.DSU_SHIELD_ENABLED:SetValue(false)
    state.combat = false
    state.emit("PLAYER_REGEN_ENABLED")
    equal(laneReport(state), "off")
    -- A newer copy elsewhere draws the display: DSU's lane stays off.
    local elsewhere = laneFixture({class = "MAGE",
        shieldCopies = {{addon = "MageToolsForever", before = true, runs = true, version = 20}}})
    equal(elsewhere.suf.ShieldDisplay.IsOwner(), false)
    equal(laneReport(elsewhere), "off")
end)

test("the ring takes your saved place and size once, moved to the crescents' center", function()
    local function store(state) return state.env.DyresToolkitCharDB.arcRing end
    local right = laneFixture({db = {shield = {position = {point = "CENTER", relativePoint = "CENTER", x = 100,
        y = 50}, scale = 120}}})
    equal(store(right).adopted, true)
    centerAt(right, right.ring(), 22.5 * 1.2, 50 * 1.2, "the ring's center, 77.5 left of their square")
    equal(store(right).scale, 120)
    equal(right.suf.db.shield.position.x, 100, "DSU's own place stays as it was")
    centerAt(right, right.ring().halves[1].anchor, 100 * 1.2, 50 * 1.2, "the crescents stay where they were")
    local left = laneFixture({db = {shield = {side = "left", position = {point = "CENTER", relativePoint = "CENTER",
        x = -100, y = 50}}}})
    centerAt(left, left.ring(), -22.5, 50, "mirrored")
    local both = laneFixture({db = {shield = {side = "both", position = {point = "CENTER",
        relativePoint = "CENTER", x = 0, y = -196}}}})
    centerAt(both, both.ring(), 0, -196, "both: the pair's middle")
    local fresh = laneFixture()
    equal(store(fresh).adopted, nil, "a ring you never moved: nothing to take, the proc arcs may")
    centerAt(fresh, fresh.ring(), 0, -20, "the ring's own default place")
end)

test("Arc size takes Display size's place; Text size and Icon size stay DSU's", function()
    local state = laneFixture({class = "PRIEST"})
    local order, arc = {}, nil
    for _, initializer in ipairs(state.categories[PAGE].initializers) do
        local variable = initializer.setting and initializer.setting.variable
        if variable and variable:find("^DYRE_") then
            order[#order + 1] = initializer.setting.name
            if variable == "DYRE_DYRESTOOLKIT_ARCRING_SCALE_DSU" then arc = initializer end
        end
    end
    equal(table.concat(order, ", "), "Arc size, Text size, Icon size, Timer size")
    equal(state.settings[WIDGET_SCALE], nil, "no Display size of DSU's")
    equal(arc ~= nil, true, "the ring's row, named for DSU's page")
    state.settings.DYRE_DYRESTOOLKIT_ARCRING_SCALE_DSU:SetValue(130)
    local ring = state.ring()
    near(ring:GetEffectiveScale(), 1.3, "the crescents follow the ring")
    equal(state.suf.db.shield.scale, 100, "DSU's own size is not used")
    state.settings.DYRE_DYRESSHIELDSUP_SHIELD_TEXTSCALE:SetValue(120)
    equal(state.suf.db.shield.textScale, 120)
    near(ring.text:GetEffectiveScale(), 1.3 * 1.2, "the number: the ring's size, then its own")
    equal(arc.modifyPredicates[#arc.modifyPredicates](), true)
    state.settings.DSU_SHIELD_ENABLED:SetValue(false)
    equal(arc.modifyPredicates[#arc.modifyPredicates](), false, "greyed with the display")
end)

test("with the arc ring /dsu unlock shows the sample in the lane, and /dsu reset puts the ring back", function()
    local state = laneFixture({class = "PRIEST", db = {shield = {position = {point = "CENTER",
        relativePoint = "CENTER", x = 100, y = 50}}}})
    local ring = state.ring()
    local widget = state.toolkit.ArcRingWidget()
    equal(ring.shown, false)
    state.slash("unlock")
    equal(state.suf.db.shield.locked, false)
    equal(ring.shown, true)
    equal(ring.halves[1].sample.shown, true)
    equal(ring.mouse ~= true, true, "the ring takes the drag, not the crescents")
    equal(ring.mover, nil, "no outline of DSU's own")
    equal(widget.dyre.mover.shown, true, "the ring's outline")
    state.slash("lock")
    equal(state.suf.db.shield.locked, true)
    equal(ring.halves[1].sample.shown, false)
    state.slash("reset")
    equal(state.env.DyresToolkitCharDB.arcRing.position, nil, "the ring at its default place")
    centerAt(state, ring, 0, -20)
    contains(state.last(), "default place")
end)

test("with the arc ring a shield fills both sides, and a side change in combat moves no frame of the ring", function()
    local state = laneFixture({class = "PRIEST"})
    local ring, lane = state.ring(), shieldsLane(state)
    state.cast(POWER_WORD_SHIELD)
    state.combat = true
    choose(state, "both")
    for _, half in ipairs(ring.halves) do
        equal(half.bar.value, state.absorb, "the secret absorb, passed on unread")
        equal(half.bar.barColor[3], 0.85, "Power Word: Shield white")
    end
    equal(ring.points[1][2], lane.frame, "still on the lane, where it started")
    equal(#ring.points, 1)
    equal(laneReport(state), "on")
end)

test("with the arc ring the lockout timers stay clear of every side", function()
    local state = laneFixture({class = "PRIEST"})
    local boxX, boxY = state.absCenter(state.lockFrame())
    for _, side in ipairs({"right", "left", "both"}) do
        choose(state, side)
        for _, half in ipairs(state.ring().halves) do
            if half.anchor.shown then
                local x, y = state.absCenter(half.anchor)
                equal(math.abs(x - boxX) >= (160 + 170) / 2 or math.abs(y - boxY) >= (160 + 164) / 2, true,
                    side .. " " .. half.side)
            end
        end
    end
end)

test("with the arc ring /dsu debug_shield says the display is in the lane", function()
    local state = laneFixture()
    state.clear()
    state.slash("debug_shield")
    contains(table.concat(state.messages, "|"), "lane=true")
end)

-- Hosts of the shared display without widgets (MTF and WTF 1.1.0) ----------------

test("a v9-style host keeps its toolkit drag and save, and a size change keeps the center", function()
    local state = fixture({class = "MAGE",
        shieldCopies = {{addon = "MageToolsForever", before = true, runs = true, layout = "v9"}}})
    local copy = state.copies.MageToolsForever
    equal(copy.ShieldDisplay.IsOwner(), true, "the first registered wins a tie")
    local ring = copy.ShieldDisplay.frame
    equal(ring.dyre, nil, "not a widget")
    for _, widget in ipairs(state.toolkit.Widgets("DyresShieldsUp")) do
        equal(widget.dyre.widgetKey ~= "shield", true, "DSU adopts no ring it does not draw")
    end
    copy.settings.position = {point = "CENTER", relativePoint = "CENTER", x = 100, y = 50}
    copy.ShieldDisplay.ResetPosition()
    copy.settings.position = {point = "CENTER", relativePoint = "CENTER", x = 100, y = 50}
    ring:ClearAllPoints()
    ring:SetPoint("CENTER", state.env.UIParent, "CENTER", 100, 50)
    local x, y = state.center(ring)
    copy.settings.scale = 150
    copy.ShieldDisplay.Refresh()
    equal(ring.scale, 1.5)
    local afterX, afterY = state.center(ring)
    equal(math.abs(afterX - x) < 0.01 and math.abs(afterY - y) < 0.01, true, "grows from its center")
    equal(copy.settings.position.relativePoint, "BOTTOMLEFT", "the display saves the new place")
    copy.ShieldDisplay.Refresh()
    equal(copy.settings.position.relativePoint, "BOTTOMLEFT", "an unchanged size moves nothing")
    -- The next toolkit drag saves through the host's save.
    state.toolkit.Unlock()
    copy.settings.locked = false
    copy.ShieldDisplay.Refresh()
    ring.scripts.OnDragStart(ring)
    equal(ring.moving, true, "registered with the toolkit")
    ring:ClearAllPoints()
    ring:SetPoint("CENTER", state.env.UIParent, "CENTER", -100, 0)
    ring.scripts.OnDragStop(ring)
    equal(ring.moving, false)
    local position = copy.settings.position
    equal(position.relativePoint, "BOTTOMLEFT")
    equal(math.abs(position.x * 1.5 - 350) < 0.01, true, "saved where it was dropped, in its own units")
end)
test("a host with no layout drags freely, and a size change keeps the center", function()
    local state = fixture({class = "MAGE",
        shieldCopies = {{addon = "MageToolsForever", before = true, runs = true}}})
    local copy = state.copies.MageToolsForever
    local ring = copy.ShieldDisplay.frame
    equal(ring.points[1][1], "CENTER", "placed at its default")
    local x, y = state.center(ring)
    copy.settings.scale = 70
    copy.ShieldDisplay.Refresh()
    local afterX, afterY = state.center(ring)
    equal(math.abs(afterX - x) < 0.01 and math.abs(afterY - y) < 0.01, true, "shrinks to its center")
    copy.settings.locked = false
    copy.ShieldDisplay.Refresh()
    equal(ring.mouse, true)
    equal(ring.mover.shown, true, "its own outline")
    ring.scripts.OnDragStart(ring)
    ring:ClearAllPoints()
    ring:SetPoint("LEFT", state.env.UIParent, "LEFT", 10, 0)
    ring.scripts.OnDragStop(ring)
    equal(copy.settings.position.point, "LEFT", "saved as dropped")
    copy.ShieldDisplay.ResetPosition()
    equal(copy.settings.position, nil)
end)
test("a saved place in a scaled ring lands where it was at login", function()
    local state = fixture({class = "MAGE", shieldCopies = {{addon = "MageToolsForever", before = true, runs = true,
        settings = {scale = 150, position = {point = "CENTER", relativePoint = "BOTTOMLEFT", x = 200, y = 100}}}}})
    local ring = state.copies.MageToolsForever.ShieldDisplay.frame
    local x, y = state.center(ring)
    equal(x, 300)
    equal(y, 150, "the saved offsets are in the ring's own scaled units")
end)

-- Other AddOns shipping the display -------------------------------------------------

test("with Mage Tools Forever on a Priest, DSU draws the ring", function()
    local state = fixture({shieldCopies = {{addon = "MageToolsForever", before = true}}})
    equal(state.suf.ShieldDisplay.IsOwner(), true, "MTF stays off on a Priest, so its copy takes no part")
    equal(state.ring() ~= nil, true)
end)
test("with Mage Tools Forever running too, only one ring shows, and DSU says where", function()
    local state = fixture({class = "MAGE",
        shieldCopies = {{addon = "MageToolsForever", before = true, runs = true}}})
    equal(state.suf.ShieldDisplay.IsOwner(), false, "the first registered wins a tie")
    equal(state.ring(), nil, "DSU draws nothing")
    equal(state.copies.MageToolsForever.ShieldDisplay.frame ~= nil, true)
    equal(state.said("Mage Tools Forever shows the shield display right now, so change it there."), true,
        "the AddOn's title, not its folder")
    state.clear()
    state.slash("unlock")
    contains(state.last(), "Mage Tools Forever shows the shield display")
    state.slash("options")
    contains(state.last(), "Mage Tools Forever shows the shield display")
    local page = state.categories[PAGE]
    for _, initializer in ipairs(page.initializers) do
        equal(initializer.modifyPredicates[1](), false, initializer.setting.variable .. " is greyed out")
        contains(initializer.tooltip, "Mage Tools Forever shows the shield display right now, so change it there.")
    end
    -- Every switch on, so only the owner check is left.
    local alone = fixture({db = {shield = {breakSound = true}}})
    for _, initializer in ipairs(alone.categories[PAGE].initializers) do
        local predicate = initializer.modifyPredicates[1]
        equal(predicate == nil or predicate(), true, "not greyed while DSU draws the ring")
        equal(initializer.tooltip:find("shows the shield display", 1, true), nil)
        -- Player text only: no other AddOn named, no version history, and one
        -- sentence (the Sound list also says what to install when it is empty).
        local sentences = select(2, initializer.tooltip:gsub("%.%s", "")) + 1
        equal(sentences <= (initializer.setting.name == "Sound" and 2 or 1), true,
            initializer.setting.name .. ": " .. initializer.tooltip)
        equal(initializer.tooltip:find("Tools Forever", 1, true), nil, initializer.setting.name)
        equal(initializer.tooltip:find("%d+%.%d+%.%d+"), nil, initializer.setting.name)
    end
end)
test("the kept display size slider has the gold default mark; an older Toolkit gives none", function()
    local function sizeSlider(state)
        for _, initializer in ipairs(state.categories[PAGE].initializers) do
            if initializer.setting and initializer.setting.variable == "DSU_SHIELD_SCALE" then
                return initializer
            end
        end
    end
    local copies = {{addon = "MageToolsForever", before = true, runs = true}}
    local state = fixture({class = "MAGE", shieldCopies = copies})
    local slider = sizeSlider(state)
    equal(slider ~= nil, true, "the slider that keeps the saved size")
    local display = state.suf.ShieldDisplay
    equal(slider.dyreDefault.min, display.SCALE_MIN)
    equal(slider.dyreDefault.max, display.SCALE_MAX)
    equal(slider.dyreDefault.default, display.DEFAULT_SCALE)
    equal(slider.dyreDefault.default, 100)
    equal(slider.modifyPredicates[1](), false, "still greyed while the copy draws the ring")
    local old = fixture({class = "MAGE", shieldCopies = {{addon = "MageToolsForever", before = true, runs = true}},
        noTick = true})
    local plain = sizeSlider(old)
    equal(plain ~= nil, true, "the slider is still there")
    equal(plain.dyreDefault, nil, "no mark")
end)
test("a newer copy elsewhere takes over; DSU takes over from an older one", function()
    local newer = fixture({shieldCopies = {{addon = "MageToolsForever", before = true, runs = true,
        version = 20}}})
    equal(newer.suf.ShieldDisplay.IsOwner(), false)
    local older = fixture({shieldCopies = {{addon = "WarlockToolsForever", runs = true, version = 2}}})
    equal(older.suf.ShieldDisplay.IsOwner(), true)
    equal(older.ring() ~= nil, true)
    equal(older.copies.WarlockToolsForever.said[1],
        "Dyre's Shields Up shows the shield display right now, so change it there.", "the title, not the folder")
    -- With no readable title, the folder name.
    equal(older.suf.ShieldDisplay.ShownByText("SomeOtherAddOn"),
        "SomeOtherAddOn shows the shield display right now, so change it there.")
end)

-- Proc overlays (Phase 0: the catalog moved here from MTF and WTF) ------------------

-- Proc cues moved to Dyre's Buff Reminders (1.5.0) ---------------------------------

local MOVED_LINE = "DSU: Proc arcs and sounds moved to Dyre's Buff Reminders."
local MOVED_ROW = "Proc cues moved to Dyre's Buff Reminders"

local function saidCount(state, line)
    local count = 0
    for _, message in ipairs(state.messages) do
        if message == line then count = count + 1 end
    end
    return count
end
local function movedRow(state)
    for _, button in ipairs(state.categories[PAGE].buttons) do
        if button.name == MOVED_ROW then return button end
    end
end
-- A 1.4.x character's saved proc data (Toolkit SanitizeProcs' shape: a switch
-- for every catalog key on every character).
local function legacyDB(arcOn)
    local keys = {"missilebarrage", "fingersoffrost", "nightfall", "decimation", "druidclearcasting",
        "shamanclearcasting", "overpower", "revenge"}
    local arc, sound, sounds = {}, {}, {}
    for _, key in ipairs(keys) do
        arc[key], sound[key], sounds[key] = arcOn, false, "alertselect"
    end
    return {procs = {arc = arc, sound = sound, sounds = sounds, position = {point = "CENTER", x = 0, y = 40},
        scale = 120}, procIDs = {missilebarrage = 400589}, procsWithSAO = true}
end
local function copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for key, item in pairs(value) do result[key] = copy(item) end
    return result
end
local function same(actual, expected, context)
    if type(expected) ~= "table" then
        equal(actual, expected, context)
        return
    end
    equal(type(actual), "table", context)
    for key, item in pairs(expected) do same(actual[key], item, context .. "." .. tostring(key)) end
    for key in pairs(actual) do equal(expected[key] ~= nil, true, context .. ": no new key " .. tostring(key)) end
end

test("procs moved: no proc engine, rows, widget, or command in DSU", function()
    local state = fixture({class = "MAGE", db = legacyDB(true)})
    equal(state.suf.procs, nil, "no handle")
    equal(state.suf.PROCS, nil, "no catalog")
    equal(state.suf.InitializeProcs, nil)
    for variable in pairs(state.settings) do
        equal(variable:find("PROC", 1, true), nil, variable .. ": no proc setting")
    end
    for _, widget in ipairs(state.toolkit.Widgets("DyresShieldsUp")) do
        equal(widget.dyre.widgetKey == "shield" or widget.dyre.widgetKey == "lockouts", true,
            "the shield display and the lockout timers are DSU's widgets")
    end
    if type(state.toolkit.KindOwner) == "function" then
        equal(state.toolkit.KindOwner("proc:missilebarrage"), nil, "no proc claim")
    end
    state.clear()
    state.slash("debug_procs")
    contains(state.last(), "Use /dsu, /dsu options")
    equal(state.last():find("debug_procs", 1, true), nil, "the usage no longer names it")
    state.clear()
    state.slash("reset")
    equal(saidCount(state, "DSU: Proc arcs moved back to their default place."), 0)
end)
test("procs moved: one chat line, once per character, only where a proc was on", function()
    local db = legacyDB(true)
    local state = fixture({class = "MAGE", db = db})
    equal(saidCount(state, MOVED_LINE), 1, "said at login")
    equal(state.suf.db.procsMovedNoted, true)
    local again = fixture({class = "MAGE", db = state.suf.db})
    equal(saidCount(again, MOVED_LINE), 0, "never again on this character")
    -- A Warrior with Overpower on.
    local warrior = legacyDB(false)
    warrior.procs.arc.overpower = true
    equal(saidCount(fixture({class = "WARRIOR", db = warrior}), MOVED_LINE), 1)
    -- A sound on counts too.
    local sound = legacyDB(false)
    sound.procs.sound.nightfall = true
    equal(saidCount(fixture({class = "WARLOCK", db = sound}), MOVED_LINE), 1)
    -- No line: a class without procs (1.4.x saved every key there too), every
    -- proc of the class off, a character DSU 1.4.x never saw, or damaged data.
    for _, case in ipairs({
        {class = "PRIEST", db = legacyDB(true)},
        {class = "MAGE", db = legacyDB(false)},
        {class = "MAGE"},
        {class = "MAGE", db = {procs = "damaged"}},
        {class = "MAGE", db = {procs = {arc = "damaged", sound = 3}}},
    }) do
        local quiet = fixture(case)
        equal(saidCount(quiet, MOVED_LINE), 0, case.class)
        equal(quiet.suf.db.procsMovedNoted, true, "marked as said")
    end
end)
test("procs moved: the 1.4.x proc data stays for Dyre's Buff Reminders to import", function()
    local db = legacyDB(true)
    db.procIDs.decimation = "damaged"
    local expected = {procs = copy(db.procs), procIDs = copy(db.procIDs), procsWithSAO = true}
    local state = fixture({class = "MAGE", db = db})
    for key, value in pairs(expected) do
        same(state.suf.db[key], value, key)
    end
    equal(state.suf.db.procs, db.procs, "the same table, never rebuilt")
    -- SanitizeDB never repairs or removes it, also when damaged.
    local damaged = state.suf.SanitizeDB({procs = "x", procIDs = 4, procsWithSAO = "yes"})
    equal(damaged.procs, "x")
    equal(damaged.procIDs, 4)
    equal(damaged.procsWithSAO, "yes")
    equal(state.suf.SanitizeDB({procsMovedNoted = "yes"}).procsMovedNoted, nil)
    same(state.suf.LEGACY_PROC_KEYS, {"procs", "procIDs", "procsWithSAO"}, "LEGACY_PROC_KEYS")
end)
test("procs moved: a profile copy never writes the 1.4.x proc data", function()
    local db = legacyDB(true)
    local state = fixture({class = "MAGE", db = db})
    local before = copy(state.suf.db.procs)
    local ok = state.toolkitNS.profile:Apply({DyresShieldsUp = {shield = {scale = 150},
        procs = {arc = {missilebarrage = false}}, procIDs = {}, procsWithSAO = false, procsMovedNoted = false}})
    equal(ok, true)
    equal(state.suf.db.shield.scale, 150, "the shield settings apply")
    same(state.suf.db.procs, before, "procs")
    equal(state.suf.db.procIDs.missilebarrage, 400589)
    equal(state.suf.db.procsWithSAO, true)
    equal(state.suf.db.procsMovedNoted, true)
    -- Nor is it saved in this character's profile.
    local saved = state.toolkitNS.db.profiles["Samara - Forever"].parts.DyresShieldsUp
    for _, key in ipairs({"procs", "procIDs", "procsWithSAO", "procsMovedNoted"}) do
        equal(saved[key], nil, key .. " is not in the profile")
    end
end)
test("procs moved: the settings row links to Dyre's Buff Reminders, greyed while it is missing", function()
    local state = fixture({class = "MAGE"})
    local row = movedRow(state)
    equal(row ~= nil, true, "the row")
    equal(row.buttonText, "Open Buff Reminders")
    contains(row.tooltip, "install it from CurseForge", "the note while missing")
    equal(row.modifyPredicates[1](), false, "greyed while missing")
    state.clear()
    row.onClick()
    contains(state.last(), "Proc arcs and sounds moved to Dyre's Buff Reminders: install it from CurseForge")
    -- Dyre's Buff Reminders joins the toolkit, also after the page is built.
    local opened = 0
    state.toolkit.RegisterAddOn({addon = "DyresBuffReminders", title = "Dyre's Buff Reminders",
        openSettings = function() opened = opened + 1 end})
    equal(row.modifyPredicates[1](), true, "live once it joins")
    row.onClick()
    equal(opened, 1, "opens its page")
    -- Every class gets the row, with or without old proc data.
    equal(movedRow(fixture({class = "PRIEST"})) ~= nil, true)
end)
test("procs moved: a Toolkit without AddSettingsLink gets no row, and the line still comes", function()
    local state = fixture({class = "MAGE", db = legacyDB(true), noLink = true})
    equal(movedRow(state), nil, "no row")
    equal(saidCount(state, MOVED_LINE), 1)
end)

-- Settings sections (Toolkit 2.17.0) ---------------------------------------------

local HOST_PREFIX = "DYRE_MAGETOOLSFOREVER__"

-- A host's Shield page (Mage Tools Forever's), with DSU's shield section on it.
local function hostPage(state)
    local page, layout = state.env.Settings.RegisterVerticalLayoutSubcategory(state.categories[PAGE].parent
        or state.newCategory("Dyre's AddOns"), "Mage Tools Forever: Shield")
    local drawn = state.toolkit.AddSettingsSection(page, layout,
        {addon = ADDON, key = "shield", host = "MageToolsForever"})
    return page, drawn
end

-- The sections test needs the toolkit that has them (../DyresToolkit 2.17.0);
-- the vendored copy is older, and DSU's page must then stay as it was.
local function sectionsToolkit(state)
    if (state.toolkit.SETTINGS_SECTIONS_VERSION or 0) >= 1 then return true end
    io.write("# skipped: the loaded Dyre's Toolkit has no settings sections\n")
    return false
end

test("DSU registers its shield section once its saved settings are repaired", function()
    local state = fixture()
    if not sectionsToolkit(state) then return end
    equal(table.concat(state.toolkit.SettingsSections(ADDON), ","), "shield")
    -- One name everywhere: the title hosts read is the switch's label.
    if type(state.toolkit.SettingsSectionTitle) == "function" then
        equal(state.toolkit.SettingsSectionTitle(ADDON, "shield"), "Shield display")
    end
    equal(state.settings.DSU_SHIELD_ENABLED.name, "Shield display")
end)

test("a host page shows every shield setting, named with the host's prefix", function()
    local state = fixture()
    if not sectionsToolkit(state) then return end
    -- The host page asks for the section's name on the Reset row (any
    -- toolkit; one without WIDGET_RESET_NAME ignores it).
    local resetNames = {}
    local addWidgetSettings = state.toolkit.AddWidgetSettings
    state.toolkit.AddWidgetSettings = function(category, layout, widget, opts)
        resetNames[#resetNames + 1] = opts and opts.resetName or "none"
        return addWidgetSettings(category, layout, widget, opts)
    end
    local page, drawn = hostPage(state)
    state.toolkit.AddWidgetSettings = addWidgetSettings
    equal(table.concat(resetNames, ","), "Shield display", "resetName on the host page")
    equal(drawn, "rows")
    local names = {}
    for _, initializer in ipairs(page.initializers) do
        local variable = initializer.setting.variable
        equal(variable:sub(1, #HOST_PREFIX), HOST_PREFIX, "prefixed: " .. variable)
        names[#names + 1] = initializer.setting.name
    end
    equal(table.concat(names, ", "),
        "Shield display, Show the absorb amount, Seal of Fury minimum, Sound when a shield ends, Sound, Crescent side, "
            .. "Show shield icons, "
            .. "Weakened Soul and Forbearance, Also on your target, Group members, Display size, "
            .. "Text size, Icon size")
    equal(#page.buttons, 1, "Reset size")
    equal(page.buttons[1].buttonText, "Reset size")
    -- The section's one name with a toolkit that can rename the Reset row;
    -- else the AddOn's title, as the toolkit's own row says.
    equal(page.buttons[1].name, state.toolkit.WIDGET_RESET_NAME and "Shield display" or "Dyre's Shields Up",
        "a host page's Reset size row")
    -- DSU's own page keeps its variables as named.
    for _, variable in ipairs({"DSU_SHIELD_ENABLED", "DSU_SHIELD_NUMBER", "DSU_SHIELD_BREAK_SOUND",
            "DSU_SHIELD_BREAK_SOUND_CHOICE", WIDGET_SCALE}) do
        equal(state.settings[variable].category, state.categories[PAGE], variable .. " on DSU's page")
    end
end)

test("a host page's rows write DSU's live settings, and DSU's page shows the change", function()
    local state = fixture()
    if not sectionsToolkit(state) then return end
    hostPage(state)
    local ring = state.ring()
    state.settings[HOST_PREFIX .. "DSU_SHIELD_NUMBER"]:SetValue(false)
    equal(state.suf.db.shield.number, false)
    equal(state.settings.DSU_SHIELD_NUMBER:GetValue(), false, "the same setting on DSU's page")
    state.settings[HOST_PREFIX .. WIDGET_SCALE]:SetValue(83)
    equal(state.suf.db.shield.scale, 85, "stepped by the widget")
    equal(ring.scale, 0.85)
    equal(state.settings[WIDGET_SCALE]:GetValue(), 85)
    state.settings[HOST_PREFIX .. "DYRE_DYRESSHIELDSUP_SHIELD_TEXTSCALE"]:SetValue(130)
    equal(state.suf.db.shield.textScale, 130)
    state.settings[HOST_PREFIX .. "DSU_SHIELD_BREAK_SOUND"]:SetValue(true)
    equal(state.suf.db.shield.breakSound, true)
    equal(table.concat(state.soundsPlayed, ","), "fadingslow", "turning it on plays it once, as on DSU's page")
    state.settings.DSU_SHIELD_ENABLED:SetValue(false)
    equal(state.settings[HOST_PREFIX .. "DSU_SHIELD_ENABLED"]:GetValue(), false, "and back")
    equal(ring.shown, false)
    state.categories["Mage Tools Forever: Shield"].buttons[1].onClick()
    equal(state.suf.db.shield.scale, 100, "Reset size")
    equal(state.suf.db.shield.textScale, 100)
end)

test("a host page built before DSU's login has the same rows and writes the saved sizes", function()
    local state = fixture()
    if not sectionsToolkit(state) then return end
    local widget = state.suf.shieldWidget
    -- As before DSU's PLAYER_LOGIN: no ring widget yet.
    state.suf.shieldWidget = nil
    local page = hostPage(state)
    local names = {}
    for _, initializer in ipairs(page.initializers) do names[#names + 1] = initializer.setting.variable end
    equal(table.concat(names, ","), table.concat({HOST_PREFIX .. "DSU_SHIELD_ENABLED",
        HOST_PREFIX .. "DSU_SHIELD_NUMBER", HOST_PREFIX .. "DSU_SHIELD_FURY_MINIMUM", HOST_PREFIX .. "DSU_SHIELD_BREAK_SOUND",
        HOST_PREFIX .. "DSU_SHIELD_BREAK_SOUND_CHOICE", HOST_PREFIX .. "DSU_SHIELD_SIDE",
        HOST_PREFIX .. "DSU_SHIELD_ICONS",
        HOST_PREFIX .. "DSU_SHIELD_LOCKOUT", HOST_PREFIX .. "DSU_SHIELD_LOCKOUT_TARGET",
        HOST_PREFIX .. "DSU_SHIELD_LOCKOUT_GROUP", HOST_PREFIX .. WIDGET_SCALE,
        HOST_PREFIX .. "DYRE_DYRESSHIELDSUP_SHIELD_TEXTSCALE", HOST_PREFIX .. "DYRE_DYRESSHIELDSUP_SHIELD_ICONSCALE"},
        ","), "the toolkit's names, prefixed")
    local icons = state.settings[HOST_PREFIX .. "DYRE_DYRESSHIELDSUP_SHIELD_ICONSCALE"]
    icons:SetValue(999)
    equal(state.suf.db.shield.iconScale, 150, "clamped as on load")
    equal(icons:GetValue(), 150)
    page.buttons[1].onClick()
    equal(state.suf.db.shield.iconScale, 100, "Reset size")
    -- Once the ring is a widget, the same rows go through it.
    state.suf.shieldWidget = widget
    state.settings[HOST_PREFIX .. WIDGET_SCALE]:SetValue(120)
    equal(state.ring().scale, 1.2)
end)

test("when DSU cannot run, a host page gets the toolkit's link instead of the rows", function()
    local state = fixture()
    if not sectionsToolkit(state) then return end
    state.suf.available = false
    local page, drawn = hostPage(state)
    equal(drawn == "rows", false)
    for _, initializer in ipairs(page.initializers) do
        equal(initializer.setting and initializer.setting.variable:find("DSU_SHIELD", 1, true), nil, "no DSU rows")
    end
end)

test("with a Toolkit older than 2.17.0, DSU's page is as before", function()
    local state = fixture({noSections = true})
    for _, variable in ipairs({"DSU_SHIELD_ENABLED", "DSU_SHIELD_NUMBER", "DSU_SHIELD_BREAK_SOUND",
            "DSU_SHIELD_BREAK_SOUND_CHOICE", WIDGET_SCALE}) do
        equal(state.settings[variable].category, state.categories[PAGE], variable)
    end
    state.settings.DSU_SHIELD_NUMBER:SetValue(false)
    equal(state.suf.db.shield.number, false)
end)

-- Greying and parts (sections version 3) ------------------------------------------

-- Whether a row can be changed: every modify predicate passes.
local function changeable(initializer)
    for _, predicate in ipairs(initializer.modifyPredicates or {}) do
        if not predicate() then return false end
    end
    return true
end

local function rowsByName(page)
    local rows = {}
    for _, initializer in ipairs(page.initializers) do rows[initializer.setting.name] = initializer end
    return rows
end

test("with Shield display off, every row under it is greyed; Sound also needs its switch", function()
    local state = fixture()
    local page = state.categories[PAGE]
    local rows = rowsByName(page)
    local shield = state.suf.db.shield
    equal(changeable(rows["Shield display"]), true)
    equal(changeable(rows["Show the absorb amount"]), true)
    equal(changeable(rows["Sound when a shield ends"]), true)
    equal(changeable(rows["Sound"]), false, "its switch is off")
    shield.breakSound = true
    equal(changeable(rows["Sound"]), true)
    shield.enabled = false
    equal(changeable(rows["Shield display"]), true, "the top switch stays changeable")
    for _, name in ipairs({"Show the absorb amount", "Sound when a shield ends", "Sound"}) do
        equal(changeable(rows[name]), false, name .. " greyed")
    end
    if (state.toolkit.SETTINGS_SECTIONS_VERSION or 0) >= 3 then
        for _, name in ipairs({"Display size", "Text size", "Icon size"}) do
            equal(changeable(rows[name]), false, name .. " greyed")
        end
        equal(changeable(page.buttons[1]), false, "Reset size greyed")
        shield.enabled = true
        equal(changeable(rows["Display size"]), true)
        equal(changeable(page.buttons[1]), true)
    end
end)

-- The variables a row watches, joined.
local function watched(initializer)
    return table.concat(initializer.evaluateVariables or {}, ",")
end

test("every greyed row watches its switches, so it greys when one is clicked", function()
    local state = fixture()
    if type(state.toolkit.WatchSettings) ~= "function" then
        io.write("# skipped: the loaded Dyre's Toolkit has no WatchSettings\n")
        return
    end
    local page = state.categories[PAGE]
    local rows = rowsByName(page)
    equal(watched(rows["Shield display"]), "", "the top switch watches nothing")
    for _, name in ipairs({"Show the absorb amount", "Sound when a shield ends", "Show shield icons",
            "Display size", "Text size"}) do
        equal(watched(rows[name]), "DSU_SHIELD_ENABLED", name)
    end
    equal(watched(rows["Icon size"]), "DSU_SHIELD_ENABLED,DSU_SHIELD_ICONS")
    equal(watched(rows["Sound"]), "DSU_SHIELD_ENABLED,DSU_SHIELD_BREAK_SOUND")
    equal(watched(page.buttons[1]), "DSU_SHIELD_ENABLED", "Reset size")
end)

-- "Show shield icons" (a CurseForge player's request; Dyre, 2026-11-28) ---------

test("Show shield icons: on by default, repaired on load, and off hides the row in and out of combat", function()
    equal(fixture().suf.db.shield.icons, true, "on by default")
    equal(fixture({db = {shield = {icons = "no"}}}).suf.db.shield.icons, true, "a damaged value is the default")
    local state = fixture({class = "PRIEST"})
    local ring = state.ring()
    state.cast(POWER_WORD_SHIELD)
    equal(ring.iconHolder.shown ~= false, true, "shown while on")
    state.settings.DSU_SHIELD_ICONS:SetValue(false)
    equal(state.suf.db.shield.icons, false)
    equal(ring.iconHolder.shown, false, "the whole row is hidden")
    equal(ring.text.text ~= "", true, "the number stays")
    state.combat = true
    state.emit("PLAYER_REGEN_DISABLED")
    equal(ring.iconHolder.shown, false, "hidden in combat too")
    state.settings.DSU_SHIELD_ICONS:SetValue(true)
    equal(ring.iconHolder.shown, true, "back in combat, with no wait")
    state.combat = false
    state.emit("PLAYER_REGEN_ENABLED")
    equal(ring.iconHolder.shown, true)
end)

test("Show shield icons: the unlocked sample follows it", function()
    local state = fixture()
    local ring = state.ring()
    state.slash("unlock")
    equal(ring.sampleIcons.shown, true)
    equal(ring.iconHolder.shown, true)
    state.settings.DSU_SHIELD_ICONS:SetValue(false)
    equal(ring.iconHolder.shown, false, "the sample's icons sit in the hidden row")
    equal(ring.halves[1].sample.shown, true, "the rest of the sample stays")
    state.slash("lock")
end)

test("Show shield icons greys Icon size only, on DSU's page and on a host page", function()
    local state = fixture()
    local rows = rowsByName(state.categories[PAGE])
    local shield = state.suf.db.shield
    equal(rows["Show shield icons"].tooltip, "Shows the icon of each shield under the crescent.")
    equal(changeable(rows["Show shield icons"]), true)
    equal(changeable(rows["Icon size"]), true)
    shield.icons = false
    equal(changeable(rows["Icon size"]), false, "Icon size greyed")
    equal(changeable(rows["Text size"]), true, "the other sizes stay")
    equal(changeable(rows["Display size"]), true)
    equal(changeable(rows["Show shield icons"]), true)
    shield.icons = true
    shield.enabled = false
    equal(changeable(rows["Show shield icons"]), false, "greyed under Shield display")
    shield.enabled = true
    if not sectionsToolkit(state) then return end
    local page = hostPage(state)
    local hostRows = rowsByName(page)
    state.settings[HOST_PREFIX .. "DSU_SHIELD_ICONS"]:SetValue(false)
    equal(shield.icons, false, "the host's row writes DSU's setting")
    equal(state.settings.DSU_SHIELD_ICONS:GetValue(), false, "the same setting on DSU's page")
    equal(state.ring().iconHolder.shown, false)
    equal(changeable(hostRows["Icon size"]), false, "the host's Icon size greys too")
    equal(changeable(hostRows["Text size"]), true)
end)

test("Show shield icons greys the host's own Icon size before DSU's login", function()
    local state = fixture()
    if not sectionsToolkit(state) then return end
    local widget = state.suf.shieldWidget
    state.suf.shieldWidget = nil
    local rows = rowsByName(hostPage(state))
    state.suf.shieldWidget = widget
    state.suf.db.shield.icons = false
    equal(changeable(rows["Icon size"]), false)
    equal(changeable(rows["Text size"]), true)
    if type(state.toolkit.WatchSettings) == "function" then
        equal(watched(rows["Icon size"]), HOST_PREFIX .. "DSU_SHIELD_ENABLED," .. HOST_PREFIX .. "DSU_SHIELD_ICONS")
    end
end)

test("Show shield icons is in the profile", function()
    local state = fixture({class = "MAGE", globals = {DyresToolkitDB = otherProfile({icons = false})}})
    local ok = state.toolkitNS.profile:CopyFrom("Alt - Forever")
    equal(ok, true)
    equal(state.suf.db.shield.icons, false, "copied from another character")
    equal(state.ring().iconHolder.shown, false, "and applied live")
    ok = state.toolkitNS.profile:CopyFrom(state.toolkit.PROFILE_DEFAULTS)
    equal(ok, true)
    equal(state.suf.db.shield.icons, true, "the default is on")
    equal(state.ring().iconHolder.shown, true)
end)

local function hostPart(state, part, name)
    local page, layout = state.env.Settings.RegisterVerticalLayoutSubcategory(state.newCategory("Mage Tools Forever"),
        name)
    local drawn = state.toolkit.AddSettingsSection(page, layout,
        {addon = ADDON, key = "shield", host = "MageToolsForever", part = part})
    return page, drawn
end

test("a host's top page gets Shield display alone, and its Shield page the rest, greyed by it", function()
    local state = fixture({db = {shield = {breakSound = true}}})
    if (state.toolkit.SETTINGS_SECTIONS_VERSION or 0) < 3 then
        io.write("# skipped: the loaded Dyre's Toolkit has no section parts\n")
        return
    end
    local top, drawnTop = hostPart(state, "master", "MTF top")
    equal(drawnTop, "rows")
    equal(#top.initializers, 1)
    equal(top.initializers[1].setting.variable, HOST_PREFIX .. "DSU_SHIELD_ENABLED")
    equal(top.initializers[1].setting.name, "Shield display", "the section's one name")
    equal(#top.buttons, 0)
    local rest, drawnRest = hostPart(state, "rest", "MTF Shield")
    equal(drawnRest, "rows")
    local rows = rowsByName(rest)
    equal(rows["Shield display"], nil, "not on the Shield page")
    equal(#rest.initializers, 12,
        "the absorb amount, the Seal of Fury minimum, the sound switch and choice, the side, the icons, the three lockout switches, three sizes")
    for _, initializer in ipairs(rest.initializers) do
        -- The Seal of Fury minimum is for Paladins: greyed for this Priest.
        equal(changeable(initializer), initializer.setting.name ~= "Seal of Fury minimum", initializer.setting.name)
    end
    equal(changeable(rest.buttons[1]), true)
    local paladin = fixture({class = "PALADIN"})
    if sectionsToolkit(paladin) then
        equal(changeable(rowsByName(hostPart(paladin, "rest", "MTF Shield"))["Seal of Fury minimum"]), true,
            "a Paladin can change it")
    end
    -- Turned off on the top page: every row on the Shield page is greyed.
    top.initializers[1].setting:SetValue(false)
    equal(state.suf.db.shield.enabled, false)
    for _, initializer in ipairs(rest.initializers) do
        equal(changeable(initializer), false, initializer.setting.name .. " greyed")
    end
    equal(changeable(rest.buttons[1]), false, "Reset size greyed")
    -- Each row watches the top page's switch, under the host's prefix.
    if type(state.toolkit.WatchSettings) == "function" then
        for _, initializer in ipairs(rest.initializers) do
            local name = initializer.setting.name
            local expected = HOST_PREFIX .. "DSU_SHIELD_ENABLED"
            if name == "Sound" then
                expected = expected .. "," .. HOST_PREFIX .. "DSU_SHIELD_BREAK_SOUND"
            elseif name == "Icon size" then
                expected = expected .. "," .. HOST_PREFIX .. "DSU_SHIELD_ICONS"
            elseif name == "Also on your target" or name == "Group members" then
                expected = expected .. "," .. HOST_PREFIX .. "DSU_SHIELD_LOCKOUT"
            end
            equal(watched(initializer), expected, initializer.setting.name)
        end
        equal(watched(rest.buttons[1]), HOST_PREFIX .. "DSU_SHIELD_ENABLED", "Reset size")
    end
end)

test("a host's Shield page drawn before DSU's login greys its own sliders too", function()
    local state = fixture()
    if (state.toolkit.SETTINGS_SECTIONS_VERSION or 0) < 3 then
        io.write("# skipped: the loaded Dyre's Toolkit has no section parts\n")
        return
    end
    local widget = state.suf.shieldWidget
    state.suf.shieldWidget = nil
    local greyed = {}
    local greyButtonLabel = state.toolkit.GreyButtonLabel
    if greyButtonLabel then
        state.toolkit.GreyButtonLabel = function(initializer)
            greyed[#greyed + 1] = initializer
            return greyButtonLabel(initializer)
        end
    end
    local rest = hostPart(state, "rest", "MTF Shield early")
    state.toolkit.GreyButtonLabel = greyButtonLabel
    state.suf.shieldWidget = widget
    if greyButtonLabel then
        equal(greyed[#greyed], rest.buttons[1], "Reset size's label greys with it")
    end
    equal(rest.buttons[1].name, state.toolkit.WIDGET_RESET_NAME and "Shield display" or "Dyre's Shields Up",
        "the same name before login")
    state.suf.db.shield.enabled = false
    local rows = rowsByName(rest)
    for _, name in ipairs({"Display size", "Text size", "Icon size"}) do
        equal(changeable(rows[name]), false, name .. " greyed")
        if type(state.toolkit.WatchSettings) == "function" then
            equal(watched(rows[name]), HOST_PREFIX .. "DSU_SHIELD_ENABLED"
                .. (name == "Icon size" and "," .. HOST_PREFIX .. "DSU_SHIELD_ICONS" or ""), name .. " watches the switch")
        end
    end
    equal(changeable(rest.buttons[1]), false, "Reset size greyed")
    if type(state.toolkit.WatchSettings) == "function" then
        equal(watched(rest.buttons[1]), HOST_PREFIX .. "DSU_SHIELD_ENABLED", "Reset size watches the switch")
    end
end)

-- Weakened Soul and Forbearance timers (a player's request; Dyre, 2026-12-05) -
-- Version 16: a widget of their own that DSU draws, with group rows.

local function lockoutDebuff(list, name, spellID, seconds, now, left)
    list[name] = {name = name, spellId = spellID, duration = seconds, expirationTime = now + (left or seconds)}
end
local function weakenedSoul(state, seconds, left)
    lockoutDebuff(state.debuffs, "Weakened Soul", WEAKENED_SOUL, seconds, state.now, left)
end
local function party(state, names)
    state.group = {}
    for index, name in ipairs(names) do
        local short, realm = name:match("^([^%-]+)%-?(.*)$")
        state.group[index] = {unit = "party" .. index, name = short, realm = realm ~= "" and realm or nil, debuffs = {}}
    end
    state.emit("GROUP_ROSTER_UPDATE")
end
-- The labels of the rows shown, in order.
local function rowLabels(box)
    local labels = {}
    for _, line in ipairs(box.rows) do
        if line.shown then labels[#labels + 1] = line.label.text end
    end
    return table.concat(labels, ",")
end

test("Lockout timers: a widget of their own, apart from the ring, that never takes the mouse while locked", function()
    local state = fixture({class = "PRIEST", db = {shield = {lockoutScale = 130,
        lockoutPosition = {point = "CENTER", relativePoint = "BOTTOMLEFT", x = 300, y = 200}}}})
    local box, ring = state.lockFrame(), state.ring()
    equal(box ~= ring, true)
    equal(box.parent, state.env.UIParent, "not inside the ring")
    equal(box.dyre.widgetKey, "lockouts", "a Dyre's Toolkit widget")
    equal(box.dyre.store, state.suf.db.shield, "stored with the shield settings")
    equal(box.dyre.keys.position, "lockoutPosition", "its own place")
    equal(box.dyre.keys.scale, "lockoutScale", "its own size")
    equal(box.scale, 1.3, "the saved size")
    equal(box.points[#box.points][4], 300, "the saved place")
    equal(state.suf.lockoutWidget, box)
    equal(box.mouse, false, "locked: no mouse")
    equal(box.top.width, 44, "a large icon on the top line")
    equal(#box.rows, 5, "five group rows")
    for _, line in ipairs({box.top, box.rows[1]}) do
        equal(line.mouse, false)
        equal(line.cooldown.hideNumbers, false, "the client's countdown numbers")
        equal(line.cooldown.mouse, false)
    end
    equal(box.shown, false, "nothing up, nothing shown")
    -- No engine slots for lockouts any more, and no spot in the icon row.
    equal(ring.lockouts, nil)
    equal(ring.lockHolders, nil)
    for _, slot in ipairs(ring.icons.slots) do
        equal(slot.filter, "HELPFUL", "the icon row holds shields only")
    end
end)
test("Weakened Soul timer: the big timer shows after the shield is gone and hides when the debuff goes", function()
    local state = fixture({class = "PRIEST"})
    local box = state.lockFrame()
    state.castOn(POWER_WORD_SHIELD, nil)
    state.buffs["Power Word: Shield"] = {name = "Power Word: Shield", expirationTime = state.now + 30}
    weakenedSoul(state, 15)
    state.emit("UNIT_AURA", "player")
    equal(box.shown, true)
    equal(box.top.shown, true)
    equal(box.top.label.text, "You")
    equal(box.top.icon.texture, 2000 + WEAKENED_SOUL, "Weakened Soul's icon")
    equal(box.top.cooldown.started, state.now, "the sweep from the debuff's start")
    equal(box.top.cooldown.length, 15)
    equal(rowLabels(box), "", "no one else")
    -- The shield breaks; Weakened Soul still has 10 s.
    state.now = state.now + 5
    state.buffs["Power Word: Shield"] = nil
    state.emit("UNIT_AURA", "player")
    equal(box.shown, true, "the timer stays with the shield gone")
    equal(state.ring().shown, false, "the ring goes with the shield")
    state.debuffs["Weakened Soul"] = nil
    state.emit("UNIT_AURA", "player")
    equal(box.shown, false, "the debuff went")
    -- Its end passes with no aura event: the timer set at the read hides it.
    local timed = fixture({class = "PRIEST"})
    weakenedSoul(timed, 8)
    timed.emit("UNIT_AURA", "player")
    equal(timed.lockFrame().shown, true)
    timed.now = timed.now + 9
    timed.runTimers()
    equal(timed.lockFrame().shown, false, "hidden at the debuff's end")
end)
test("In combat a cast starts a timer on the person it went to, from SENT's name and SUCCEEDED's cast GUID", function()
    local state = fixture({class = "PRIEST"})
    local box = state.lockFrame()
    party(state, {"Bryn", "Kael-Otherrealm"})
    state.combat = true
    state.emit("PLAYER_REGEN_DISABLED")
    -- Power Word: Shield on Bryn: Bryn's row, 15 s from now.
    state.castOn(POWER_WORD_SHIELD, "Bryn")
    equal(box.shown, true)
    equal(box.top.shown, false, "you have none")
    equal(rowLabels(box), "Bryn")
    equal(box.rows[1].cooldown.started, state.now)
    equal(box.rows[1].cooldown.length, 15)
    equal(box.rows[1].points[1][5], 0, "the rows move up with no top line")
    -- On yourself, with no target name: the top line.
    state.now = state.now + 2
    state.castOn(POWER_WORD_SHIELD, nil)
    equal(box.top.label.text, "You")
    equal(box.rows[1].points[1][5], -48, "under the top line")
    -- Another realm's name and a short one both find the member.
    state.castOn(POWER_WORD_SHIELD, "Kael-Otherrealm")
    equal(rowLabels(box), "Bryn,Kael", "shortest first")
    -- A cast that failed (SENT, no SUCCEEDED) starts nothing; nor does a
    -- SENT for another unit, or a secret target.
    state.emit("UNIT_SPELLCAST_SENT", "player", "Lorin", "Cast-failed", POWER_WORD_SHIELD)
    state.emit("UNIT_SPELLCAST_SENT", "targettarget", "Mira", "Cast-tt", POWER_WORD_SHIELD)
    state.emit("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-tt", POWER_WORD_SHIELD)
    equal(rowLabels(box), "Bryn,Kael", "no Lorin, no Mira")
    local hidden = secret()
    state.secrets[hidden] = true
    state.emit("UNIT_SPELLCAST_SENT", "player", hidden, "Cast-secret", POWER_WORD_SHIELD)
    state.emit("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-secret", POWER_WORD_SHIELD)
    equal(rowLabels(box), "Bryn,Kael", "a secret name starts nothing")
    -- A secret cast GUID: the spell's last SENT gives the target.
    local guid = secret()
    state.secrets[guid] = true
    state.emit("UNIT_SPELLCAST_SENT", "player", "Nell", guid, POWER_WORD_SHIELD)
    state.emit("UNIT_SPELLCAST_SUCCEEDED", "player", guid, POWER_WORD_SHIELD)
    equal(rowLabels(box), "Bryn,Kael,Nell", "a stranger keeps the name the client gave")
    -- A spell that puts no lockout on starts nothing.
    state.castOn(SMITE, "Bryn")
    equal(rowLabels(box), "Bryn,Kael,Nell")
    -- Each row goes at its end.
    state.now = state.now + 14
    state.runTimers()
    equal(rowLabels(box), "Kael,Nell", "Bryn's 15 s are over")
    state.now = state.now + 10
    state.runTimers()
    equal(box.shown, false, "all over")
end)
-- The people with a timer, by key, from /dsu debug_shield.
local function timerPeople(state)
    state.clear()
    state.slash("debug_shield")
    local people = {}
    for _, line in ipairs(state.messages) do
        local person = line:match("lockout timer (.-) %l+ left=")
        if person then people[#people + 1] = person end
    end
    table.sort(people)
    return table.concat(people, ",")
end
test("You are never a group row: every name form that means you is the one You timer (Dyre, 2026-12-08)", function()
    local state = fixture({class = "PRIEST"})
    local box = state.lockFrame()
    -- Forever: UnitName's second value is the surname, and SENT says "First Last".
    state.surname = "Shadowmoon"
    state.group = {{unit = "raid1", name = "Samara", realm = "Shadowmoon", debuffs = {}},
        {unit = "raid2", name = "Bryn", realm = "Ashvale", debuffs = {}}}
    state.raid = true
    state.emit("GROUP_ROSTER_UPDATE")
    state.combat = true
    state.emit("PLAYER_REGEN_DISABLED")
    for _, form in ipairs({"Samara Shadowmoon", "Samara-Shadowmoon", "Samara"}) do
        state.now = state.now + 1
        state.castOn(POWER_WORD_SHIELD, form)
        equal(box.top.label.text, "You", form)
        equal(rowLabels(box), "", form .. " is not a row")
    end
    -- Your own raid unit's debuff, read after combat, is the same timer.
    state.combat = false
    weakenedSoul(state, 15, 10)
    lockoutDebuff(state.member("raid1").debuffs, "Weakened Soul", WEAKENED_SOUL, 15, state.now, 10)
    state.emit("PLAYER_REGEN_ENABLED")
    equal(box.top.label.text, "You")
    equal(rowLabels(box), "", "your raid unit is you")
    -- A real member still gets a row, by the name SENT gives.
    state.combat = true
    state.emit("PLAYER_REGEN_DISABLED")
    state.castOn(POWER_WORD_SHIELD, "Bryn Ashvale")
    equal(rowLabels(box), "Bryn")
    -- Someone else with your first name and another surname is not you.
    state.castOn(POWER_WORD_SHIELD, "Samara Duskwood")
    equal(rowLabels(box), "Bryn,Samara", "another Samara keeps her own row")
end)
test("A first name alone is not you while another member has it (Dyre, 2026-12-09: two names each)", function()
    local state = fixture({class = "PRIEST"})
    local box = state.lockFrame()
    state.surname = "Shadowmoon"
    state.group = {{unit = "raid1", name = "Samara", realm = "Shadowmoon", debuffs = {}},
        {unit = "raid2", name = "Samara", realm = "Duskwood", debuffs = {}}}
    state.raid = true
    state.emit("GROUP_ROSTER_UPDATE")
    state.combat = true
    state.emit("PLAYER_REGEN_DISABLED")
    state.castOn(POWER_WORD_SHIELD, "Samara")
    equal(box.top.label.text == "You", false, "two Samaras: the first name alone is not you")
    state.castOn(POWER_WORD_SHIELD, "Samara Shadowmoon")
    equal(box.top.label.text, "You", "your whole name is you")
end)
test("Solo, as in Dyre's screenshot: a shield cast on yourself by name is You, not a row", function()
    local state = fixture({class = "PRIEST"})
    local box = state.lockFrame()
    state.surname = "Shadowmoon"
    state.combat = true
    state.emit("PLAYER_REGEN_DISABLED")
    for _, form in ipairs({"Samara Shadowmoon", "Samara-Shadowmoon", "Samara"}) do
        state.now = state.now + 1
        state.castOn(POWER_WORD_SHIELD, form)
        equal(box.top.label.text, "You", form)
        equal(rowLabels(box), "", form .. " is not a row")
    end
    equal(timerPeople(state), "Samara-Shadowmoon", "one timer")
    -- The surname only from UnitFullName: the name still means you.
    local other = fixture({class = "PRIEST"})
    other.env.UnitFullName = function(unit) if unit == "player" then return "Samara", "Shadowmoon" end end
    other.combat = true
    other.emit("PLAYER_REGEN_DISABLED")
    other.castOn(POWER_WORD_SHIELD, "Samara Shadowmoon")
    equal(other.lockFrame().top.label.text, "You")
    equal(rowLabels(other.lockFrame()), "")
    equal(timerPeople(other), "Samara")
end)
test("Names a cast gives: two members with one first name never share a timer, and secret names are never you", function()
    local state = fixture({class = "PRIEST"})
    local box = state.lockFrame()
    party(state, {"Kael-Brightwood", "Kael-Stonehelm"})
    state.combat = true
    state.emit("PLAYER_REGEN_DISABLED")
    state.castOn(POWER_WORD_SHIELD, "Kael Stonehelm")
    equal(rowLabels(box), "Kael", "the full name finds the right one")
    equal(timerPeople(state), "Kael-Stonehelm")
    -- A first name alone that two members have matches neither of them.
    state.castOn(POWER_WORD_SHIELD, "Kael")
    equal(timerPeople(state), "Kael,Kael-Stonehelm", "kept apart, as the client named it")
    -- A first name alone that one member has finds that member.
    party(state, {"Bryn-Ashvale"})
    state.castOn(POWER_WORD_SHIELD, "Bryn")
    contains(timerPeople(state), "Bryn-Ashvale")
    -- A secret own name: nothing is you, and nothing errors.
    local hidden = secret()
    state.secrets[hidden] = true
    local unitName = state.env.UnitName
    state.env.UnitName = function(unit) if unit == "player" then return hidden end return unitName(unit) end
    state.castOn(POWER_WORD_SHIELD, "Samara")
    state.env.UnitName = unitName
    equal(box.top.shown, false, "no You line")
    contains(timerPeople(state), "Samara", "kept as a name, not compared")
end)
test("A timer kept under your name from a cast before your name was readable joins yours", function()
    local state = fixture({class = "PRIEST"})
    local box = state.lockFrame()
    state.surname = "Shadowmoon"
    state.combat = true
    state.emit("PLAYER_REGEN_DISABLED")
    local unitName = state.env.UnitName
    state.env.UnitName = function(unit) if unit ~= "player" then return unitName(unit) end end
    state.castOn(POWER_WORD_SHIELD, "Samara Shadowmoon")
    state.env.UnitName = unitName
    state.now = state.now + 1
    state.emit("UNIT_AURA", "party1")
    equal(box.top.label.text, "You", "merged into yours")
    equal(rowLabels(box), "")
    equal(timerPeople(state), "Samara-Shadowmoon")
end)
test("Out of combat the debuffs put each timer right: their real end, and none for one that went", function()
    local state = fixture({class = "PRIEST"})
    local box = state.lockFrame()
    party(state, {"Bryn", "Kael"})
    state.combat = true
    state.emit("PLAYER_REGEN_DISABLED")
    state.castOn(POWER_WORD_SHIELD, "Bryn")
    state.castOn(POWER_WORD_SHIELD, "Kael")
    equal(rowLabels(box), "Bryn,Kael")
    -- After combat Bryn's debuff has 3 s left (another Priest's, cast first);
    -- Kael's went (dispelled); Samara has one from another Priest.
    state.now = state.now + 4
    lockoutDebuff(state.member("party1").debuffs, "Weakened Soul", WEAKENED_SOUL, 15, state.now - 12)
    weakenedSoul(state, 15, 11)
    state.combat = false
    state.emit("PLAYER_REGEN_ENABLED")
    equal(rowLabels(box), "Bryn", "Kael's went")
    equal(box.rows[1].cooldown.started, state.now - 12, "Bryn's real start")
    equal(box.top.label.text, "You", "yours, read")
    -- A group member's debuff change, read out of combat.
    lockoutDebuff(state.member("party2").debuffs, "Weakened Soul", WEAKENED_SOUL, 15, state.now)
    state.emit("UNIT_AURA", "party2")
    equal(rowLabels(box), "Bryn,Kael")
    -- A cast right after a read keeps the read end.
    local started = box.rows[2].cooldown.started
    state.now = state.now + 0.5
    state.castOn(POWER_WORD_SHIELD, "Kael")
    equal(box.rows[2].cooldown.started, started, "the debuff's own start stays")
    -- In combat no debuff is read (the mock errors if one is).
    state.combat = true
    state.emit("UNIT_AURA", "party1")
    equal(rowLabels(box), "Bryn,Kael", "rows keep counting down")
end)
test("Group rows: up to five, shortest first, and never the person on the top line", function()
    local state = fixture({class = "PALADIN"})
    local box = state.lockFrame()
    local names = {"Ash", "Bryn", "Cole", "Dara", "Eli", "Finn", "Gus"}
    state.group = {}
    for index, name in ipairs(names) do
        state.group[index] = {unit = "raid" .. index, name = name, debuffs = {}}
        lockoutDebuff(state.group[index].debuffs, "Forbearance", FORBEARANCE, 60, state.now, 60 - index * 5)
    end
    state.raid = true
    lockoutDebuff(state.debuffs, "Forbearance", FORBEARANCE, 60, state.now, 50)
    state.emit("GROUP_ROSTER_UPDATE")
    equal(box.top.label.text, "You")
    equal(rowLabels(box), "Gus,Finn,Eli,Dara,Cole", "the five that end soonest")
    -- Group members off: the top line alone.
    state.settings.DSU_SHIELD_LOCKOUT_GROUP:SetValue(false)
    equal(state.suf.db.shield.lockoutGroup, false)
    equal(rowLabels(box), "")
    equal(box.shown, true)
end)
test("Target: a friendly target with a lockout takes the top line; a hostile one never shows", function()
    local state = fixture({class = "PALADIN"})
    local box = state.lockFrame()
    lockoutDebuff(state.debuffs, "Forbearance", FORBEARANCE, 60, state.now)
    state.emit("UNIT_AURA", "player")
    state.target = {friendly = true, name = "Bryn"}
    lockoutDebuff(state.targetDebuffs, "Forbearance", FORBEARANCE, 60, state.now, 30)
    state.emit("PLAYER_TARGET_CHANGED")
    equal(box.top.label.text, "Bryn", "your friendly target's")
    equal(rowLabels(box), "You", "yours moves to a row")
    -- Its own switch: off puts you back on top.
    state.settings.DSU_SHIELD_LOCKOUT_TARGET:SetValue(false)
    equal(box.top.label.text, "You")
    equal(rowLabels(box), "Bryn")
    state.settings.DSU_SHIELD_LOCKOUT_TARGET:SetValue(true)
    -- A target with none: you on top.
    state.target = {friendly = true, name = "Cole"}
    state.targetDebuffs = {}
    state.emit("PLAYER_TARGET_CHANGED")
    equal(box.top.label.text, "You")
    -- Targeting yourself: you, once.
    state.target = {friendly = true, name = "Samara"}
    state.emit("PLAYER_TARGET_CHANGED")
    equal(box.top.label.text, "You")
    equal(rowLabels(box), "Bryn")
    -- An enemy Paladin's Forbearance is never read or shown.
    local enemy = fixture({class = "PALADIN"})
    enemy.target = {friendly = false, name = "Grim"}
    lockoutDebuff(enemy.targetDebuffs, "Forbearance", FORBEARANCE, 60, enemy.now)
    enemy.emit("PLAYER_TARGET_CHANGED")
    equal(enemy.lockFrame().shown, false)
end)
test("Forbearance timer: a Paladin's bubbles start it on you, Blessing of Protection on a friend", function()
    local state = fixture({class = "PALADIN"})
    local box = state.lockFrame()
    party(state, {"Bryn"})
    state.combat = true
    state.emit("PLAYER_REGEN_DISABLED")
    state.castOn(DIVINE_SHIELD, nil)
    equal(box.top.label.text, "You")
    equal(box.top.icon.texture, 2000 + FORBEARANCE)
    equal(box.top.cooldown.length, 60, "a minute")
    state.castOn(1022, "Bryn")
    equal(rowLabels(box), "Bryn")
    state.now = state.now + 61
    state.runTimers()
    equal(box.shown, false, "gone at its end")
    -- A Priest gets no Forbearance timer, even with Forbearance on.
    local priest = fixture({class = "PRIEST"})
    lockoutDebuff(priest.debuffs, "Forbearance", FORBEARANCE, 60, priest.now)
    priest.emit("UNIT_AURA", "player")
    equal(priest.lockFrame().shown, false, "not the Priest's lockout")
end)
test("A cast's timer uses the length read from your own debuff (talents), else the base", function()
    -- Sacred Duty 2/2: Forbearance lasts 50 s for every source.
    local state = fixture({class = "PALADIN", known = {[DIVINE_SHIELD] = true, [498] = true,
        [TEMPLARS_BULWARK] = true}})
    local box = state.lockFrame()
    party(state, {"Bryn"})
    state.combat = true
    state.emit("PLAYER_REGEN_DISABLED")
    state.castOn(498, nil)
    equal(box.top.cooldown.length, 60, "Divine Protection before any read: the base minute")
    -- Out of combat Forbearance reads 50 s (another Paladin's on Bryn teaches nothing).
    state.now = state.now + 70
    state.runTimers()
    lockoutDebuff(state.debuffs, "Forbearance", FORBEARANCE, 50, state.now)
    state.member("party1").debuffs.Forbearance = {name = "Forbearance", spellId = FORBEARANCE, duration = 60,
        expirationTime = state.now + 60, sourceUnit = "party2"}
    state.combat = false
    state.emit("PLAYER_REGEN_ENABLED")
    equal(box.top.cooldown.length, 50, "read")
    state.now = state.now + 51
    state.debuffs, state.member("party1").debuffs = {}, {}
    state.runTimers()
    state.emit("UNIT_AURA", "player")
    state.combat = true
    state.emit("PLAYER_REGEN_DISABLED")
    state.castOn(TEMPLARS_BULWARK, nil)
    equal(box.top.cooldown.length, 50, "Templar's Bulwark after the read: 50 s")
    state.castOn(1022, "Bryn")
    equal(box.rows[1].cooldown.length, 50, "Blessing of Protection on Bryn: 50 s too")
end)
test("Templar's Bulwark: a Paladin's absorb shield, in steel, and its cast starts the Forbearance timer", function()
    local state = fixture({class = "PALADIN", known = {[TEMPLARS_BULWARK] = true}})
    local ring, box = state.ring(), state.lockFrame()
    equal(ring.iconButtons.templarsbulwark ~= nil, true, "its spot in a Paladin's icon row")
    equal(ring.iconButtons.templarsbulwark.points[1][4], ring.iconButtons.divineprotection.points[1][4] + 21,
        "the spot after the bubbles")
    local bulwark
    for _, slot in ipairs(ring.icons.slots) do
        if slot.key == "templarsbulwark" then bulwark = slot end
    end
    equal(bulwark.ids[TEMPLARS_BULWARK], true)
    -- Cast in combat (only for yourself, so no target name).
    state.combat = true
    state.emit("PLAYER_REGEN_DISABLED")
    state.castOn(TEMPLARS_BULWARK, nil)
    equal(ring.shown, true)
    equal(ring.halves[1].bar.barColor[1], 0.72)
    equal(ring.halves[1].bar.barColor[3], 0.92)
    equal(ring.halves[1].timeBar.shown, false, "an absorb, not a timed bubble")
    equal(box.top.label.text, "You", "Forbearance from the cast")
    equal(box.top.cooldown.length, 60)
    -- Out of combat the buff ends; Forbearance stays.
    state.now = state.now + 9
    lockoutDebuff(state.debuffs, "Forbearance", FORBEARANCE, 60, state.now - 9)
    state.combat = false
    state.emit("PLAYER_REGEN_ENABLED")
    equal(ring.shown, false, "the shield is gone")
    equal(box.shown, true, "Forbearance's minute")
    -- Without Forbearance on, the shield alone shows and hides.
    local plain = fixture({class = "PALADIN", known = {[TEMPLARS_BULWARK] = true}})
    plain.buffs["Templar's Bulwark"] = {name = "Templar's Bulwark", expirationTime = plain.now + 8}
    plain.emit("UNIT_AURA", "player")
    equal(plain.ring().shown, true, "its buff, read by name")
    plain.now = plain.now + 9
    plain.buffs["Templar's Bulwark"] = nil
    plain.emit("UNIT_AURA", "player")
    equal(plain.ring().shown, false)
end)
test("Lockout timers: only for a character who knows a spell that puts one on", function()
    local warrior = fixture({class = "WARRIOR"})
    weakenedSoul(warrior, 15)
    warrior.emit("UNIT_AURA", "player")
    warrior.emit("UNIT_SPELLCAST_SENT", "player", nil, "Cast-1", POWER_WORD_SHIELD)
    warrior.emit("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", POWER_WORD_SHIELD)
    equal(warrior.lockFrame().shown, false, "not a Priest or Paladin")
    warrior.slash("unlock")
    equal(warrior.lockFrame().shown, false, "no sample either")
    local rows = rowsByName(warrior.categories[PAGE])
    for _, name in ipairs({"Weakened Soul and Forbearance", "Also on your target", "Group members", "Timer size"}) do
        equal(changeable(rows[name]), false, name .. ": greyed, not hidden")
    end
    local young = fixture({class = "PRIEST", known = {}})
    weakenedSoul(young, 15)
    young.emit("UNIT_AURA", "player")
    equal(young.lockFrame().shown, false, "Power Word: Shield not learned yet")
    young.known[592] = true
    young.emit("SPELLS_CHANGED")
    equal(young.lockFrame().shown, true, "on at once, with the debuff read")
    equal(changeable(rowsByName(young.categories[PAGE])["Weakened Soul and Forbearance"]), true)
end)
test("Lockout timers: on by default, and each switch does its part, in combat too", function()
    equal(fixture().suf.db.shield.lockout, true, "on by default")
    equal(fixture().suf.db.shield.lockoutTarget, true)
    equal(fixture().suf.db.shield.lockoutGroup, true)
    local repaired = fixture({db = {shield = {lockout = "no", lockoutGroup = 0, lockoutScale = 999,
        lockoutPosition = {point = 3}}}}).suf.db.shield
    equal(repaired.lockout, true, "repaired on load")
    equal(repaired.lockoutGroup, true)
    equal(repaired.lockoutScale, 150)
    equal(repaired.lockoutPosition.x, -200, "a broken place in an older save: the old default")
    local state = fixture({class = "PRIEST"})
    local box = state.lockFrame()
    weakenedSoul(state, 15)
    state.emit("UNIT_AURA", "player")
    equal(box.shown, true)
    state.settings.DSU_SHIELD_LOCKOUT:SetValue(false)
    equal(state.suf.db.shield.lockout, false)
    equal(box.shown, false)
    state.combat = true
    state.emit("PLAYER_REGEN_DISABLED")
    state.castOn(POWER_WORD_SHIELD, nil)
    equal(box.shown, false, "off in combat too")
    state.settings.DSU_SHIELD_LOCKOUT:SetValue(true)
    equal(box.shown, true)
    -- "Shield display" off turns them off too.
    state.settings.DSU_SHIELD_ENABLED:SetValue(false)
    equal(box.shown, false)
    state.settings.DSU_SHIELD_ENABLED:SetValue(true)
    -- The two under it grey while it is off.
    local rows = rowsByName(state.categories[PAGE])
    for _, name in ipairs({"Also on your target", "Group members", "Timer size"}) do
        equal(changeable(rows[name]), true, name)
    end
    state.settings.DSU_SHIELD_LOCKOUT:SetValue(false)
    for _, name in ipairs({"Also on your target", "Group members", "Timer size"}) do
        equal(changeable(rows[name]), false, name .. " greyed while the timers are off")
    end
    equal(rows["Group members"].parentInitializer, rows["Weakened Soul and Forbearance"])
end)
test("Lockout timers: unlocked, a sample shows to place them; Timer size and /dsu reset", function()
    local state = fixture({class = "PALADIN"})
    local box = state.lockFrame()
    state.slash("unlock")
    equal(box.shown, true, "the sample, with no lockout up")
    equal(box.sample.shown, true)
    equal(box.mouse, true, "unlocked: dragged by the toolkit")
    equal(box.sampleIcons[1].texture, 2000 + FORBEARANCE, "the Paladin's lockout")
    state.slash("lock")
    equal(box.shown, false)
    equal(box.sample.shown, false)
    equal(box.mouse, false)
    -- Timer size: the toolkit's slider for this widget, on DSU's page.
    local rows = rowsByName(state.categories[PAGE])
    rows["Timer size"].setting:SetValue(120)
    equal(state.suf.db.shield.lockoutScale, 120)
    equal(box.scale, 1.2)
    equal(state.suf.db.shield.scale, 100, "the ring keeps its size")
    -- /dsu reset puts the timers back too.
    state.suf.db.shield.lockoutPosition = {point = "CENTER", relativePoint = "BOTTOMLEFT", x = 1, y = 2}
    state.slash("reset")
    equal(state.suf.db.shield.lockoutPosition, nil)
    equal(box.points[#box.points][4], 245, "the default place, right of your character")
    equal(box.points[#box.points][5], 0)
end)
test("Lockout timers draw with no OnUpdate and no ticker: one timer at each end", function()
    local state = fixture({class = "PRIEST"})
    party(state, {"Bryn"})
    local timersBefore = #state.timers
    state.castOn(POWER_WORD_SHIELD, "Bryn")
    equal(#state.timers - timersBefore >= 1, true, "a timer for the row's end")
    for _, frame in ipairs(state.frames) do
        equal(frame.scripts.OnUpdate, nil, "no OnUpdate")
    end
    local source = assert(io.open("Shield.lua")):read("*a")
    equal(source:find("NewTicker", 1, true), nil, "no ticker")
    equal(source:find("OnUpdate\"", 1, true), nil, "no OnUpdate script")
    local _, afters = source:gsub("C_Timer%.After%(", "")
    equal(afters, 2, "ScheduleRefresh and the debug probe only")
end)
test("/dsu debug_shield reports the lockout timers with no secret value", function()
    local state = fixture({class = "PALADIN"})
    party(state, {"Bryn"})
    lockoutDebuff(state.debuffs, "Forbearance", FORBEARANCE, 60, state.now)
    state.emit("UNIT_AURA", "player")
    state.castOn(1022, "Bryn")
    state.clear()
    state.slash("debug_shield")
    local text = table.concat(state.messages, "|")
    contains(text, "lockout known=forbearance lengths=weakenedsoul:15(base),forbearance:60(read) "
        .. "switches=lockout:true target:true group:true pending=0")
    contains(text, "lockout frame shown=true visible=")
    contains(text, "adopted=true")
    contains(text, "top=You rows=1")
    contains(text, "lockout timer Samara forbearance left=60.0s of 60s")
    contains(text, "lockout timer Bryn forbearance left=60.0s of 60s")
    equal(text:find("failed", 1, true), nil, "every step ran")
end)
test("Lockout timers on Classic: debuffs read in combat too, with no OnUpdate", function()
    local state = fixture({class = "PRIEST", classic = true})
    local box = state.lockFrame()
    state.harmful = {{spellId = WEAKENED_SOUL, name = "Weakened Soul", icon = 3000 + WEAKENED_SOUL,
        duration = 15, expirationTime = state.now + 15}}
    state.combat = true
    state.emit("UNIT_AURA", "player")
    equal(box.top.shown, true, "read in combat on Classic")
    state.target = {friendly = true, name = "Bryn"}
    state.targetHarmful = {{spellId = WEAKENED_SOUL, name = "Weakened Soul", icon = 3000 + WEAKENED_SOUL,
        duration = 15, expirationTime = state.now + 9}}
    state.emit("PLAYER_TARGET_CHANGED")
    equal(box.top.label.text, "Bryn")
    equal(rowLabels(box), "You")
    for _, frame in ipairs(state.frames) do
        equal(frame.scripts and frame.scripts.OnUpdate, nil, "no OnUpdate")
    end
    state.harmful, state.targetHarmful = {}, {}
    state.emit("UNIT_AURA", "player")
    state.emit("UNIT_AURA", "target")
    equal(box.shown, false)
end)

local failed = 0
for index, entry in ipairs(tests) do
    local ok, message = xpcall(entry.body, debug.traceback)
    if ok then
        io.write("ok ", index, " - ", entry.name, "\n")
    else
        failed = failed + 1
        io.write("not ok ", index, " - ", entry.name, "\n", tostring(message), "\n")
    end
end
io.write(string.format("\n%d tests: %d passed, %d failed\n", #tests, #tests - failed, failed))
io.write("Mock results do not establish in-client compatibility.\n")
os.exit(failed == 0 and 0 or 1)
