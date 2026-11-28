-- ClamCracker: automatically opens clams in your bags.
-- Slash commands: /clamcracker or /cc

local ADDON_NAME = ...

-- Clam item IDs this addon will open by default.
local CLAM_IDS = {
    [4655]  = true,  -- Giant Clam
    [5523]  = true,  -- Small Barnacled Clam
    [5524]  = true,  -- Thick-shelled Clam
    [7973]  = true,  -- Big-mouth Clam
    [15874] = true,  -- Soft-shelled Clam
    [36781] = true,  -- Darkwater Clam (WotLK)
    [44709] = true,  -- Brooding Darkwater Clam (WotLK)
}

-- ---------------------------------------------------------------------------
-- Compatibility shims (works on 1.12-style and modern C_Container clients)
-- ---------------------------------------------------------------------------
local GetNumSlots      = C_Container and C_Container.GetContainerNumSlots or GetContainerNumSlots
local GetItemLink      = C_Container and C_Container.GetContainerItemLink or GetContainerItemLink
local UseContainerItem = C_Container and C_Container.UseContainerItem or UseContainerItem

local function GetItemIDFromLink(link)
    if not link then return nil end
    local id = link:match("item:(%d+)")
    return id and tonumber(id) or nil
end

-- ---------------------------------------------------------------------------
-- Saved variables / defaults
-- ---------------------------------------------------------------------------
local defaults = {
    enabled = true,
    autoOpen = true,
    showButton = true,
    minFreeSlots = 1,
    buttonPos = { point = "CENTER", x = 200, y = 0 },
}

local function CopyDefaults(src, dst)
    for k, v in pairs(src) do
        if type(v) == "table" then
            dst[k] = dst[k] or {}
            CopyDefaults(v, dst[k])
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
end

-- ---------------------------------------------------------------------------
-- Core logic
-- ---------------------------------------------------------------------------
local core = CreateFrame("Frame", "ClamCrackerFrame", UIParent)
core.pending = false

local function FreeBagSlots()
    local free = 0
    for bag = 0, 4 do
        local slots = GetNumSlots(bag)
        if slots and slots > 0 then
            for slot = 1, slots do
                if not GetItemLink(bag, slot) then
                    free = free + 1
                end
            end
        end
    end
    return free
end

local function CountClams()
    local count = 0
    for bag = 0, 4 do
        local slots = GetNumSlots(bag)
        if slots and slots > 0 then
            for slot = 1, slots do
                local id = GetItemIDFromLink(GetItemLink(bag, slot))
                if id and CLAM_IDS[id] then
                    count = count + 1
                end
            end
        end
    end
    return count
end

-- Find one clam and open it. Returns true if an open was attempted.
local function OpenOneClam()
    if not ClamCrackerDB.enabled then return false end
    if InCombatLockdown and InCombatLockdown() then return false end
    if UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") then return false end
    if FreeBagSlots() < (ClamCrackerDB.minFreeSlots or 1) then return false end

    for bag = 0, 4 do
        local slots = GetNumSlots(bag)
        if slots and slots > 0 then
            for slot = 1, slots do
                local id = GetItemIDFromLink(GetItemLink(bag, slot))
                if id and CLAM_IDS[id] then
                    UseContainerItem(bag, slot)
                    return true
                end
            end
        end
    end
    return false
end

-- Keep cracking until no clams remain (one per bag-update event).
local function TryCrack()
    if core.pending then return end
    core.pending = true
    core:SetScript("OnUpdate", function(self, elapsed)
        self.timer = (self.timer or 0) + elapsed
        if self.timer < 0.2 then return end
        self.timer = 0
        self.pending = false
        self:SetScript("OnUpdate", nil)
        if ClamCrackerDB.autoOpen then
            OpenOneClam()
        end
        core:UpdateButton()
    end)
end

-- ---------------------------------------------------------------------------
-- Button
-- ---------------------------------------------------------------------------
local button = CreateFrame("Button", "ClamCrackerButton", UIParent, "UIPanelButtonTemplate")
button:SetWidth(140)
button:SetHeight(26)
button:SetFrameStrata("MEDIUM")
button:SetFrameLevel(10)
button:SetClampedToScreen(true)
button:SetMovable(true)
button:EnableMouse(true)
button:RegisterForDrag("LeftButton")
button:SetScript("OnDragStart", function(self) self:StartMoving() end)
button:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, _, x, y = self:GetPoint()
    ClamCrackerDB.buttonPos.point = point
    ClamCrackerDB.buttonPos.x = x
    ClamCrackerDB.buttonPos.y = y
end)
button:SetScript("OnClick", function()
    if not OpenOneClam() then
        core:Print("No clams to open (or busy / no free bag space).")
    end
    core:UpdateButton()
end)

function core:UpdateButton()
    if not ClamCrackerDB then return end
    if not ClamCrackerDB.showButton then
        button:Hide()
        return
    end
    local n = CountClams()
    button:SetText(("Crack Clams (%d)"):format(n))
    button:Show()
end

-- ---------------------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------------------
core:RegisterEvent("PLAYER_LOGIN")
core:RegisterEvent("PLAYER_ENTERING_WORLD") -- re-assert button visibility after loading screens
core:RegisterEvent("BAG_UPDATE")
pcall(function() core:RegisterEvent("BAG_UPDATE_DELAYED") end)
core:RegisterEvent("PLAYER_REGEN_ENABLED") -- retry after combat
pcall(function() core:RegisterEvent("LOOT_CLOSED") end) -- retry after loot window closes

core:SetScript("OnEvent", function(self, event)
    if event == "PLAYER_LOGIN" then
        ClamCrackerDB = ClamCrackerDB or {}
        CopyDefaults(defaults, ClamCrackerDB)
        local pos = ClamCrackerDB.buttonPos
        button:SetPoint(pos.point or "CENTER", UIParent, pos.point or "CENTER", pos.x or 200, pos.y or 0)
        self:UpdateButton()
        self:Print("loaded. Type /cc for options.")
        if ClamCrackerDB.autoOpen then
            TryCrack()
        end
    else
        if event == "PLAYER_REGEN_ENABLED" and not ClamCrackerDB.autoOpen then
            return
        end
        TryCrack()
    end
end)

-- ---------------------------------------------------------------------------
-- Printing + slash commands
-- ---------------------------------------------------------------------------
function core:Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99ClamCracker|r: " .. msg)
end

SLASH_CLAMCRACKER1 = "/clamcracker"
SLASH_CLAMCRACKER2 = "/cc"
SlashCmdList.CLAMCRACKER = function(msg)
    msg = strtrim and strtrim(string.lower(msg or "")) or string.lower(msg or "")
    if msg == "on" then
        ClamCrackerDB.enabled = true
        core:Print("enabled.")
    elseif msg == "off" then
        ClamCrackerDB.enabled = false
        core:Print("disabled.")
    elseif msg == "auto on" then
        ClamCrackerDB.autoOpen = true
        core:Print("auto-open ON.")
        TryCrack()
    elseif msg == "auto off" then
        ClamCrackerDB.autoOpen = false
        core:Print("auto-open OFF (use the button or /cc crack).")
    elseif msg == "crack" or msg == "open" then
        if not OpenOneClam() then
            core:Print("No clams to open (or busy / no free bag space).")
        end
        core:UpdateButton()
    elseif msg == "button" then
        ClamCrackerDB.showButton = not ClamCrackerDB.showButton
        core:Print("button " .. (ClamCrackerDB.showButton and "shown." or "hidden."))
        core:UpdateButton()
    elseif msg == "options" or msg == "config" or msg == "settings" then
        core:OpenOptions()
    elseif msg == "count" then
        core:Print(("You have %d clam(s) in your bags."):format(CountClams()))
    else
        core:Print("commands:")
        print("  /cc options         - open the options panel")
        print("  /cc on | off        - enable/disable the addon")
        print("  /cc auto on|off     - toggle automatic opening")
        print("  /cc crack           - open one clam now")
        print("  /cc count           - count clams in bags")
        print("  /cc button          - show/hide the crack button")
    end
end


-- ---------------------------------------------------------------------------
-- Options panel (Interface -> AddOns -> ClamCracker)
-- ---------------------------------------------------------------------------
do
    local panel
    local checks = {}
    local slider

    local function SetCheckLabel(cb, text)
        local fs = cb.Text or cb.text or (cb.GetName and cb:GetName() and _G[cb:GetName() .. "Text"])
        if fs and fs.SetText then fs:SetText(text) end
    end

    local function BuildPanel()
        panel = CreateFrame("Frame", "ClamCrackerOptionsPanel", UIParent)
        panel.name = "ClamCracker"

        local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
        title:SetPoint("TOPLEFT", 16, -16)
        title:SetText("ClamCracker")

        local last = title

        local function AddCheck(key, label, tooltip)
            local ok, cb = pcall(CreateFrame, "CheckButton", "ClamCrackerOpt_" .. key, panel, "InterfaceOptionsCheckButtonTemplate")
            if not ok or not cb then
                ok, cb = pcall(CreateFrame, "CheckButton", "ClamCrackerOpt_" .. key, panel, "UICheckButtonTemplate")
            end
            if not ok or not cb then return end
            if last == title then
                cb:SetPoint("TOPLEFT", last, "BOTTOMLEFT", -2, -12)
            else
                cb:SetPoint("TOPLEFT", last, "BOTTOMLEFT", 0, -8)
            end
            last = cb
            SetCheckLabel(cb, label)
            cb.tooltipText = tooltip
            cb:SetScript("OnClick", function(self)
                ClamCrackerDB[key] = self:GetChecked() and true or false
                if key == "showButton" then core:UpdateButton() end
                if key == "autoOpen" and ClamCrackerDB.autoOpen then TryCrack() end
            end)
            checks[key] = cb
        end

        AddCheck("enabled", "Enable ClamCracker", "Master switch for the whole addon.")
        AddCheck("autoOpen", "Automatically open clams", "Crack clams as soon as they appear in your bags.")
        AddCheck("showButton", "Show the crack button", "Draggable button that shows how many clams you are carrying.")

        -- Free-slot slider (skipped gracefully if the template is unavailable)
        local ok, s = pcall(CreateFrame, "Slider", "ClamCrackerOpt_minFreeSlots", panel, "OptionsSliderTemplate")
        if ok and s then
            slider = s
            slider:SetPoint("TOPLEFT", last, "BOTTOMLEFT", 4, -28)
            slider:SetMinMaxValues(0, 4)
            slider:SetValueStep(1)
            pcall(function() slider:SetObeyStepOnDrag(true) end)
            local name = slider:GetName()
            if name and _G[name .. "Text"] then _G[name .. "Text"]:SetText("Free bag slots to keep (clams need room)") end
            if name and _G[name .. "Low"] then _G[name .. "Low"]:SetText("0") end
            if name and _G[name .. "High"] then _G[name .. "High"]:SetText("4") end
            slider:SetScript("OnValueChanged", function(self, value)
                ClamCrackerDB.minFreeSlots = math.floor(value + 0.5)
            end)
            last = slider
        end

        local crackBtn = CreateFrame("Button", "ClamCrackerOptCrack", panel, "UIPanelButtonTemplate")
        crackBtn:SetWidth(140)
        crackBtn:SetHeight(22)
        crackBtn:SetPoint("TOPLEFT", last, "BOTTOMLEFT", 0, -20)
        crackBtn:SetText("Crack one now")
        crackBtn:SetScript("OnClick", function()
            if not OpenOneClam() then
                core:Print("No clams to open (or busy / no free bag space).")
            end
            core:UpdateButton()
        end)

        local resetBtn = CreateFrame("Button", "ClamCrackerOptReset", panel, "UIPanelButtonTemplate")
        resetBtn:SetWidth(170)
        resetBtn:SetHeight(22)
        resetBtn:SetPoint("LEFT", crackBtn, "RIGHT", 12, 0)
        resetBtn:SetText("Reset button position")
        resetBtn:SetScript("OnClick", function()
            ClamCrackerDB.buttonPos = { point = "CENTER", x = 200, y = 0 }
            button:ClearAllPoints()
            button:SetPoint("CENTER", UIParent, "CENTER", 200, 0)
            core:Print("button position reset.")
        end)

        panel:SetScript("OnShow", function()
            for key, cb in pairs(checks) do
                cb:SetChecked(ClamCrackerDB[key] and true or false)
            end
            if slider then slider:SetValue(ClamCrackerDB.minFreeSlots or 1) end
        end)

        -- Register with the newest settings API available, with a legacy fallback.
        if Settings and Settings.RegisterCanvasLayoutCategory then
            local category = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
            if Settings.RegisterAddOnCategory then Settings.RegisterAddOnCategory(category) end
            core.optionsCategory = category
        elseif InterfaceOptions_AddCategory then
            InterfaceOptions_AddCategory(panel)
        end
    end

    function core:OpenOptions()
        if Settings and Settings.OpenToCategory and self.optionsCategory then
            local id = self.optionsCategory.GetID and self.optionsCategory:GetID() or self.optionsCategory.ID
            Settings.OpenToCategory(id)
        elseif InterfaceOptionsFrame_OpenToCategory and panel then
            InterfaceOptionsFrame_OpenToCategory(panel)
            InterfaceOptionsFrame_OpenToCategory(panel) -- classic clients need the call twice
        else
            self:Print("options panel is not available on this client.")
        end
    end

    -- Build the panel once saved variables exist (core's PLAYER_LOGIN handler
    -- was registered first, so ClamCrackerDB is ready by the time this fires).
    local loader = CreateFrame("Frame")
    loader:RegisterEvent("PLAYER_LOGIN")
    loader:SetScript("OnEvent", function(self)
        self:UnregisterAllEvents()
        BuildPanel()
    end)
end
