-- LAGDeathRattles: page under Options > AddOns > LAGDeathRattles.
local _, LDR = ...

local panel = CreateFrame("Frame", "LAGDeathRattlesOptionsPanel")
panel.name = "LAGDeathRattles"

local widgets = {}
local y = -16
local RefreshList   -- defined further down

local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalHuge")
title:SetPoint("TOPLEFT", 16, y)
title:SetText("LAGDeathRattles")
local version = panel:CreateFontString(nil, "ARTWORK", "GameFontDisable")
version:SetPoint("BOTTOMLEFT", title, "BOTTOMRIGHT", 8, 2)
y = y - 40

local function Tooltip(frame, label, text)
    frame:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(label, 1, 1, 1)
        GameTooltip:AddLine(text, nil, nil, nil, true)
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", GameTooltip_Hide)
end

local function NewCheckbox(parent)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(26, 26)
    cb.label = cb:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    cb.label:SetPoint("LEFT", cb, "RIGHT", 4, 1)
    return cb
end

local function Checkbox(key, label, tooltip)
    local cb = NewCheckbox(panel)
    cb:SetPoint("TOPLEFT", 16, y)
    cb.label:SetText(label)
    cb:SetScript("OnClick", function(self)
        LDR.db[key] = self:GetChecked() and true or false
    end)
    if tooltip then Tooltip(cb, label, tooltip) end
    function cb:Refresh() self:SetChecked(LDR.db[key]) end
    widgets[#widgets + 1] = cb
    y = y - 28
end

local function Button(parent, text, width, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 22)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end

Checkbox("enabled", "Enable death rattles")
Checkbox("guildAlerts", "Also play for guild members outside my group (open world)",
    "Opt-in. Guild deaths are sent as hidden addon messages, which only work outside dungeons and raids.")
Checkbox("ownDeath", "Play the rattle when I die myself")
Checkbox("chatMessage", "Show \"<name> has died\" in chat")
y = y - 8

---------------------------------------------------------------------------
-- Add a sound
---------------------------------------------------------------------------

local soundHeader = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
soundHeader:SetPoint("TOPLEFT", 16, y)
soundHeader:SetText("Death rattle sounds")
y = y - 24

local addLabel = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
addLabel:SetPoint("TOPLEFT", 16, y - 5)
addLabel:SetText("Sounds\\deathrattle_")

local addBox = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
addBox:SetSize(120, 20)
addBox:SetPoint("LEFT", addLabel, "RIGHT", 8, 0)
addBox:SetAutoFocus(false)
addBox:SetMaxLetters(40)

local mp3Label = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
mp3Label:SetPoint("LEFT", addBox, "RIGHT", 4, 0)
mp3Label:SetText(".mp3")

local status = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")

local function SetStatus(ok, text)
    status:SetText((ok and "|cff40ff40" or "|cffff6060") .. text .. "|r")
end

local addButton = Button(panel, "Add sound", 90, function()
    local ok, text = LDR.AddSound(addBox:GetText())
    if ok then
        addBox:SetText("")
        text = text .. " Restart the game if the file is new."
    end
    SetStatus(ok, text)
end)
addButton:SetPoint("LEFT", mp3Label, "RIGHT", 10, 0)
addBox:SetScript("OnEnterPressed", function(self) addButton:Click(); self:ClearFocus() end)
addBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)

local removeButton = Button(panel, "Remove", 70, function()
    local ok, text = LDR.RemoveSound(addBox:GetText())
    if ok then addBox:SetText("") end
    SetStatus(ok, text)
end)
removeButton:SetPoint("LEFT", addButton, "RIGHT", 4, 0)
Tooltip(removeButton, "Remove", "Removes a sound you added in-game (type its name in the box). "
    .. "Characters using it go back to Default. Sounds shipped in Sounds.lua can't be removed here.")

status:SetPoint("TOPLEFT", 16, y - 28)
y = y - 50

---------------------------------------------------------------------------
-- Registered characters
---------------------------------------------------------------------------

local header = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
header:SetPoint("TOPLEFT", 16, y)
header:SetText("Characters with LAGDeathRattles")
y = y - 22

local hint = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
hint:SetPoint("TOPLEFT", 16, y)
hint:SetText("Ticked characters play their death rattle. New characters are added automatically.")
y = y - 22

local selectAll = Button(panel, "Select all", 120, function() LDR.SetAllHeard(true) end)
selectAll:SetPoint("TOPLEFT", 16, y)
local deselectAll = Button(panel, "Deselect all", 120, function() LDR.SetAllHeard(false) end)
deselectAll:SetPoint("LEFT", selectAll, "RIGHT", 6, 0)
local count = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
count:SetPoint("LEFT", deselectAll, "RIGHT", 14, 0)
y = y - 30

-- Scrollable list box
local box = CreateFrame("Frame", nil, panel, BackdropTemplateMixin and "BackdropTemplate" or nil)
box:SetPoint("TOPLEFT", 16, y)
box:SetPoint("BOTTOMRIGHT", -16, 16)
if box.SetBackdrop then
    box:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    box:SetBackdropColor(0, 0, 0, 0.4)
    box:SetBackdropBorderColor(0.5, 0.5, 0.5, 0.8)
end

local scroll
do
    local ok, sf = pcall(CreateFrame, "ScrollFrame", "LAGDeathRattlesUserScroll", box,
        "UIPanelScrollFrameTemplate")
    if not ok then
        sf = CreateFrame("ScrollFrame", nil, box)
        sf:EnableMouseWheel(true)
        sf:SetScript("OnMouseWheel", function(self, delta)
            local max = self:GetVerticalScrollRange()
            self:SetVerticalScroll(math.min(max, math.max(0, self:GetVerticalScroll() - delta * 28)))
        end)
    end
    scroll = sf
end
scroll:SetPoint("TOPLEFT", 6, -6)
scroll:SetPoint("BOTTOMRIGHT", -28, 6)
local list = CreateFrame("Frame", nil, scroll)
list:SetSize(520, 10)
scroll:SetScrollChild(list)
box:SetScript("OnSizeChanged", function(self, w)
    if w and w > 60 then list:SetWidth(w - 40) end
end)

local empty = list:CreateFontString(nil, "ARTWORK", "GameFontDisable")
empty:SetPoint("TOPLEFT", 8, -8)
empty:SetText("No characters registered yet. They appear here once they log in or join your group.")

local ROW_HEIGHT = 28
local rows = {}

-- "Default (sarang)" for a sound from Sounds.lua, plain "Default" for the fallback sound.
local function DefaultLabel(name)
    local s = LDR.DefaultSound(name)
    return s == "default" and "Default" or ("Default (" .. s .. ")")
end

local function SoundLabel(name)
    return LDR.GetAssignedSound(name) or DefaultLabel(name)
end

-- Sounds offered besides Default. "default" (the fallback) is only listed when Default
-- plays something else, so it never shows twice.
local function PickableSounds(name)
    local list = {}
    local skipDefault = LDR.DefaultSound(name) == "default"
    for _, s in ipairs(LDR.GetSoundList()) do
        if not (skipDefault and s == "default") then list[#list + 1] = s end
    end
    return list
end

-- Sound picker: the game's menu system when available, else click to cycle.
local function OpenSoundMenu(button, name)
    local function choose(sound)
        LDR.SetAssignedSound(name, sound)
        RefreshList()
    end
    if MenuUtil and MenuUtil.CreateContextMenu then
        MenuUtil.CreateContextMenu(button, function(_, root)
            root:CreateTitle(name)
            root:CreateRadio(DefaultLabel(name),
                function() return LDR.GetAssignedSound(name) == nil end,
                function() choose(nil) end)
            for _, sound in ipairs(PickableSounds(name)) do
                root:CreateRadio(sound,
                    function() return LDR.GetAssignedSound(name) == sound end,
                    function() choose(sound) end)
            end
        end)
    else
        local options = { false }
        for _, s in ipairs(PickableSounds(name)) do options[#options + 1] = s end
        local current = LDR.GetAssignedSound(name) or false
        for i, s in ipairs(options) do
            if s == current then
                local nextSound = options[i % #options + 1]
                choose(nextSound or nil)
                return
            end
        end
        choose(nil)
    end
end

local function GetRow(i)
    local row = rows[i]
    if row then return row end
    row = CreateFrame("Frame", nil, list)
    row:SetHeight(ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 4, -4 - (i - 1) * ROW_HEIGHT)
    row:SetPoint("RIGHT", list, "RIGHT", -4, 0)

    row.check = NewCheckbox(row)
    row.check:SetPoint("LEFT", 0, 0)
    row.check:SetScript("OnClick", function(self)
        LDR.SetHeard(row.charName, self:GetChecked() and true or false)
        RefreshList()
    end)

    row.test = Button(row, "Test", 54, function() LDR.PlayRattle(row.charName, false, true) end)
    row.test:SetPoint("RIGHT", row, "RIGHT", 0, 0)

    row.sound = Button(row, "", 180, function(self) OpenSoundMenu(self, row.charName) end)
    row.sound:SetPoint("RIGHT", row.test, "LEFT", -6, 0)
    row.sound.arrow = row.sound:CreateTexture(nil, "OVERLAY")
    row.sound.arrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
    row.sound.arrow:SetSize(12, 12)
    row.sound.arrow:SetPoint("RIGHT", -6, 0)
    row.sound:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Death rattle", 1, 1, 1)
        GameTooltip:AddLine("Choose which sound plays when this character dies.", nil, nil, nil, true)
        local alts = LDR.GetAlts(row.charName)
        if alts and #alts > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Applies to every character on this player's account: "
                .. table.concat(alts, ", ") .. ".", 1, 0.82, 0, true)
        end
        GameTooltip:Show()
    end)
    row.sound:SetScript("OnLeave", GameTooltip_Hide)

    rows[i] = row
    return row
end

function RefreshList()
    local names = LDR.GetUsers()
    local heard = 0
    for i, name in ipairs(names) do
        local row = GetRow(i)
        row.charName = name
        row.check.label:SetText(name)
        row.check:SetChecked(LDR.IsHeard(name))
        row.sound:SetText(SoundLabel(name))
        row:Show()
        if LDR.IsHeard(name) then heard = heard + 1 end
    end
    for i = #names + 1, #rows do rows[i]:Hide() end
    list:SetHeight(math.max(10, #names * ROW_HEIGHT + 8))
    empty:SetShown(#names == 0)
    count:SetText(("%d of %d heard"):format(heard, #names))
end

---------------------------------------------------------------------------
-- Refresh / registration
---------------------------------------------------------------------------

-- Only while the panel is open; opening it (OnShow) always refreshes.
function LDR.RefreshOptions()
    if not LDR.db or not panel:IsVisible() then return end
    for _, w in ipairs(widgets) do w:Refresh() end
    version:SetText("v" .. LDR.version)
    RefreshList()
end
panel:SetScript("OnShow", LDR.RefreshOptions)

local category
if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
    category = Settings.RegisterCanvasLayoutCategory(panel, "LAGDeathRattles")
    Settings.RegisterAddOnCategory(category)
elseif InterfaceOptions_AddCategory then
    InterfaceOptions_AddCategory(panel)
end

function LDR.OpenOptions()
    if Settings and Settings.OpenToCategory and category then
        Settings.OpenToCategory(category.GetID and category:GetID() or category.ID)
    elseif InterfaceOptionsFrame_OpenToCategory then
        InterfaceOptionsFrame_OpenToCategory(panel)
        InterfaceOptionsFrame_OpenToCategory(panel)
    end
end
