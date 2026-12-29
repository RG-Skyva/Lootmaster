local ADDON_FOLDER = ...
local ADDON_VERSION = (GetAddOnMetadata and GetAddOnMetadata(ADDON_FOLDER or "SkyvasLootmaster", "Version")) or "1.2.0"
local ADDON_MESSAGE_PREFIX = "SkyvasLM"

SkyvasLootmasterDB = SkyvasLootmasterDB or {}

local SLM = CreateFrame("Frame", "SkyvasLootmasterCore")
SLM.items = {}
SLM.currentIndex = 0
SLM.activeItem = nil
SLM.rows = {}
SLM.loaded = false
SLM.recentWins = {}
SLM.pendingTradeItems = {}
SLM.pendingTradePlayerName = nil
SLM.shortcutHookedButtons = {}
SLM.currentView = "loot"
SLM.wishlistRows = {}

local UpdateDialog
local UpdateWishlistView
local UpdateMasterLootSettingsView
local CreateButton
local SmallHeaderFont
local HandleMasterLootOpened
local RefreshMasterLootFallbackDialog
local VIEW_TAB_WIDTH = 22
local VIEW_TAB_HEIGHT = 68
local WIN_TRADE_WINDOW_SECONDS = 300
local ROLL_WINDOW_SECONDS = 300
local LOGIN_RAID_RESTORE_SECONDS = 10
local LOOT_THRESHOLD_TIMEOUT_SECONDS = 5
local LOOT_CONFIRM_TIMEOUT_SECONDS = 5
local LOOT_THRESHOLD_OPTIONS = {
    { label = "Unchanged", short = "-" },
    { value = 2, label = "Green", short = "Green" },
    { value = 3, label = "Blue", short = "Blue" },
    { value = 4, label = "Epic", short = "Epic" },
}
local SHARD_ITEM_IDS = {
    [45038] = true,
    [50274] = true,
}

-- Flat look shared by all windows. Everything is drawn with plain color textures, so no image files are needed.
local Style = {
    boxes = {},
    edgeSize = 1,
    window = { 0.07, 0.07, 0.09, 0.85 },
    header = { 1, 1, 1, 0.05 },
    inactiveTab = { 0.12, 0.12, 0.15, 0.85 },
    field = { 0.03, 0.03, 0.04, 1 },
    border = { 0.27, 0.27, 0.32, 1 },
    accent = { 0.85, 0.65, 0.13, 1 },
    button = { 0.16, 0.16, 0.20, 1 },
    pushed = { 0.10, 0.10, 0.13, 1 },
    disabled = { 0.10, 0.10, 0.12, 1 },
    glyph = { 0.75, 0.75, 0.78, 1 },
}

-- Thickness of a line in whole screen pixels, otherwise thin lines vanish at small UI scales.
function Style.GetEdgeSize()
    local resolution = GetCVar and GetCVar("gxResolution")
    local screenHeight = tonumber(string.match(resolution or "", "%d+x(%d+)"))
    local scale = UIParent:GetEffectiveScale()
    if not screenHeight or screenHeight <= 0 or not scale or scale <= 0 then
        return 1
    end

    local pixel = 768 / screenHeight / scale
    return math.max(1, math.floor(1 / pixel + 0.5)) * pixel
end

function Style.ApplyEdgeSize(box)
    box.top:SetHeight(Style.edgeSize)
    box.bottom:SetHeight(Style.edgeSize)
    box.left:SetWidth(Style.edgeSize)
    box.right:SetWidth(Style.edgeSize)
end

-- Called when a window opens. Only does work after the UI scale or resolution has changed.
function Style.Refresh()
    local edgeSize = Style.GetEdgeSize()
    if edgeSize == Style.edgeSize then
        return
    end

    Style.edgeSize = edgeSize
    for _, box in ipairs(Style.boxes) do
        Style.ApplyEdgeSize(box)
    end
end

function Style.SetColor(texture, color)
    texture:SetTexture(color[1], color[2], color[3], color[4])
end

function Style.SetBorderColor(box, color)
    Style.SetColor(box.top, color)
    Style.SetColor(box.bottom, color)
    Style.SetColor(box.left, color)
    Style.SetColor(box.right, color)
end

-- Places a texture inside its frame, with the given distances to the frame's edges.
function Style.Inset(texture, frame, left, right, top, bottom)
    texture:ClearAllPoints()
    texture:SetPoint("TOPLEFT", frame, "TOPLEFT", left, -top)
    texture:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -right, bottom)
end

function Style.AddBox(frame, fillColor, left, right, top, bottom)
    left, right, top, bottom = left or 0, right or 0, top or 0, bottom or 0
    local box = {}

    if fillColor then
        box.fill = frame:CreateTexture(nil, "BACKGROUND")
        Style.SetColor(box.fill, fillColor)
        Style.Inset(box.fill, frame, left, right, top, bottom)
    end

    for _, side in ipairs({ "top", "bottom", "left", "right" }) do
        box[side] = frame:CreateTexture(nil, "OVERLAY")
    end
    box.top:SetPoint("TOPLEFT", frame, "TOPLEFT", left, -top)
    box.top:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -right, -top)
    box.bottom:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", left, bottom)
    box.bottom:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -right, bottom)
    box.left:SetPoint("TOPLEFT", frame, "TOPLEFT", left, -top)
    box.left:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", left, bottom)
    box.right:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -right, -top)
    box.right:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -right, bottom)

    Style.SetBorderColor(box, Style.border)
    Style.ApplyEdgeSize(box)
    table.insert(Style.boxes, box)
    return box
end

-- The client switches between these textures itself, so no extra scripts are needed.
function Style.SetStateTexture(button, state, color, left, right, top, bottom)
    local texture = button["Get" .. state .. "Texture"](button)
    if not texture then
        texture = button:CreateTexture(nil, "ARTWORK")
        button["Set" .. state .. "Texture"](button, texture)
    end
    Style.SetColor(texture, color)
    Style.Inset(texture, button, left, right, top, bottom)
    return texture
end

function Style.SkinButton(button, left, right, top, bottom)
    left, right, top, bottom = left or 0, right or 0, top or 0, bottom or 0
    Style.SetStateTexture(button, "Normal", Style.button, left, right, top, bottom)
    Style.SetStateTexture(button, "Pushed", Style.pushed, left, right, top, bottom)
    Style.SetStateTexture(button, "Disabled", Style.disabled, left, right, top, bottom)
    local highlight = Style.SetStateTexture(button, "Highlight", { 0.85, 0.65, 0.13, 0.25 }, left, right, top, bottom)
    highlight:SetBlendMode("ADD")
    button.box = Style.AddBox(button, nil, left, right, top, bottom)
end

function Style.AddArrow(button, pointsUp)
    for row = 1, 4 do
        local line = button:CreateTexture(nil, "OVERLAY")
        Style.SetColor(line, Style.glyph)
        line:SetWidth(row * 2)
        line:SetHeight(1.2)
        line:SetPoint("CENTER", button, "CENTER", 0, pointsUp and (2.5 - row) or (row - 2.5))
    end
end

function Style.AddTooltip(frame, title, ...)
    local lines = { ... }
    frame:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(title, 1, 1, 1)
        for _, line in ipairs(lines) do
            GameTooltip:AddLine(line, 0.65, 0.65, 0.65, 1)
        end
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
end

-- Extends the check button over its label, so the label shows the tooltip and can be clicked as well.
function Style.AddCheckButtonTooltip(button, label, ...)
    button:SetHitRectInsets(0, -label:GetStringWidth(), 0, 0)
    Style.AddTooltip(button, label:GetText(), ...)
end

-- Text cannot react to the mouse itself, so an invisible frame lies on top of it.
function Style.AddLabelTooltip(parent, label, title, ...)
    local area = CreateFrame("Frame", nil, parent)
    area:SetAllPoints(label)
    area:EnableMouse(true)
    Style.AddTooltip(area, title, ...)
end

function Style.CreateCheckButton(parent, name)
    local button = CreateFrame("CheckButton", name, parent)
    button:SetWidth(24)
    button:SetHeight(24)
    Style.AddBox(button, Style.field, 5, 5, 5, 5)
    Style.SetStateTexture(button, "Checked", Style.accent, 8, 8, 8, 8)
    local highlight = Style.SetStateTexture(button, "Highlight", { 0.85, 0.65, 0.13, 0.25 }, 5, 5, 5, 5)
    highlight:SetBlendMode("ADD")
    return button
end

function Style.HideTemplateTextures(frame)
    for _, suffix in ipairs({ "Left", "Middle", "Right" }) do
        local texture = _G[frame:GetName() .. suffix]
        if texture then
            texture:SetAlpha(0)
        end
    end
end

-- Must run after the input's own scripts are set, because SetScript would drop the hooks.
function Style.SkinInput(input)
    Style.HideTemplateTextures(input)
    local box = Style.AddBox(input, Style.field, -5, 0, 0, 0)
    input:HookScript("OnEditFocusGained", function()
        Style.SetBorderColor(box, Style.accent)
    end)
    input:HookScript("OnEditFocusLost", function()
        Style.SetBorderColor(box, Style.border)
    end)
end

function Style.SkinDropdown(dropdown)
    Style.HideTemplateTextures(dropdown)
    Style.AddBox(dropdown, Style.field, 16, 16, 2, 8)
    local button = _G[dropdown:GetName() .. "Button"]
    Style.SkinButton(button, 0, 0, 1, 1)
    Style.AddArrow(button, false)
end

function Style.SkinScrollBar(scroll)
    local bar = _G[scroll:GetName() .. "ScrollBar"]
    local upButton = _G[bar:GetName() .. "ScrollUpButton"]
    local downButton = _G[bar:GetName() .. "ScrollDownButton"]
    Style.SkinButton(upButton)
    Style.AddArrow(upButton, true)
    Style.SkinButton(downButton)
    Style.AddArrow(downButton, false)

    local track = bar:CreateTexture(nil, "BACKGROUND")
    Style.SetColor(track, Style.field)
    Style.Inset(track, bar, 5, 5, 2, 2)

    local thumb = bar:GetThumbTexture()
    Style.SetColor(thumb, Style.border)
    thumb:SetWidth(6)
end

-- The window is English, but everything sent to the raid stays German (chatLabel).
local GROUP_ORDER = {
    { key = "UlduarMount", label = "Ulduar Mount", range = "50%-100%" },
    { key = "FR", label = "Focus", chatLabel = "Fokus", range = "101-200" },
    { key = "Main", label = "Main", range = "1-100" },
    { key = "Sec", label = "Second", range = "1-99" },
    { key = "Third", label = "Third", range = "1-98" },
}

local GROUP_LABEL_BY_MAX = {
    [98] = "Third",
    [99] = "Sec",
    [100] = "Main",
}

local function ExtractItemLink(message)
    if not message then
        return nil
    end

    return string.match(message, "(|c%x+|Hitem:[^|]+|h%[[^%]]+%]|h|r)")
end

local function ExtractSingleItemLink(message)
    local itemLink
    local itemCount = 0

    if not message then
        return nil
    end

    for link in string.gmatch(message, "(|c%x+|Hitem:[^|]+|h%[[^%]]+%]|h|r)") do
        itemCount = itemCount + 1
        itemLink = link
        if itemCount > 1 then
            return nil
        end
    end

    if itemCount == 1 then
        return itemLink
    end

    return nil
end

local function ExtractItemName(itemLink)
    return string.match(itemLink or "", "%[([^%]]+)%]") or itemLink or "Unknown item"
end

local function ExtractItemId(itemLink)
    return tonumber(string.match(itemLink or "", "item:(%d+)"))
end

local function GetBaseItemLink(itemLink)
    local itemId = ExtractItemId(itemLink)
    if not itemId then
        return itemLink
    end

    local _, baseItemLink = GetItemInfo(itemId)
    if baseItemLink then
        return baseItemLink
    end

    local color = string.match(itemLink or "", "^(|c%x%x%x%x%x%x%x%x)") or "|cffffffff"
    local itemName = ExtractItemName(itemLink)
    return color .. "|Hitem:" .. itemId .. ":0:0:0:0:0:0:0:0|h[" .. itemName .. "]|h|r"
end

local function IsBindOnEquip(itemLink)
    if not itemLink then
        return false
    end

    if not SLM.scanTooltip then
        SLM.scanTooltip = CreateFrame("GameTooltip", "SkyvasLootmasterScanTooltip", UIParent, "GameTooltipTemplate")
        SLM.scanTooltip:SetOwner(UIParent, "ANCHOR_NONE")
    end

    SLM.scanTooltip:ClearLines()
    SLM.scanTooltip:SetHyperlink(itemLink)

    for index = 1, SLM.scanTooltip:NumLines() do
        local line = _G["SkyvasLootmasterScanTooltipTextLeft" .. index]
        local text = line and line:GetText()
        if text == ITEM_BIND_ON_EQUIP or text == "Wird beim Anlegen gebunden" or text == "Binds when equipped" then
            return true
        end
    end

    return false
end

local function GetItemStatText(itemLink)
    if not itemLink then
        return ""
    end

    if not SLM.scanTooltip then
        SLM.scanTooltip = CreateFrame("GameTooltip", "SkyvasLootmasterScanTooltip", UIParent, "GameTooltipTemplate")
        SLM.scanTooltip:SetOwner(UIParent, "ANCHOR_NONE")
    end

    SLM.scanTooltip:ClearLines()
    SLM.scanTooltip:SetHyperlink(itemLink)

    local stats = {
        { label = "Stärke", patterns = { "Stärke", "Strength" } },
        { label = "Bewe", patterns = { "Beweglichkeit", "Agility" } },
        { label = "ZM", patterns = { "Zaubermacht", "Spell Power" }, requireEquipLine = true },
        { label = "Tempo", patterns = { "Tempo", "Haste" }, requireEquipLine = true },
        { label = "Wille", patterns = { "Willenskraft", "Spirit" }, requireEquipLine = true },
        { label = "Hit", patterns = { "Erhöht Trefferwertung", "Increases hit rating", "Increases your hit rating" }, requireEquipLine = true },
        { label = "Krit", patterns = { "kritische Trefferwertung", "Critical Strike Rating", "Crit Rating" }, requireEquipLine = true },
        { label = "ARP", patterns = { "Rüstungsdurchschlagwertung", "Armor Penetration" }, requireEquipLine = true },
        { label = "WK", patterns = { "Waffenkundewertung", "Expertise Rating" }, requireEquipLine = true },
        { label = "mp5", patterns = { "alle 5 Sek", "per 5 sec", "per 5 seconds", "MP5" }, requireEquipLine = true },
        { label = "Def", patterns = { "Verteidigungswertung", "Defense Rating" }, requireEquipLine = true },
        { label = "Dodge", patterns = { "Ausweichwertung", "Dodge Rating" }, requireEquipLine = true },
        { label = "Parry", patterns = { "Parierwertung", "Parry Rating" }, requireEquipLine = true },
    }
    local found = {}

    for index = 1, SLM.scanTooltip:NumLines() do
        local line = _G["SkyvasLootmasterScanTooltipTextLeft" .. index]
        local text = line and line:GetText()
        if text then
            local isEquipLine = string.find(text, "Anlegen")
            for statIndex, stat in ipairs(stats) do
                if not found[statIndex] and (not stat.requireEquipLine or isEquipLine) then
                    for _, pattern in ipairs(stat.patterns) do
                        if string.find(text, pattern) then
                            found[statIndex] = true
                            break
                        end
                    end
                end
            end
        end
    end

    local labels = {}
    for statIndex, stat in ipairs(stats) do
        if found[statIndex] then
            table.insert(labels, stat.label)
        end
    end

    return table.concat(labels, "/")
end

local function GetItemEquipLocationText(itemLink)
    local _, _, _, _, _, _, _, _, equipLocation = GetItemInfo(itemLink)
    local locations = {
        INVTYPE_HEAD = "Kopf",
        INVTYPE_NECK = "Hals",
        INVTYPE_SHOULDER = "Schulter",
        INVTYPE_CLOAK = "Umhang",
        INVTYPE_CHEST = "Brust",
        INVTYPE_ROBE = "Brust",
        INVTYPE_WRIST = "Handgelenk",
        INVTYPE_HAND = "Hand",
        INVTYPE_WAIST = "Taille",
        INVTYPE_LEGS = "Beine",
        INVTYPE_FEET = "Füße",
        INVTYPE_FINGER = "Ring",
        INVTYPE_TRINKET = "Trinket",
        INVTYPE_WEAPON = "Waffe",
        INVTYPE_2HWEAPON = "2H",
        INVTYPE_WEAPONMAINHAND = "Mainhand",
        INVTYPE_WEAPONOFFHAND = "Offhand",
        INVTYPE_HOLDABLE = "Offhand",
        INVTYPE_SHIELD = "Schild",
        INVTYPE_RANGED = "Fernkampf",
        INVTYPE_RANGEDRIGHT = "Fernkampf",
        INVTYPE_THROWN = "Wurfwaffe",
        INVTYPE_RELIC = "Relikt",
    }

    return locations[equipLocation] or ""
end

local function GetItemArmorTypeText(itemLink)
    local _, _, _, _, _, itemType, itemSubType = GetItemInfo(itemLink)
    if itemType ~= ARMOR and itemType ~= "Armor" and itemType ~= "Rüstung" then
        return ""
    end

    if itemSubType == "Plate" or itemSubType == "Platte" then
        return "Platte"
    elseif itemSubType == "Mail" or itemSubType == "Schwere Rüstung" then
        return "Rüssi"
    elseif itemSubType == "Leather" or itemSubType == "Leder" then
        return "Leder"
    elseif itemSubType == "Cloth" or itemSubType == "Stoff" then
        return "Stoff"
    end

    if not SLM.scanTooltip then
        SLM.scanTooltip = CreateFrame("GameTooltip", "SkyvasLootmasterScanTooltip", UIParent, "GameTooltipTemplate")
        SLM.scanTooltip:SetOwner(UIParent, "ANCHOR_NONE")
    end

    SLM.scanTooltip:ClearLines()
    SLM.scanTooltip:SetHyperlink(itemLink)

    for index = 1, SLM.scanTooltip:NumLines() do
        local line = _G["SkyvasLootmasterScanTooltipTextLeft" .. index]
        local text = line and line:GetText()
        if text then
            if string.find(text, "Platte") or string.find(text, "Plate") then
                return "Platte"
            elseif string.find(text, "Schwere Rüstung") or string.find(text, "Mail") then
                return "Rüssi"
            elseif string.find(text, "Leder") or string.find(text, "Leather") then
                return "Leder"
            elseif string.find(text, "Stoff") or string.find(text, "Cloth") then
                return "Stoff"
            end
        end
    end

    return ""
end

local function GetItemWeaponTypeText(itemLink)
    local _, _, _, _, _, itemType, itemSubType = GetItemInfo(itemLink)
    if itemType ~= WEAPON and itemType ~= "Weapon" and itemType ~= "Waffe" then
        return ""
    end

    itemSubType = itemSubType or ""
    local normalizedItemSubType = string.lower(itemSubType)
    if string.find(normalizedItemSubType, "dolch") or string.find(normalizedItemSubType, "dagger") then
        return "Dolch"
    elseif string.find(normalizedItemSubType, "schwert") or string.find(normalizedItemSubType, "schwerter") or string.find(normalizedItemSubType, "sword") then
        return "Schwert"
    elseif string.find(normalizedItemSubType, "axt") or string.find(normalizedItemSubType, "äxte") or string.find(normalizedItemSubType, "axe") then
        return "Axt"
    elseif string.find(normalizedItemSubType, "streitkolben") or string.find(normalizedItemSubType, "mace") then
        return "Streitkolben"
    elseif string.find(normalizedItemSubType, "stab") or string.find(normalizedItemSubType, "staff") then
        return "Stab"
    elseif string.find(normalizedItemSubType, "stangenwaffe") or string.find(normalizedItemSubType, "polearm") then
        return "Stangenwaffe"
    elseif string.find(normalizedItemSubType, "faustwaffe") or string.find(normalizedItemSubType, "fist") then
        return "Faustwaffe"
    elseif string.find(normalizedItemSubType, "bogen") or string.find(normalizedItemSubType, "bow") then
        return "Bogen"
    elseif string.find(normalizedItemSubType, "armbrust") or string.find(normalizedItemSubType, "crossbow") then
        return "Armbrust"
    elseif string.find(normalizedItemSubType, "schusswaffe") or string.find(normalizedItemSubType, "gun") then
        return "Schusswaffe"
    elseif string.find(normalizedItemSubType, "zauberstab") or string.find(normalizedItemSubType, "wand") then
        return "Zauberstab"
    elseif string.find(normalizedItemSubType, "wurfwaffe") or string.find(normalizedItemSubType, "thrown") then
        return "Wurfwaffe"
    elseif string.find(normalizedItemSubType, "angel") or string.find(normalizedItemSubType, "fishing") then
        return "Angel"
    end

    return itemSubType
end

local function IsRecipeLikeItem(itemLink)
    local itemName = ExtractItemName(itemLink)
    if string.find(itemName, "^Muster:") or string.find(itemName, "^Pläne:") or string.find(itemName, "^Rezept:") then
        return true
    end
    if string.find(itemName, "^Pattern:") or string.find(itemName, "^Plans:") or string.find(itemName, "^Recipe:") then
        return true
    end

    if not SLM.scanTooltip then
        SLM.scanTooltip = CreateFrame("GameTooltip", "SkyvasLootmasterScanTooltip", UIParent, "GameTooltipTemplate")
        SLM.scanTooltip:SetOwner(UIParent, "ANCHOR_NONE")
    end

    SLM.scanTooltip:ClearLines()
    SLM.scanTooltip:SetHyperlink(itemLink)

    for index = 1, SLM.scanTooltip:NumLines() do
        local line = _G["SkyvasLootmasterScanTooltipTextLeft" .. index]
        local text = line and line:GetText()
        if text and (
            string.find(text, "Muster:")
            or string.find(text, "Pläne:")
            or string.find(text, "Rezept:")
            or string.find(text, "Pattern:")
            or string.find(text, "Plans:")
            or string.find(text, "Recipe:")
        ) then
            return true
        end
    end

    return false
end

local function IsSoulboundOrBindOnPickup(itemLink)
    if not itemLink then
        return false
    end

    if not SLM.scanTooltip then
        SLM.scanTooltip = CreateFrame("GameTooltip", "SkyvasLootmasterScanTooltip", UIParent, "GameTooltipTemplate")
        SLM.scanTooltip:SetOwner(UIParent, "ANCHOR_NONE")
    end

    SLM.scanTooltip:ClearLines()
    SLM.scanTooltip:SetHyperlink(itemLink)

    for index = 1, SLM.scanTooltip:NumLines() do
        local line = _G["SkyvasLootmasterScanTooltipTextLeft" .. index]
        local text = line and line:GetText()
        if text and (
            text == ITEM_BIND_ON_PICKUP
            or text == ITEM_SOULBOUND
            or text == ITEM_BIND_QUEST
            or text == "Wird beim Aufheben gebunden"
            or text == "Seelengebunden"
            or text == "Binds when picked up"
            or text == "Soulbound"
        ) then
            return true
        end
    end

    return false
end

local function IsEpicNotSoulbound(itemLink)
    local _, _, quality = GetItemInfo(itemLink)
    local isEpic = quality == 4 or string.match(itemLink or "", "^|cffa335ee")
    return isEpic and not IsSoulboundOrBindOnPickup(itemLink)
end

local function GetTimestamp()
    return date("%H:%M:%S")
end

local function ParseSystemRoll(message)
    if not message then
        return nil
    end

    local name, roll, minRoll, maxRoll = string.match(message, "^([^%s]+) rolls (%d+) %((%d+)%-(%d+)%)")
    if not name then
        name, roll, minRoll, maxRoll = string.match(message, "^([^%s]+) würfelt. Ergebnis: (%d+) %((%d+)%-(%d+)%)")
    end
    if not name then
        name, roll, minRoll, maxRoll = string.match(message, "^([^%s]+) würfelt (%d+) %((%d+)%-(%d+)%)")
    end

    if not name then
        return nil
    end

    roll = tonumber(roll)
    minRoll = tonumber(minRoll)
    maxRoll = tonumber(maxRoll)

    if minRoll == 101 and maxRoll == 200 then
        return name, roll, "FR", maxRoll
    end

    if maxRoll >= 100 and minRoll * 2 == maxRoll then
        return name, roll, "UlduarMount", maxRoll
    end

    if minRoll == 1 and GROUP_LABEL_BY_MAX[maxRoll] then
        return name, roll, GROUP_LABEL_BY_MAX[maxRoll], maxRoll
    end

    return nil
end

local function SortRolls(a, b)
    if a.roll == b.roll then
        return a.name < b.name
    end

    return a.roll > b.roll
end

local function NormalizePlayerName(name)
    return string.match(name or "", "^([^-]+)") or name
end

local function GetPlayerKey(name)
    return string.lower(NormalizePlayerName(name or ""))
end

local function IsOwnMessage(sender)
    if not sender then
        return false
    end

    return GetPlayerKey(sender) == GetPlayerKey(UnitName("player"))
end

local function FindPlayerClass(name)
    local normalizedName = NormalizePlayerName(name)

    if GetNumRaidMembers and GetNumRaidMembers() > 0 then
        for index = 1, GetNumRaidMembers() do
            local raidName, _, _, _, _, classFile = GetRaidRosterInfo(index)
            if NormalizePlayerName(raidName) == normalizedName then
                return classFile
            end
        end
    end

    if GetNumPartyMembers and GetNumPartyMembers() > 0 then
        for index = 1, GetNumPartyMembers() do
            local unit = "party" .. index
            local partyName = UnitName(unit)
            if NormalizePlayerName(partyName) == normalizedName then
                local _, classFile = UnitClass(unit)
                return classFile
            end
        end
    end

    if NormalizePlayerName(UnitName("player")) == normalizedName then
        local _, classFile = UnitClass("player")
        return classFile
    end

    return nil
end

local function ColorizeName(name, classFile)
    local color = classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
    if not color then
        return name
    end

    local red = math.floor((color.r or 1) * 255)
    local green = math.floor((color.g or 1) * 255)
    local blue = math.floor((color.b or 1) * 255)
    return string.format("|cff%02x%02x%02x%s|r", red, green, blue, name)
end

local function GetCurrentItem()
    if SLM.currentIndex <= 0 then
        return nil
    end

    return SLM.items[SLM.currentIndex]
end

local function GetLatestItem()
    local itemCount = table.getn(SLM.items)
    if itemCount == 0 then
        return nil
    end

    return SLM.items[itemCount]
end

local function SaveSession()
    SkyvasLootmasterDB.items = SLM.items
    SkyvasLootmasterDB.currentIndex = SLM.currentIndex
    SkyvasLootmasterDB.recentWins = SLM.recentWins
    SkyvasLootmasterDB.wishlistByCharacter = SkyvasLootmasterDB.wishlistByCharacter or {}
end

local function GetCharacterKey()
    local playerName = UnitName("player") or "Unknown"
    local realmName = GetRealmName and GetRealmName() or "Realm"
    return realmName .. " - " .. playerName
end

local function GetWishlist()
    SkyvasLootmasterDB.wishlistByCharacter = SkyvasLootmasterDB.wishlistByCharacter or {}
    local characterKey = GetCharacterKey()
    SkyvasLootmasterDB.wishlistByCharacter[characterKey] = SkyvasLootmasterDB.wishlistByCharacter[characterKey] or {}
    return SkyvasLootmasterDB.wishlistByCharacter[characterKey]
end

local function GetWishlistSettings()
    SkyvasLootmasterDB.wishlistSettingsByCharacter = SkyvasLootmasterDB.wishlistSettingsByCharacter or {}
    local characterKey = GetCharacterKey()
    SkyvasLootmasterDB.wishlistSettingsByCharacter[characterKey] = SkyvasLootmasterDB.wishlistSettingsByCharacter[characterKey] or {
        soundEnabled = true,
    }

    if SkyvasLootmasterDB.wishlistSettingsByCharacter[characterKey].soundEnabled == nil then
        SkyvasLootmasterDB.wishlistSettingsByCharacter[characterKey].soundEnabled = true
    end
    if SkyvasLootmasterDB.wishlistSettingsByCharacter[characterKey].boeEnabled == nil then
        SkyvasLootmasterDB.wishlistSettingsByCharacter[characterKey].boeEnabled = false
    end
    if SkyvasLootmasterDB.wishlistSettingsByCharacter[characterKey].onlyWishlistPopup == nil then
        SkyvasLootmasterDB.wishlistSettingsByCharacter[characterKey].onlyWishlistPopup = false
    end

    return SkyvasLootmasterDB.wishlistSettingsByCharacter[characterKey]
end

local function GetMasterLootSettings()
    SkyvasLootmasterDB.masterLootSettings = SkyvasLootmasterDB.masterLootSettings or {}
    local settings = SkyvasLootmasterDB.masterLootSettings

    if settings.enabled == nil then
        settings.enabled = false
    end
    if settings.locked == nil then
        settings.locked = false
    end
    if settings.assistantWhisperEnabled == nil then
        settings.assistantWhisperEnabled = false
    end
    if settings.itemStatsEnabled == nil then
        settings.itemStatsEnabled = false
    end
    if settings.shareHistoryEnabled == nil then
        settings.shareHistoryEnabled = true
    end
    settings.lootTarget = settings.lootTarget or ""
    settings.shardTarget = settings.shardTarget or ""
    settings.shardAssignCount = tonumber(settings.shardAssignCount) or 0
    settings.autoInviteKeyword = settings.autoInviteKeyword or ""

    return settings
end

local function UpdateMasterLootShardCounterText()
    if not SLM.masterLootShardLabel then
        return
    end

    local settings = GetMasterLootSettings()
    SLM.masterLootShardLabel:SetText("Shard/Frag (" .. (tonumber(settings.shardAssignCount) or 0) .. ")")
end

local function SaveMasterLootSettings()
    local settings = GetMasterLootSettings()
    if SLM.masterLootEnabledButton then
        settings.enabled = SLM.masterLootEnabledButton:GetChecked() and true or false
    end
    if SLM.masterLootLockButton then
        settings.locked = SLM.masterLootLockButton:GetChecked() and true or false
    end
    if SLM.assistantWhisperButton then
        settings.assistantWhisperEnabled = SLM.assistantWhisperButton:GetChecked() and true or false
    end
    if SLM.itemStatsButton then
        settings.itemStatsEnabled = SLM.itemStatsButton:GetChecked() and true or false
    end
    if SLM.shareHistoryButton then
        settings.shareHistoryEnabled = SLM.shareHistoryButton:GetChecked() and true or false
    end
    if SLM.masterLootTargetInput then
        settings.lootTarget = SLM.masterLootTargetInput:GetText() or ""
    end
    if SLM.masterLootShardInput then
        local shardTarget = SLM.masterLootShardInput:GetText() or ""
        if settings.shardTarget ~= shardTarget then
            settings.shardAssignCount = 0
        end
        settings.shardTarget = shardTarget
    end
    if SLM.autoInviteInput then
        settings.autoInviteKeyword = SLM.autoInviteInput:GetText() or ""
    end
    SaveSession()
    UpdateMasterLootShardCounterText()
end

local function IsInRaidGroup()
    return GetNumRaidMembers and GetNumRaidMembers() > 0
end

local function PrintVersionMessage(message)
    if DEFAULT_CHAT_FRAME then
        DEFAULT_CHAT_FRAME:AddMessage("|cff66ccffSLM:|r " .. message)
    end
end

local function GetShortPlayerName(playerName)
    return string.match(playerName or "", "^[^-]+") or playerName or "Unknown"
end

local function RegisterVersionMessagePrefix()
    if RegisterAddonMessagePrefix then
        RegisterAddonMessagePrefix(ADDON_MESSAGE_PREFIX)
    end
end

local function RequestRaidVersions()
    if not IsInRaidGroup() then
        PrintVersionMessage("Version check is only possible in a raid.")
        return
    end

    RegisterVersionMessagePrefix()
    SLM.versionRequestActive = true
    PrintVersionMessage("Version check sent. Replies:")
    PrintVersionMessage(GetShortPlayerName(UnitName("player")) .. " - " .. ADDON_VERSION)
    SendAddonMessage(ADDON_MESSAGE_PREFIX, "VERSION_REQUEST", "RAID")
end

local function HandleVersionAddonMessage(prefix, addonMessage, addonChannel, addonSender)
    if prefix ~= ADDON_MESSAGE_PREFIX or not addonMessage then
        return
    end

    local playerName = GetShortPlayerName(UnitName("player"))
    local senderName = GetShortPlayerName(addonSender)
    if senderName == playerName then
        return
    end

    if addonMessage == "VERSION_REQUEST" then
        if addonSender and addonSender ~= "" then
            SendAddonMessage(ADDON_MESSAGE_PREFIX, "VERSION_RESPONSE:" .. ADDON_VERSION, "WHISPER", addonSender)
        end
        return
    end

    local version = string.match(addonMessage, "^VERSION_RESPONSE:(.+)$")
    if version and SLM.versionRequestActive then
        PrintVersionMessage(senderName .. " - " .. version)
    end
end

local function ClearMasterLootTargets()
    local settings = GetMasterLootSettings()
    settings.lootTarget = ""
    settings.shardTarget = ""
    settings.shardAssignCount = 0
    settings.previousLootThreshold = nil

    if SLM.masterLootTargetInput then
        SLM.masterLootTargetInput:SetText("")
    end
    if SLM.masterLootShardInput then
        SLM.masterLootShardInput:SetText("")
    end
    UpdateMasterLootShardCounterText()

    SaveSession()
end

local function HandleRaidRosterUpdate()
    local isInRaid = IsInRaidGroup()
    if isInRaid and not SLM.wasInRaidGroup then
        -- After a login or /reload the raid roster can arrive late. That is not a new raid.
        local isSameRaidAfterLogin = SLM.raidRestoreUntil and GetTime() <= SLM.raidRestoreUntil
        if not isSameRaidAfterLogin then
            ClearMasterLootTargets()
        end
    end
    if isInRaid then
        SLM.raidRestoreUntil = nil
    end

    SLM.wasInRaidGroup = isInRaid and true or false
end

local function TrimText(text)
    return string.gsub(text or "", "^%s*(.-)%s*$", "%1")
end

local function NormalizePlayerName(name)
    name = TrimText(name)
    name = string.gsub(name, "%-.+$", "")
    -- string.lower ignores UTF-8 umlauts and accents (À to Þ, except the multiplication sign).
    name = string.gsub(name, "\195([\128-\150\152-\158])", function(character)
        return "\195" .. string.char(string.byte(character) + 32)
    end)
    return string.lower(name)
end

local function IsWishlistSoundEnabled()
    return GetWishlistSettings().soundEnabled
end

local function SetWishlistSoundEnabled(enabled)
    GetWishlistSettings().soundEnabled = enabled and true or false
    SaveSession()
end

local function IsWishlistBoeEnabled()
    return GetWishlistSettings().boeEnabled
end

local function SetWishlistBoeEnabled(enabled)
    GetWishlistSettings().boeEnabled = enabled and true or false
    SaveSession()
end

local function IsOnlyWishlistPopupEnabled()
    return GetWishlistSettings().onlyWishlistPopup
end

local function SetOnlyWishlistPopupEnabled(enabled)
    GetWishlistSettings().onlyWishlistPopup = enabled and true or false
    SaveSession()
end

local function UpdateWishlistSoundButton()
    if not SLM.wishlistSoundButton then
        return
    end

    SLM.wishlistSoundButton:SetChecked(IsWishlistSoundEnabled())
end

local function UpdateWishlistBoeButton()
    if not SLM.wishlistBoeButton then
        return
    end

    SLM.wishlistBoeButton:SetChecked(IsWishlistBoeEnabled())
end

local function UpdateOnlyWishlistPopupButton()
    if not SLM.onlyWishlistPopupButton then
        return
    end

    SLM.onlyWishlistPopupButton:SetChecked(IsOnlyWishlistPopupEnabled())
end

local function PlayWishlistSound()
    if not IsWishlistSoundEnabled() then
        return
    end

    local soundPath = "Interface\\AddOns\\" .. (ADDON_FOLDER or "SkyvasLootmaster") .. "\\DerSchatz.mp3"
    if not PlaySoundFile(soundPath, "Master") then
        PlaySoundFile(soundPath)
    end
end

local function AddWishlistItem(itemText)
    if not itemText or itemText == "" then
        return
    end

    local newItemId = ExtractItemId(itemText)
    for _, wishlistEntry in ipairs(GetWishlist()) do
        local existingItemId = ExtractItemId(wishlistEntry)
        if newItemId and existingItemId == newItemId then
            return
        end

        if not newItemId and not existingItemId and wishlistEntry == itemText then
            return
        end
    end

    table.insert(GetWishlist(), itemText)
    SaveSession()
end

local function AddWishlistItemLink(itemLink)
    if not itemLink then
        return
    end

    AddWishlistItem(itemLink)
    if SLM.currentView == "wishlist" then
        UpdateWishlistView()
    end
end

local function ResetWishlist()
    SkyvasLootmasterDB.wishlistByCharacter = SkyvasLootmasterDB.wishlistByCharacter or {}
    SkyvasLootmasterDB.wishlistByCharacter[GetCharacterKey()] = {}
    SaveSession()
end

local function ConfirmResetWishlist()
    StaticPopupDialogs.SKYVAS_LOOTMASTER_RESET_WISHLIST = {
        text = "Really reset the wishlist?",
        button1 = "Yes",
        button2 = "No",
        OnAccept = function()
            ResetWishlist()
            UpdateWishlistView()
        end,
        timeout = 0,
        whileDead = 1,
        hideOnEscape = 1,
        preferredIndex = 3,
    }
    StaticPopup_Show("SKYVAS_LOOTMASTER_RESET_WISHLIST")
end

local function WishlistContainsItem(itemLink)
    local itemId = ExtractItemId(itemLink)
    if not itemId then
        return false
    end

    for _, wishlistEntry in ipairs(GetWishlist()) do
        if ExtractItemId(wishlistEntry) == itemId then
            return true
        end
    end

    return false
end

local function CreateWishlistAlert()
    if SLM.alertFrame then
        return
    end

    local frame = CreateFrame("Frame", "SkyvasLootmasterWishlistAlert", UIParent)
    frame:SetAllPoints(UIParent)
    frame:SetFrameStrata("FULLSCREEN_DIALOG")
    frame:Hide()

    local size = 86
    frame.top = frame:CreateTexture(nil, "OVERLAY")
    frame.top:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, 0)
    frame.top:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", 0, 0)
    frame.top:SetHeight(size)
    frame.top:SetBlendMode("ADD")

    frame.bottom = frame:CreateTexture(nil, "OVERLAY")
    frame.bottom:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 0, 0)
    frame.bottom:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", 0, 0)
    frame.bottom:SetHeight(size)
    frame.bottom:SetBlendMode("ADD")

    frame.left = frame:CreateTexture(nil, "OVERLAY")
    frame.left:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, 0)
    frame.left:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 0, 0)
    frame.left:SetWidth(size)
    frame.left:SetBlendMode("ADD")

    frame.right = frame:CreateTexture(nil, "OVERLAY")
    frame.right:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", 0, 0)
    frame.right:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", 0, 0)
    frame.right:SetWidth(size)
    frame.right:SetBlendMode("ADD")

    frame.textures = {
        { texture = frame.top, direction = "VERTICAL", outerFirst = false },
        { texture = frame.bottom, direction = "VERTICAL", outerFirst = true },
        { texture = frame.left, direction = "HORIZONTAL", outerFirst = true },
        { texture = frame.right, direction = "HORIZONTAL", outerFirst = false },
    }
    SLM.alertFrame = frame
end

local function SetWishlistAlertTexture(edge, alpha)
    local texture = edge.texture
    local red, green, blue = 0.05, 1, 0.1

    texture:SetTexture(red, green, blue)
    texture:SetAlpha(1)

    if texture.SetGradientAlpha then
        if edge.outerFirst then
            texture:SetGradientAlpha(edge.direction, red, green, blue, alpha, red, green, blue, 0)
        else
            texture:SetGradientAlpha(edge.direction, red, green, blue, 0, red, green, blue, alpha)
        end
    else
        texture:SetAlpha(alpha * 0.45)
    end
end

local function ShowWishlistAlert()
    CreateWishlistAlert()

    local frame = SLM.alertFrame
    frame.elapsed = 0
    frame.duration = 5
    frame:Show()
    frame:SetScript("OnUpdate", function(self, elapsed)
        self.elapsed = self.elapsed + elapsed
        if self.elapsed >= self.duration then
            self:Hide()
            self:SetScript("OnUpdate", nil)
            return
        end

        local alpha = 0.35 + (math.sin(self.elapsed * 9) + 1) * 0.25
        for _, edge in ipairs(self.textures) do
            SetWishlistAlertTexture(edge, alpha)
        end
    end)
end

local function NormalizeRecentWins()
    for playerKey, wins in pairs(SLM.recentWins) do
        if wins.itemId then
            SLM.recentWins[playerKey] = { wins }
        end
    end
end

local function MigrateItem(item)
    item.rolls = item.rolls or {
        UlduarMount = {},
        FR = {},
        Main = {},
        Sec = {},
        Third = {},
    }
    item.rollCountByPlayer = item.rollCountByPlayer or {}
    item.nextRollId = item.nextRollId or 1

    for _, group in ipairs(GROUP_ORDER) do
        item.rolls[group.key] = item.rolls[group.key] or {}
        for _, rollInfo in ipairs(item.rolls[group.key]) do
            rollInfo.groupKey = rollInfo.groupKey or group.key
            if not rollInfo.rollId then
                rollInfo.rollId = item.nextRollId
                item.nextRollId = item.nextRollId + 1
            elseif rollInfo.rollId >= item.nextRollId then
                item.nextRollId = rollInfo.rollId + 1
            end
            if not rollInfo.classFile then
                rollInfo.classFile = FindPlayerClass(rollInfo.name)
            end
            rollInfo.timestamp = rollInfo.timestamp or "--:--:--"
            item.rollCountByPlayer[rollInfo.name] = math.max(item.rollCountByPlayer[rollInfo.name] or 0, rollInfo.rollCount or 1)
        end
    end

    item.startedAt = item.startedAt or time()

    -- Sessions saved by an older version still hold German status texts.
    if item.statusText then
        item.statusText = string.gsub(item.statusText, "^(%S+) mit (%d+)$", "%1 with %2")
        item.statusText = string.gsub(item.statusText, "^Keine gültigen Rolls für ", "No valid rolls for ")
    end
end

local function RestoreSession()
    if SLM.loaded then
        return
    end

    SLM.items = SkyvasLootmasterDB.items or {}
    SLM.currentIndex = tonumber(SkyvasLootmasterDB.currentIndex) or table.getn(SLM.items)
    SLM.recentWins = SkyvasLootmasterDB.recentWins or {}
    NormalizeRecentWins()

    for _, item in ipairs(SLM.items) do
        MigrateItem(item)
    end

    if SLM.currentIndex < 1 or SLM.currentIndex > table.getn(SLM.items) then
        SLM.currentIndex = table.getn(SLM.items)
    end

    SLM.activeItem = GetCurrentItem()
    SLM.loaded = true
end

local function ResetSession()
    SLM.items = {}
    SLM.currentIndex = 0
    SLM.activeItem = nil
    SLM.recentWins = {}
    SkyvasLootmasterDB.items = {}
    SkyvasLootmasterDB.currentIndex = 0
    SkyvasLootmasterDB.recentWins = {}
    UpdateDialog()
end

local function ConfirmResetSession()
    StaticPopupDialogs.SKYVAS_LOOTMASTER_RESET_SESSION = {
        text = "Really reset the session?",
        button1 = "Yes",
        button2 = "No",
        OnAccept = function()
            ResetSession()
            if SLM.statusText then
                SLM.statusText:SetText("Session reset.")
            end
        end,
        timeout = 0,
        whileDead = 1,
        hideOnEscape = 1,
        preferredIndex = 3,
    }
    StaticPopup_Show("SKYVAS_LOOTMASTER_RESET_SESSION")
end

local function GetMasterLootCandidateLegacy(index)
    if not GetMasterLootCandidate or not index then
        return nil
    end

    local ok, name = pcall(GetMasterLootCandidate, index)
    if ok then
        return name
    end

    return nil
end

-- Remembers the assignments made by this addon until the game confirms them. Loot handed out
-- by hand or by other addons is deliberately not reported.
local function RememberLootAttempt(slot, playerName)
    SLM.lootAttempts = SLM.lootAttempts or {}
    local itemLink = GetLootSlotLink(slot)
    table.insert(SLM.lootAttempts, {
        slot = slot,
        itemLink = itemLink,
        itemId = ExtractItemId(itemLink),
        playerName = playerName,
        expiresAt = GetTime() + LOOT_CONFIRM_TIMEOUT_SECONDS,
    })
end

local function RemoveExpiredLootAttempts()
    local attempts = SLM.lootAttempts or {}
    for index = table.getn(attempts), 1, -1 do
        if GetTime() > attempts[index].expiresAt then
            table.remove(attempts, index)
        end
    end
    return attempts
end

-- Only visible to the player: this writes to the own chat window and sends nothing.
local function PrintLootAssignment(attempt)
    if DEFAULT_CHAT_FRAME then
        local playerName = ColorizeName(attempt.playerName, FindPlayerClass(attempt.playerName))
        DEFAULT_CHAT_FRAME:AddMessage("|cff66ccffSkyva's Lootmaster:|r " .. attempt.itemLink .. " given to " .. playerName .. ".")
    end
end

-- "Anna receives loot: [Item]." names the player who really got the item.
local function HandleLootMessage(message)
    local attempts = RemoveExpiredLootAttempts()
    local itemId = ExtractItemId(message)
    if table.getn(attempts) == 0 or not itemId then
        return
    end

    local receivedBy = string.match(message, "^(%S+)")
    if receivedBy == string.match(LOOT_ITEM_SELF or "", "^(%S+)") then
        receivedBy = UnitName("player")
    end

    for index, attempt in ipairs(attempts) do
        if attempt.itemId == itemId and GetPlayerKey(attempt.playerName) == GetPlayerKey(receivedBy) then
            table.remove(attempts, index)
            PrintLootAssignment(attempt)
            return
        end
    end
    for _, attempt in ipairs(attempts) do
        if attempt.itemId == itemId and not attempt.receivedByOther then
            attempt.receivedByOther = true
            return
        end
    end
end

local function PrintConfirmedLootAttempts(self)
    local isWaiting = false
    local attempts = SLM.lootAttempts or {}
    for index = table.getn(attempts), 1, -1 do
        local attempt = attempts[index]
        if attempt.clearedAt then
            if attempt.receivedByOther then
                table.remove(attempts, index)
            elseif GetTime() - attempt.clearedAt >= 1 then
                table.remove(attempts, index)
                PrintLootAssignment(attempt)
            else
                isWaiting = true
            end
        end
    end
    if not isWaiting then
        self:SetScript("OnUpdate", nil)
    end
end

-- Fallback when no loot message arrives: the emptied slot confirms the assignment. Wait a
-- moment first, because the loot message may still name a different player.
local function HandleLootSlotCleared(slot)
    for _, attempt in ipairs(RemoveExpiredLootAttempts()) do
        if attempt.slot == slot and not attempt.clearedAt then
            attempt.clearedAt = GetTime()
            SLM.lootConfirmFrame = SLM.lootConfirmFrame or CreateFrame("Frame")
            SLM.lootConfirmFrame:SetScript("OnUpdate", PrintConfirmedLootAttempts)
            return
        end
    end
end

-- Slot numbers belong to one loot window only.
local function ForgetLootAttemptSlots()
    for _, attempt in ipairs(SLM.lootAttempts or {}) do
        attempt.slot = nil
    end
end

local function GetMasterLootCandidates(slot)
    local candidates = {}
    local seenNames = {}

    local function addCandidate(index, name, isLootCandidate)
        local normalizedName = NormalizePlayerName(name)
        if normalizedName == "" then
            return
        end

        if seenNames[normalizedName] then
            if isLootCandidate then
                seenNames[normalizedName].index = index
                seenNames[normalizedName].isLootCandidate = true
            end
            return
        end

        local candidate = { index = index, name = name, isLootCandidate = isLootCandidate and true or false }
        table.insert(candidates, candidate)
        seenNames[normalizedName] = candidate
    end

    if not GetMasterLootCandidate then
        return candidates
    end

    for index = 1, 40 do
        addCandidate(index, GetMasterLootCandidateLegacy(index), true)
    end

    if GetNumRaidMembers and GetNumRaidMembers() > 0 then
        for raidIndex = 1, GetNumRaidMembers() do
            local name = GetRaidRosterInfo(raidIndex)
            local normalizedRaidName = NormalizePlayerName(name)
            if normalizedRaidName ~= "" then
                addCandidate(nil, name, false)
            end
        end
    end

    return candidates
end

local function GetMasterLootCandidateIndexMap()
    local candidatesByName = {}

    if not GetMasterLootCandidate then
        return candidatesByName
    end

    for index = 1, 40 do
        local candidateName = GetMasterLootCandidateLegacy(index)
        local normalizedName = NormalizePlayerName(candidateName)
        if normalizedName ~= "" and not candidatesByName[normalizedName] then
            candidatesByName[normalizedName] = index
        end
    end

    return candidatesByName
end

local function IsPlayerInGroupOrRaid(playerName)
    local normalizedTarget = NormalizePlayerName(playerName)
    if normalizedTarget == "" then
        return false
    end

    if NormalizePlayerName(UnitName("player")) == normalizedTarget then
        return true
    end

    if GetNumRaidMembers and GetNumRaidMembers() > 0 then
        for index = 1, GetNumRaidMembers() do
            local name = GetRaidRosterInfo(index)
            if NormalizePlayerName(name) == normalizedTarget then
                return true
            end
        end
        return false
    end

    if GetNumPartyMembers and GetNumPartyMembers() > 0 then
        for index = 1, GetNumPartyMembers() do
            if NormalizePlayerName(UnitName("party" .. index)) == normalizedTarget then
                return true
            end
        end
    end

    return false
end

local function GetAutoLootItemQuality(slot, itemLink)
    if itemLink then
        local _, _, itemQuality = GetItemInfo(itemLink)
        if itemQuality then
            return itemQuality
        end

        local color = string.match(itemLink, "^|c(%x%x%x%x%x%x%x%x)")
        if color == "ff1eff00" then
            return 2
        elseif color == "ff0070dd" then
            return 3
        elseif color == "ffa335ee" then
            return 4
        elseif color == "ffff8000" then
            return 5
        elseif color == "ffe6cc80" then
            return 7
        elseif color == "ffffffff" then
            return 1
        elseif color == "ff9d9d9d" then
            return 0
        end
    end

    if GetLootSlotInfo then
        local _, _, _, lootQuality = GetLootSlotInfo(slot)
        return lootQuality
    end

    return nil
end

local function GiveLootToCandidate(slot, candidateIndex)
    if GiveMasterLoot and slot and candidateIndex then
        GiveMasterLoot(slot, candidateIndex)
        return true
    end
    return false
end

local function IncrementShardAssignmentCounter()
    local settings = GetMasterLootSettings()
    settings.shardAssignCount = (tonumber(settings.shardAssignCount) or 0) + 1
    SaveSession()
    UpdateMasterLootShardCounterText()
end

local function CancelMasterLootAssignments()
    SLM.masterLootPendingAssignments = nil
    SLM.masterLootPendingElapsed = nil
    SLM.masterLootPendingIndex = nil
    if SLM.masterLootTimerFrame then
        SLM.masterLootTimerFrame:SetScript("OnUpdate", nil)
    end
end

local function ScheduleMasterLootAssignments(assignments)
    if table.getn(assignments or {}) == 0 then
        return
    end

    table.sort(assignments, function(a, b)
        return (a.slot or 0) > (b.slot or 0)
    end)

    SLM.masterLootTimerFrame = SLM.masterLootTimerFrame or CreateFrame("Frame")
    SLM.masterLootPendingAssignments = assignments
    SLM.masterLootPendingElapsed = 0
    SLM.masterLootPendingIndex = 1
    SLM.masterLootTimerFrame:SetScript("OnUpdate", function(_, elapsed)
        SLM.masterLootPendingElapsed = (SLM.masterLootPendingElapsed or 0) + elapsed
        if SLM.masterLootPendingElapsed < 0.04 then
            return
        end

        if SLM.masterLootSelectionPending or (SLM.masterLootFallbackDialog and SLM.masterLootFallbackDialog:IsShown()) then
            CancelMasterLootAssignments()
            return
        end

        SLM.masterLootPendingElapsed = 0
        local pendingAssignments = SLM.masterLootPendingAssignments or {}
        local assignment = pendingAssignments[SLM.masterLootPendingIndex or 1]
        if not assignment then
            CancelMasterLootAssignments()
            return
        end

        -- Candidate indexes shift when somebody leaves the raid. Search the whole list again
        -- only when the remembered index no longer belongs to the chosen player.
        local wantedName = NormalizePlayerName(assignment.targetName)
        local candidateIndex = assignment.candidateIndex
        if NormalizePlayerName(GetMasterLootCandidateLegacy(candidateIndex)) ~= wantedName then
            candidateIndex = GetMasterLootCandidateIndexMap()[wantedName]
        end
        if not candidateIndex then
            CancelMasterLootAssignments()
            HandleMasterLootOpened()
            return
        end

        -- Only hand out the slot while it still holds the item the target was chosen for.
        local isSameItem = ExtractItemId(GetLootSlotLink(assignment.slot)) == assignment.itemId
        if isSameItem then
            RememberLootAttempt(assignment.slot, GetMasterLootCandidateLegacy(candidateIndex))
            if GiveLootToCandidate(assignment.slot, candidateIndex) and assignment.optionKey == "shard" then
                IncrementShardAssignmentCounter()
            end
        end
        SLM.masterLootPendingIndex = (SLM.masterLootPendingIndex or 1) + 1
    end)
end

local function ApplyMasterLootFallbackSelection()
    local selectedName = SLM.masterLootFallbackSelectedName
    if not selectedName then
        return nil
    end

    -- The input fields only exist once the main window was created, so write the settings directly.
    local settings = GetMasterLootSettings()
    if SLM.masterLootFallbackOption == "shard" then
        if settings.shardTarget ~= selectedName then
            settings.shardAssignCount = 0
        end
        settings.shardTarget = selectedName
        if SLM.masterLootShardInput then
            SLM.masterLootShardInput:SetText(selectedName)
        end
    else
        settings.lootTarget = selectedName
        if SLM.masterLootTargetInput then
            SLM.masterLootTargetInput:SetText(selectedName)
        end
    end

    SaveSession()
    UpdateMasterLootShardCounterText()
    return selectedName
end

local function GetMasterLootOptionLabel(optionKey)
    if optionKey == "shard" then
        return "Shard/Frag"
    end
    return "Loot"
end

local function FindSelectableCandidate(candidates, playerName)
    local normalizedName = NormalizePlayerName(playerName)
    if normalizedName == "" then
        return nil
    end

    for _, candidate in ipairs(candidates) do
        if candidate.selectable and NormalizePlayerName(candidate.name) == normalizedName then
            return candidate
        end
    end

    return nil
end

-- Rebuilds the player list of the selection dialog. Returns false when there is nobody to choose from.
RefreshMasterLootFallbackDialog = function()
    local dialog = SLM.masterLootFallbackDialog
    local candidates = GetMasterLootCandidates(SLM.masterLootFallbackSlot)
    if not dialog or table.getn(candidates) == 0 then
        return false
    end

    local hasLootCandidates = false
    for _, candidate in ipairs(candidates) do
        if candidate.isLootCandidate then
            hasLootCandidates = true
            break
        end
    end
    for _, candidate in ipairs(candidates) do
        -- Without a list from the server any raid member may be chosen for the next loot attempt.
        candidate.selectable = candidate.isLootCandidate or not hasLootCandidates
    end

    local wantedName = SLM.masterLootFallbackWantedName or ""
    -- Never preselect anybody: a hasty click on OK must not hand the loot to the wrong player.
    local selected = FindSelectableCandidate(candidates, SLM.masterLootFallbackSelectedName)
    local selectedName = selected and selected.name or nil

    SLM.masterLootFallbackCandidates = candidates
    SLM.masterLootFallbackHasLootCandidates = hasLootCandidates
    SLM.masterLootFallbackSelectedName = selectedName

    local text = GetMasterLootOptionLabel(SLM.masterLootFallbackOption) .. ": Select a player"
    if wantedName ~= "" and not FindSelectableCandidate(candidates, wantedName) then
        text = wantedName .. " cannot receive this loot.\n" .. text
        dialog:SetHeight(134)
    else
        dialog:SetHeight(118)
    end
    dialog.text:SetText(text)
    UIDropDownMenu_SetSelectedValue(dialog.dropdown, selectedName)
    UIDropDownMenu_SetText(dialog.dropdown, selectedName or "Please select")
    if selectedName then
        dialog.okButton:Enable()
    else
        dialog.okButton:Disable()
    end
    return true
end

local function ShowMasterLootFallbackDialog(slot, itemLink, wantedName, optionKey)
    local candidates = GetMasterLootCandidates(slot)
    if table.getn(candidates) == 0 then
        return
    end

    SLM.masterLootSelectionPending = true
    CancelMasterLootAssignments()
    SLM.masterLootFallbackSlot = slot
    SLM.masterLootFallbackOption = optionKey or "loot"
    SLM.masterLootFallbackWantedName = TrimText(wantedName)
    SLM.masterLootFallbackSelectedName = nil

    if not SLM.masterLootFallbackDialog then
        local dialog = CreateFrame("Frame", "SkyvasLootmasterMasterLootFallbackDialog", UIParent)
        dialog:SetWidth(260)
        dialog:SetHeight(118)
        dialog:SetPoint("CENTER", UIParent, "CENTER", 0, 90)
        dialog:SetFrameStrata("DIALOG")
        dialog:SetMovable(true)
        dialog:EnableMouse(true)
        dialog:RegisterForDrag("LeftButton")
        dialog:SetScript("OnDragStart", dialog.StartMoving)
        dialog:SetScript("OnDragStop", dialog.StopMovingOrSizing)
        Style.AddBox(dialog, Style.window)
        local accentLine = dialog:CreateTexture(nil, "OVERLAY")
        accentLine:SetPoint("TOPLEFT", dialog, "TOPLEFT", 0, 0)
        accentLine:SetPoint("TOPRIGHT", dialog, "TOPRIGHT", 0, 0)
        accentLine:SetHeight(2)
        Style.SetColor(accentLine, Style.accent)
        dialog:SetScript("OnShow", Style.Refresh)
        dialog:Hide()

        dialog.text = dialog:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        dialog.text:SetPoint("TOP", dialog, "TOP", 0, -22)
        dialog.text:SetWidth(220)
        dialog.text:SetJustifyH("CENTER")

        dialog.dropdown = CreateFrame("Frame", "SkyvasLootmasterMasterLootFallbackDropdown", dialog, "UIDropDownMenuTemplate")
        dialog.dropdown:SetPoint("TOP", dialog.text, "BOTTOM", -18, -6)

        Style.SkinDropdown(dialog.dropdown)
        UIDropDownMenu_SetWidth(dialog.dropdown, 150)
        UIDropDownMenu_Initialize(dialog.dropdown, function()
            for _, candidate in ipairs(SLM.masterLootFallbackCandidates or {}) do
                local info = UIDropDownMenu_CreateInfo()
                info.text = candidate.name
                info.value = candidate.name
                if not candidate.selectable then
                    info.text = candidate.name .. " (not eligible)"
                    info.disabled = 1
                end
                info.checked = NormalizePlayerName(SLM.masterLootFallbackSelectedName) == NormalizePlayerName(candidate.name)
                info.func = function(self)
                    SLM.masterLootFallbackSelectedName = self.value
                    UIDropDownMenu_SetSelectedValue(dialog.dropdown, self.value)
                    UIDropDownMenu_SetText(dialog.dropdown, self.value)
                    dialog.okButton:Enable()
                end
                UIDropDownMenu_AddButton(info)
            end
        end)

        dialog.okButton = CreateButton(dialog, "SkyvasLootmasterMasterLootFallbackOkButton", "OK", 70)
        dialog.okButton:SetPoint("BOTTOMLEFT", dialog, "BOTTOMLEFT", 48, 18)
        Style.SetBorderColor(dialog.okButton.box, Style.accent)
        dialog.okButton:SetScript("OnClick", function()
            local selectedName = SLM.masterLootFallbackSelectedName
            if not selectedName then
                return
            end

            -- The chosen player may have left the raid while the dialog was open.
            local canReceiveLoot = GetMasterLootCandidateIndexMap()[NormalizePlayerName(selectedName)] ~= nil
            if SLM.masterLootWindowOpen and SLM.masterLootFallbackHasLootCandidates and not canReceiveLoot then
                SLM.masterLootFallbackWantedName = selectedName
                SLM.masterLootFallbackSelectedName = nil
                if RefreshMasterLootFallbackDialog() then
                    return
                end
            end

            ApplyMasterLootFallbackSelection()
            SLM.masterLootSelectionPending = false
            dialog:Hide()
            if SLM.masterLootWindowOpen and canReceiveLoot then
                HandleMasterLootOpened()
            end
        end)

        dialog.cancelButton = CreateButton(dialog, "SkyvasLootmasterMasterLootFallbackCancelButton", "Cancel", 90)
        dialog.cancelButton:SetPoint("LEFT", dialog.okButton, "RIGHT", 8, 0)
        dialog.cancelButton:SetScript("OnClick", function()
            SLM.masterLootSelectionPending = false
            dialog:Hide()
        end)

        SLM.masterLootFallbackDialog = dialog
    end

    if RefreshMasterLootFallbackDialog() then
        SLM.masterLootFallbackDialog:Show()
    else
        SLM.masterLootSelectionPending = false
    end
end

local function IsPlayerMasterLooter()
    if GetLootMethod then
        local lootMethod, partyMaster, raidMaster = GetLootMethod()
        if lootMethod ~= "master" then
            return false
        end
        if partyMaster == 0 then
            return true
        end
        if raidMaster and raidMaster > 0 and UnitName("raid" .. raidMaster) == UnitName("player") then
            return true
        end
        if partyMaster and UnitName("party" .. partyMaster) == UnitName("player") then
            return true
        end
    end

    return false
end

local function CloseMasterLootSelectionIfNotMasterLooter()
    if IsPlayerMasterLooter() then
        return
    end

    CancelMasterLootAssignments()
    SLM.masterLootSelectionPending = false
    if SLM.masterLootFallbackDialog then
        SLM.masterLootFallbackDialog:Hide()
    end
end

-- Names what a click would do right now.
local function ShowTitleIconTooltip(button)
    GameTooltip:SetOwner(button, "ANCHOR_TOP")
    GameTooltip:SetText(button.getTooltip(), 1, 1, 1)
    GameTooltip:AddLine("Double-click", 0.65, 0.65, 0.65)
    GameTooltip:AddLine("Requires Lead", 0.65, 0.65, 0.65)
    GameTooltip:Show()
end

-- The server confirms a change with a delay, so an open tooltip has to follow the icon.
local function RefreshTitleIconTooltip(button)
    if button and GameTooltip:IsShown() and GameTooltip:IsOwned(button) then
        ShowTitleIconTooltip(button)
    end
end

local function UpdateMasterLootIcon()
    if not SLM.masterLootIcon then
        return
    end

    if IsPlayerMasterLooter() then
        SLM.masterLootIcon:SetAlpha(1)
    else
        SLM.masterLootIcon:SetAlpha(0.35)
    end
    RefreshTitleIconTooltip(SLM.masterLootButton)
end

local function IsHeroicDifficulty()
    local inInstance = false
    if IsInInstance then
        local ok, isInInstance = pcall(IsInInstance)
        inInstance = ok and isInInstance and true or false
    end

    if inInstance and GetInstanceInfo then
        local ok, _, _, difficultyIndex, _, _, playerDifficulty, isDynamicInstance = pcall(GetInstanceInfo)
        if ok then
            difficultyIndex = tonumber(difficultyIndex)
            playerDifficulty = tonumber(playerDifficulty)
            if isDynamicInstance then
                return playerDifficulty == 1
            end

            return difficultyIndex == 3 or difficultyIndex == 4
        end
    end

    if IsInRaidGroup() and GetRaidDifficulty then
        local ok, _, raidDifficultyMode = pcall(GetRaidDifficulty)
        raidDifficultyMode = ok and tonumber(raidDifficultyMode) or nil
        if raidDifficultyMode then
            return raidDifficultyMode == 3 or raidDifficultyMode == 4
        end
    end

    if not IsInRaidGroup() and GetDungeonDifficulty then
        local ok, dungeonDifficulty, dungeonDifficultyName, _, isHeroic = pcall(GetDungeonDifficulty)
        dungeonDifficulty = ok and tonumber(dungeonDifficulty) or nil
        if ok and isHeroic then
            return true
        elseif ok and dungeonDifficultyName and type(dungeonDifficultyName) == "string" and string.find(string.lower(dungeonDifficultyName), "hero") then
            return true
        elseif ok and dungeonDifficultyName and type(dungeonDifficultyName) == "string" and string.find(string.lower(dungeonDifficultyName), "hc") then
            return true
        elseif dungeonDifficulty == 2 then
            return true
        end
    end

    return false
end

local function UpdateHeroicIcon()
    if not SLM.heroicIcon then
        return
    end

    if IsHeroicDifficulty() then
        SLM.heroicIcon:SetVertexColor(1, 1, 1)
        SLM.heroicIcon:SetAlpha(1)
    else
        SLM.heroicIcon:SetVertexColor(0.45, 0.45, 0.45)
        SLM.heroicIcon:SetAlpha(0.75)
    end
    RefreshTitleIconTooltip(SLM.heroicButton)
end

local function UpdateTitleIconButtonLayers()
    if not SLM.frame then
        return
    end

    local iconButtonLevel = SLM.frame:GetFrameLevel() + 20
    if SLM.masterLootButton then
        SLM.masterLootButton:SetFrameLevel(iconButtonLevel)
    end
    if SLM.heroicButton then
        SLM.heroicButton:SetFrameLevel(iconButtonLevel + 1)
    end
    -- The click areas of the icons reach into the close button, which must win there.
    if SLM.closeButton then
        SLM.closeButton:SetFrameLevel(iconButtonLevel + 2)
    end
end

local function ScheduleHeroicIconUpdate()
    if not SLM.heroicIconTimerFrame then
        SLM.heroicIconTimerFrame = CreateFrame("Frame")
    end

    SLM.heroicIconPendingElapsed = 0
    SLM.heroicIconRefreshIndex = 1
    SLM.heroicIconRefreshDelays = { 1, 3, 6 }
    SLM.heroicIconTimerFrame:SetScript("OnUpdate", function(self, elapsed)
        SLM.heroicIconPendingElapsed = (SLM.heroicIconPendingElapsed or 0) + elapsed
        local refreshDelay = SLM.heroicIconRefreshDelays and SLM.heroicIconRefreshDelays[SLM.heroicIconRefreshIndex or 1]
        if not refreshDelay then
            SLM.heroicIconPendingElapsed = nil
            SLM.heroicIconRefreshIndex = nil
            SLM.heroicIconRefreshDelays = nil
            self:SetScript("OnUpdate", nil)
            return
        end
        if SLM.heroicIconPendingElapsed < refreshDelay then
            return
        end

        SLM.heroicIconPendingElapsed = 0
        SLM.heroicIconRefreshIndex = (SLM.heroicIconRefreshIndex or 1) + 1
        UpdateHeroicIcon()
    end)
end

HandleMasterLootOpened = function()
    local settings = GetMasterLootSettings()
    if not settings.enabled or not IsPlayerMasterLooter() or not GetNumLootItems then
        return
    end
    if SLM.masterLootSelectionPending then
        return
    end
    if SLM.masterLootFallbackDialog and SLM.masterLootFallbackDialog:IsShown() then
        return
    end

    -- A name typed into the settings counts even if it was not confirmed with Enter.
    if SLM.masterLootTargetInput and SLM.masterLootShardInput
        and (SLM.masterLootTargetInput:GetText() ~= settings.lootTarget
            or SLM.masterLootShardInput:GetText() ~= settings.shardTarget)
    then
        SaveMasterLootSettings()
    end

    local lootSlots = {}
    local requiredTargets = {}

    for slot = 1, GetNumLootItems() do
        local itemLink = GetLootSlotLink(slot)
        local itemId = ExtractItemId(itemLink)
        local lootQuality = GetAutoLootItemQuality(slot, itemLink)
        if itemId and lootQuality and lootQuality >= 2 then
            local optionKey = "loot"
            local targetName = TrimText(settings.lootTarget)
            if SHARD_ITEM_IDS[itemId] then
                optionKey = "shard"
                targetName = TrimText(settings.shardTarget)
            end

            table.insert(lootSlots, {
                slot = slot,
                itemLink = itemLink,
                optionKey = optionKey,
                targetName = targetName,
            })

            if not requiredTargets[optionKey] then
                requiredTargets[optionKey] = {
                    slot = slot,
                    itemLink = itemLink,
                    targetName = targetName,
                }
            end
        end
    end

    for optionKey, targetInfo in pairs(requiredTargets) do
        if TrimText(targetInfo.targetName) == "" or not IsPlayerInGroupOrRaid(targetInfo.targetName) then
            ShowMasterLootFallbackDialog(targetInfo.slot, targetInfo.itemLink, targetInfo.targetName, optionKey)
            return
        end
    end

    local assignments = {}
    local candidateIndexByName = GetMasterLootCandidateIndexMap()

    for _, lootInfo in ipairs(lootSlots) do
        local candidateIndex = candidateIndexByName[NormalizePlayerName(lootInfo.targetName)]
        if candidateIndex then
            table.insert(assignments, { slot = lootInfo.slot, itemId = ExtractItemId(lootInfo.itemLink), targetName = lootInfo.targetName, candidateIndex = candidateIndex, optionKey = lootInfo.optionKey })
        else
            ShowMasterLootFallbackDialog(lootInfo.slot, lootInfo.itemLink, lootInfo.targetName, lootInfo.optionKey)
            return
        end
    end

    ScheduleMasterLootAssignments(assignments)
end

local function IsAssistantWhisperEnabled()
    return GetMasterLootSettings().assistantWhisperEnabled
end

local function ConfirmGroupLootRequest(playerName)
    StaticPopupDialogs.SKYVAS_LOOTMASTER_GROUP_LOOT_REQUEST = {
        text = (playerName or "A player") .. " wants to switch to group loot.",
        button1 = "Yes",
        button2 = "No",
        OnAccept = function()
            if SetLootMethod then
                SetLootMethod("group")
            end
        end,
        timeout = 0,
        whileDead = 1,
        hideOnEscape = 1,
        preferredIndex = 3,
    }
    StaticPopup_Show("SKYVAS_LOOTMASTER_GROUP_LOOT_REQUEST")
end

local function FindLootMethodUnit(playerName)
    local normalizedTarget = NormalizePlayerName(playerName)
    if normalizedTarget == "" then
        return nil, nil
    end

    if NormalizePlayerName(UnitName("player")) == normalizedTarget then
        return "player", 0
    end

    if GetNumRaidMembers and GetNumRaidMembers() > 0 then
        for index = 1, GetNumRaidMembers() do
            local name = GetRaidRosterInfo(index)
            if NormalizePlayerName(name) == normalizedTarget then
                return "raid" .. index, index
            end
        end
    elseif GetNumPartyMembers then
        for index = 1, GetNumPartyMembers() do
            if NormalizePlayerName(UnitName("party" .. index)) == normalizedTarget then
                return "party" .. index, index
            end
        end
    end

    return nil, nil
end

local function SetMasterLootTo(playerName, unitToken, fallbackIndex)
    if not SetLootMethod then
        return
    end

    local name = string.gsub(playerName or "", "%-.+$", "")
    if name ~= "" then
        local ok = pcall(SetLootMethod, "master", name)
        if ok then
            return
        end
    end

    if unitToken then
        local ok = pcall(SetLootMethod, "master", unitToken)
        if ok then
            return
        end
    end

    if fallbackIndex ~= nil then
        pcall(SetLootMethod, "master", fallbackIndex)
    end
end

-- The client sends the loot method and threshold together, so the threshold may only be
-- changed after the new loot method has arrived (PARTY_LOOT_METHOD_CHANGED).
local function RequestLootThreshold(lootMethod, threshold)
    SLM.pendingLootThreshold = nil
    if threshold then
        SLM.pendingLootThreshold = {
            lootMethod = lootMethod,
            threshold = threshold,
            expiresAt = GetTime() + LOOT_THRESHOLD_TIMEOUT_SECONDS,
        }
    end
end

local function ApplyPendingLootThreshold()
    local pending = SLM.pendingLootThreshold
    if not pending then
        return
    end
    if GetTime() > pending.expiresAt then
        SLM.pendingLootThreshold = nil
        return
    end
    if GetLootMethod() ~= pending.lootMethod then
        return
    end

    SLM.pendingLootThreshold = nil
    local currentThreshold = GetLootThreshold()
    local settings = GetMasterLootSettings()
    settings.previousLootThreshold = nil
    if currentThreshold ~= pending.threshold then
        if pending.lootMethod == "master" then
            settings.previousLootThreshold = currentThreshold
        end
        SetLootThreshold(pending.threshold)
    end
end

local function UpdateLootThresholdButton()
    if not SLM.lootThresholdButton then
        return
    end

    local settings = GetMasterLootSettings()
    for _, option in ipairs(LOOT_THRESHOLD_OPTIONS) do
        if option.value == settings.lootThreshold then
            SLM.lootThresholdButton:SetText("Threshold: " .. option.short)
        end
    end
    if settings.locked then
        SLM.lootThresholdButton:Disable()
    else
        SLM.lootThresholdButton:Enable()
    end
end

local function IsGroupLeader()
    if IsInRaidGroup() then
        return IsRaidLeader and IsRaidLeader() and true or false
    end
    return IsPartyLeader and IsPartyLeader() and true or false
end

-- While the player already is master looter, a new choice counts at once. The threshold from before
-- master looter stays remembered, so switching back to group loot still restores it.
local function ApplyChosenLootThreshold(threshold)
    local pending = SLM.pendingLootThreshold
    if pending and pending.lootMethod == "master" and GetTime() <= pending.expiresAt then
        if threshold then
            pending.threshold = threshold
        else
            SLM.pendingLootThreshold = nil
        end
        return
    end
    if not IsPlayerMasterLooter() or not IsGroupLeader() then
        return
    end

    local settings = GetMasterLootSettings()
    local currentThreshold = GetLootThreshold()
    local newThreshold = threshold or settings.previousLootThreshold
    if threshold then
        settings.previousLootThreshold = settings.previousLootThreshold or currentThreshold
    else
        settings.previousLootThreshold = nil
    end
    if newThreshold and newThreshold ~= currentThreshold then
        SetLootThreshold(newThreshold)
    end
end

local function ShowLootThresholdMenu(button)
    if not SLM.lootThresholdMenuFrame then
        SLM.lootThresholdMenuFrame = CreateFrame("Frame", "SkyvasLootmasterLootThresholdMenu", UIParent, "UIDropDownMenuTemplate")
    end

    local settings = GetMasterLootSettings()
    local menu = {
        { text = "Loot Threshold (PM)", isTitle = true, notCheckable = true },
    }
    for _, option in ipairs(LOOT_THRESHOLD_OPTIONS) do
        table.insert(menu, {
            text = option.label,
            checked = option.value == settings.lootThreshold,
            func = function()
                settings.lootThreshold = option.value
                ApplyChosenLootThreshold(option.value)
                SaveSession()
                UpdateLootThresholdButton()
            end,
        })
    end

    EasyMenu(menu, SLM.lootThresholdMenuFrame, button, 0, 0, "MENU")
end

local function GetGroupPlayers()
    local players = {}

    if GetNumRaidMembers and GetNumRaidMembers() > 0 then
        for index = 1, GetNumRaidMembers() do
            local name, _, _, _, _, classFile = GetRaidRosterInfo(index)
            if TrimText(name) ~= "" then
                table.insert(players, { name = name, classFile = classFile })
            end
        end
    else
        local units = { "player" }
        for index = 1, (GetNumPartyMembers and GetNumPartyMembers() or 0) do
            table.insert(units, "party" .. index)
        end
        for _, unit in ipairs(units) do
            local name = UnitName(unit)
            if TrimText(name) ~= "" then
                local _, classFile = UnitClass(unit)
                table.insert(players, { name = name, classFile = classFile })
            end
        end
    end

    table.sort(players, function(a, b)
        return a.name < b.name
    end)
    return players
end

local function ShowPlayerMenu(button, input)
    if not button.menuFrame then
        button.menuFrame = CreateFrame("Frame", button:GetName() .. "Menu", UIParent, "UIDropDownMenuTemplate")
    end

    local menu = {
        { text = "Select a player", isTitle = true, notCheckable = true },
    }
    for _, player in ipairs(GetGroupPlayers()) do
        table.insert(menu, {
            text = ColorizeName(player.name, player.classFile),
            checked = NormalizePlayerName(player.name) == NormalizePlayerName(input:GetText()),
            func = function()
                if GetMasterLootSettings().locked then
                    return
                end
                input:ClearFocus()
                input:SetText(player.name)
                SaveMasterLootSettings()
            end,
        })
    end

    -- Opens beside the field and moves up as far as a full raid needs to stay on the screen.
    local menuHeight = table.getn(menu) * 16 + 30
    local lift = math.max(0, menuHeight - (button:GetTop() or menuHeight))
    EasyMenu(menu, button.menuFrame, button, button:GetWidth() + 4, button:GetHeight() + lift, "MENU")
end

local function CreatePlayerMenuButton(input)
    local button = CreateFrame("Button", input:GetName() .. "PlayerButton", input)
    button:SetWidth(20)
    button:SetHeight(20)
    button:SetPoint("RIGHT", input, "RIGHT", 0, 0)
    Style.SkinButton(button)
    Style.AddArrow(button, false)
    button:SetScript("OnClick", function(self)
        ShowPlayerMenu(self, input)
    end)
    -- Keeps long names from running under the button.
    input:SetTextInsets(0, 22, 0, 0)
    input.playerButton = button
end

local function UpdatePlayerMenuButton(input, locked)
    if not input.playerButton then
        return
    end

    if locked then
        input.playerButton:Disable()
        input.playerButton:SetAlpha(0.4)
    else
        input.playerButton:Enable()
        input.playerButton:SetAlpha(1)
    end
end

local function ToggleMasterLootFromTitle()
    local settings = GetMasterLootSettings()
    if IsPlayerMasterLooter() then
        RequestLootThreshold("group", settings.previousLootThreshold)
        if SetLootMethod then
            SetLootMethod("group")
        end
    else
        RequestLootThreshold("master", settings.lootThreshold)
        SetMasterLootTo(UnitName("player"), "player", 0)
    end

    UpdateTitleIconButtonLayers()
    UpdateMasterLootIcon()
end

local function ToggleHeroicDifficultyFromTitle()
    UpdateTitleIconButtonLayers()
    UpdateHeroicIcon()

    if IsInRaidGroup() and GetRaidDifficulty and SetRaidDifficulty then
        local ok, raidDifficulty, raidDifficultyMode = pcall(GetRaidDifficulty)
        raidDifficulty = ok and tonumber(raidDifficulty) or nil
        raidDifficultyMode = ok and tonumber(raidDifficultyMode) or nil
        local targetDifficulty = nil

        if raidDifficultyMode == 1 then
            targetDifficulty = 3
        elseif raidDifficultyMode == 2 then
            targetDifficulty = 4
        elseif raidDifficultyMode == 3 then
            targetDifficulty = 1
        elseif raidDifficultyMode == 4 then
            targetDifficulty = 2
        end

        if targetDifficulty then
            pcall(SetRaidDifficulty, targetDifficulty)
            UpdateHeroicIcon()
            ScheduleHeroicIconUpdate()
            return
        end
    end

    if GetDungeonDifficulty and SetDungeonDifficulty then
        local ok, dungeonDifficulty = pcall(GetDungeonDifficulty)
        dungeonDifficulty = ok and tonumber(dungeonDifficulty) or nil
        if dungeonDifficulty == 2 then
            pcall(SetDungeonDifficulty, 1)
        else
            pcall(SetDungeonDifficulty, 2)
        end
    end

    UpdateHeroicIcon()
    ScheduleHeroicIconUpdate()
end

local function ConfirmMasterLootForPlayerRequest(playerName)
    StaticPopupDialogs.SKYVAS_LOOTMASTER_PM_PLAYER_REQUEST = {
        text = (playerName or "A player") .. " wants to become master looter.",
        button1 = "Yes",
        button2 = "No",
        OnAccept = function()
            local unitToken, fallbackIndex = FindLootMethodUnit(playerName)
            SetMasterLootTo(playerName, unitToken, fallbackIndex)
        end,
        timeout = 0,
        whileDead = 1,
        hideOnEscape = 1,
        preferredIndex = 3,
    }
    StaticPopup_Show("SKYVAS_LOOTMASTER_PM_PLAYER_REQUEST")
end

-- The setting may hold several keywords separated by commas. The command is already trimmed and lower case.
local function IsAutoInviteKeyword(command, keywords)
    if command == "" then
        return false
    end

    for keyword in string.gmatch(keywords or "", "[^,]+") do
        if string.lower(TrimText(keyword)) == command then
            return true
        end
    end
    return false
end

local function ConfirmLeadRequest(playerName)
    local unitToken = FindLootMethodUnit(playerName)
    if not unitToken or unitToken == "player" or not IsGroupLeader() then
        return
    end

    StaticPopupDialogs.SKYVAS_LOOTMASTER_LEAD_REQUEST = {
        text = playerName .. " wants to become group leader.",
        button1 = "Yes",
        button2 = "No",
        OnAccept = function()
            -- The group may have changed while the question was open, so look the player up again.
            local currentUnit = FindLootMethodUnit(playerName)
            if currentUnit and IsGroupLeader() and PromoteToLeader then
                PromoteToLeader(currentUnit)
            end
        end,
        timeout = 0,
        whileDead = 1,
        hideOnEscape = 1,
        preferredIndex = 3,
    }
    StaticPopup_Show("SKYVAS_LOOTMASTER_LEAD_REQUEST")
end

local function HandleAssistantWhisper(message, sender)
    if not sender then
        return
    end

    local command = string.lower(TrimText(message or ""))
    local playerName = string.gsub(sender, "%-.+$", "")
    local settings = GetMasterLootSettings()

    if IsAutoInviteKeyword(command, settings.autoInviteKeyword) then
        if InviteUnit then
            InviteUnit(playerName)
        elseif InviteByName then
            InviteByName(playerName)
        end
        return
    end

    -- All commands change the group, which only works as its leader. Auto invite above is not affected.
    if string.sub(command, 1, 1) ~= "!" or not IsGroupLeader() then
        return
    end

    if command == "!pm me" then
        ConfirmMasterLootForPlayerRequest(playerName)
        return
    end

    if command == "!pm" then
        SetMasterLootTo(UnitName("player"), "player", 0)
        return
    end

    if command == "!lead" then
        ConfirmLeadRequest(playerName)
        return
    end

    if command == "!group" then
        ConfirmGroupLootRequest(playerName)
        return
    end

    if not IsAssistantWhisperEnabled() then
        return
    end

    if command == "!assi" then
        if PromoteToAssistant then
            PromoteToAssistant(playerName)
        end
    elseif command == "!keinassi" then
        if DemoteAssistant then
            DemoteAssistant(playerName)
        end
    end
end

local function EnsureRollBuckets(item)
    item.rolls = item.rolls or {
        FR = {},
        Main = {},
        Sec = {},
        Third = {},
    }
    item.rolls.FR = item.rolls.FR or {}
    item.rolls.Main = item.rolls.Main or {}
    item.rolls.Sec = item.rolls.Sec or {}
    item.rolls.Third = item.rolls.Third or {}
    item.rolls.UlduarMount = item.rolls.UlduarMount or {}
    item.rollCountByPlayer = item.rollCountByPlayer or {}
end

local function FindRollById(item, rollId)
    if not item or not rollId then
        return nil
    end

    EnsureRollBuckets(item)

    for _, group in ipairs(GROUP_ORDER) do
        for _, rollInfo in ipairs(item.rolls[group.key]) do
            if rollInfo.rollId == rollId then
                return rollInfo, group
            end
        end
    end

    return nil
end

local function GetWinner(item)
    if not item then
        return nil
    end

    EnsureRollBuckets(item)

    local selectedRoll, selectedGroup = FindRollById(item, item.selectedRollId)
    if selectedRoll then
        return selectedRoll, selectedGroup, true
    end

    for _, group in ipairs(GROUP_ORDER) do
        local rolls = item.rolls[group.key]
        table.sort(rolls, SortRolls)
        if rolls[1] then
            return rolls[1], group
        end
    end

    return nil
end

local function RememberWinner(item, winnerRoll)
    if not item or not winnerRoll or not winnerRoll.name then
        return
    end

    local playerKey = GetPlayerKey(winnerRoll.name)
    for _, wins in pairs(SLM.recentWins) do
        for index = table.getn(wins), 1, -1 do
            if wins[index].sessionItem == item then
                table.remove(wins, index)
            end
        end
    end

    SLM.recentWins[playerKey] = SLM.recentWins[playerKey] or {}
    table.insert(SLM.recentWins[playerKey], {
        playerName = winnerRoll.name,
        itemLink = item.link,
        itemId = ExtractItemId(item.link),
        sessionItem = item,
        wonAt = time(),
    })
    SaveSession()
end

local function RememberCurrentWinner(item)
    local winnerRoll = GetWinner(item)
    if winnerRoll then
        RememberWinner(item, winnerRoll)
    end
end

local function ForgetWinnerForItem(item)
    if not item then
        return
    end

    for playerKey, wins in pairs(SLM.recentWins or {}) do
        for index = table.getn(wins), 1, -1 do
            if wins[index].sessionItem == item then
                table.remove(wins, index)
            end
        end

        if table.getn(wins) == 0 then
            SLM.recentWins[playerKey] = nil
        end
    end

    if SLM.pendingTradeItems then
        for index = table.getn(SLM.pendingTradeItems), 1, -1 do
            if SLM.pendingTradeItems[index].sessionItem == item then
                table.remove(SLM.pendingTradeItems, index)
            end
        end
    end
end

local function RemoveRollFromItem(item, rollInfo)
    if not item or not rollInfo or not rollInfo.rollId then
        return
    end

    EnsureRollBuckets(item)

    for _, group in ipairs(GROUP_ORDER) do
        local rolls = item.rolls[group.key]
        for index = table.getn(rolls), 1, -1 do
            if rolls[index].rollId == rollInfo.rollId then
                table.remove(rolls, index)
                if item.selectedRollId == rollInfo.rollId then
                    item.selectedRollId = nil
                    item.statusText = nil
                end
                ForgetWinnerForItem(item)
                RememberCurrentWinner(item)
                SaveSession()
                UpdateDialog()
                return
            end
        end
    end
end

local function GetItemIndex(item)
    if not item then
        return nil
    end

    for index, sessionItem in ipairs(SLM.items or {}) do
        if sessionItem == item then
            return index
        end
    end

    return nil
end

local function CopyRollInfo(rollInfo)
    local copy = {}
    for key, value in pairs(rollInfo or {}) do
        copy[key] = value
    end
    return copy
end

local function MoveRollToItemIndex(sourceItem, rollInfo, targetIndex)
    local targetItem = SLM.items and SLM.items[targetIndex]
    if not sourceItem or not targetItem or sourceItem == targetItem or not rollInfo or not rollInfo.rollId then
        return
    end

    EnsureRollBuckets(sourceItem)
    EnsureRollBuckets(targetItem)

    local movedRoll
    local sourceRollId = rollInfo.rollId

    for _, group in ipairs(GROUP_ORDER) do
        local rolls = sourceItem.rolls[group.key]
        for index = table.getn(rolls), 1, -1 do
            if rolls[index].rollId == sourceRollId then
                movedRoll = CopyRollInfo(rolls[index])
                movedRoll.groupKey = movedRoll.groupKey or group.key
                table.remove(rolls, index)
                break
            end
        end
        if movedRoll then
            break
        end
    end

    if not movedRoll then
        return
    end

    if sourceItem.selectedRollId == sourceRollId then
        sourceItem.selectedRollId = nil
        sourceItem.statusText = nil
    end

    movedRoll.rollId = targetItem.nextRollId or 1
    targetItem.nextRollId = movedRoll.rollId + 1
    movedRoll.rollCount = (targetItem.rollCountByPlayer[movedRoll.name] or 0) + 1
    targetItem.rollCountByPlayer[movedRoll.name] = movedRoll.rollCount

    local groupKey = movedRoll.groupKey or "Main"
    targetItem.rolls[groupKey] = targetItem.rolls[groupKey] or {}
    table.insert(targetItem.rolls[groupKey], movedRoll)

    ForgetWinnerForItem(sourceItem)
    ForgetWinnerForItem(targetItem)
    RememberCurrentWinner(sourceItem)
    RememberCurrentWinner(targetItem)
    SaveSession()
    UpdateDialog()
end

local function FindFirstBagItem(itemId, usedSlots)
    if not itemId then
        return nil
    end

    usedSlots = usedSlots or {}
    for bag = 0, 4 do
        for slot = 1, GetContainerNumSlots(bag) do
            local slotKey = bag .. ":" .. slot
            local itemLink = GetContainerItemLink(bag, slot)
            if not usedSlots[slotKey] and ExtractItemId(itemLink) == itemId then
                return bag, slot, itemLink
            end
        end
    end

    return nil
end

local function PutItemIntoTrade(itemId, usedSlots, tradeSlot)
    local bag, slot = FindFirstBagItem(itemId, usedSlots)
    if not bag then
        return nil
    end

    PickupContainerItem(bag, slot)
    ClickTradeButton(tradeSlot)
    usedSlots[bag .. ":" .. slot] = true
    return true
end

local function GetTradeTargetName()
    if TradeFrameRecipientNameText and TradeFrameRecipientNameText:GetText() then
        return TradeFrameRecipientNameText:GetText()
    end

    return UnitName("NPC")
end

local function HandleTradeShow()
    local playerName = GetTradeTargetName()
    local playerKey = GetPlayerKey(playerName)
    local wins = SLM.recentWins[playerKey]

    if not wins or table.getn(wins) == 0 then
        return
    end

    local now = time()
    for index = table.getn(wins), 1, -1 do
        if not wins[index].itemId or now - (wins[index].wonAt or 0) > WIN_TRADE_WINDOW_SECONDS then
            table.remove(wins, index)
        end
    end

    if table.getn(wins) == 0 then
        SLM.recentWins[playerKey] = nil
        SaveSession()
        return
    end

    local usedSlots = {}
    local pendingTradeItems = {}
    local tradeSlot = 1
    for _, winInfo in ipairs(wins) do
        if table.getn(pendingTradeItems) >= 6 then
            break
        end

        if FindFirstBagItem(winInfo.itemId, usedSlots) and PutItemIntoTrade(winInfo.itemId, usedSlots, tradeSlot) then
            table.insert(pendingTradeItems, winInfo)
            tradeSlot = tradeSlot + 1
        end
    end

    if table.getn(pendingTradeItems) == 0 then
        return
    end

    SLM.pendingTradeItems = pendingTradeItems
    SLM.pendingTradePlayerName = playerName
    SaveSession()
end

local function HandleTradeSuccess()
    if not SLM.pendingTradeItems or table.getn(SLM.pendingTradeItems) == 0 then
        return
    end

    for _, winInfo in ipairs(SLM.pendingTradeItems) do
        if winInfo.sessionItem then
            winInfo.sessionItem.traded = true
            winInfo.sessionItem.tradedTo = SLM.pendingTradePlayerName
            winInfo.sessionItem.tradedAt = GetTimestamp()
        end
    end

    local playerKey = GetPlayerKey(SLM.pendingTradePlayerName)
    local wins = SLM.recentWins[playerKey]
    if wins then
        for _, tradedWin in ipairs(SLM.pendingTradeItems) do
            for index = table.getn(wins), 1, -1 do
                if wins[index] == tradedWin then
                    table.remove(wins, index)
                    break
                end
            end
        end

        if table.getn(wins) == 0 then
            SLM.recentWins[playerKey] = nil
        end
    end
    SLM.pendingTradeItems = {}
    SLM.pendingTradePlayerName = nil
    SaveSession()
    if SLM.frame and SLM.frame:IsShown() then
        UpdateDialog()
    end
end

local function ClearRows()
    for _, row in ipairs(SLM.rows) do
        row:Hide()
    end
end

local function GetRow(index)
    if SLM.rows[index] then
        return SLM.rows[index]
    end

    local row = CreateFrame("Button", nil, SLM.content)
    row:SetWidth(150)
    row:SetHeight(18)
    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.text:SetAllPoints(row)
    row.text:SetJustifyH("LEFT")
    row.text:SetTextColor(1, 1, 1)
    SLM.rows[index] = row
    return row
end

local function GetSmallHeaderFont()
    if SmallHeaderFont then
        return SmallHeaderFont
    end

    SmallHeaderFont = CreateFont("SkyvasLootmasterSmallHeaderFont")
    SmallHeaderFont:SetFontObject(GameFontNormalSmall)
    local fontPath = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
    SmallHeaderFont:SetFont(fontPath, 10, "")
    return SmallHeaderFont
end

local function AddRow(index, text, red, green, blue, fontObject)
    local row = GetRow(index)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", SLM.content, "TOPLEFT", 8, -((index - 1) * 18) - 8)
    row:RegisterForClicks("LeftButtonUp")
    row:SetScript("OnClick", nil)
    row:SetScript("OnEnter", nil)
    row:SetScript("OnLeave", nil)
    row.text:SetFontObject(fontObject or GameFontNormal)
    row.text:SetText(text)
    row.text:SetTextColor(red or 1, green or 1, blue or 1)
    row:Show()
end

local function GetRollTimestampText(rollInfo)
    return rollInfo.timestamp or "--:--:--"
end

local function GetRollDelayColorCode(rollInfo)
    local elapsedSeconds = tonumber(rollInfo.elapsedSeconds)
    if not elapsedSeconds then
        return "|cffffffff"
    end

    if elapsedSeconds >= 180 then
        return "|cffff2020"
    elseif elapsedSeconds >= 120 then
        return "|cffff8c00"
    elseif elapsedSeconds >= 60 then
        return "|cffffff00"
    end

    return "|cffffffff"
end

local function GetUniqueRollPlayerCount(rolls)
    local seenPlayers = {}
    local playerCount = 0

    for _, rollInfo in ipairs(rolls or {}) do
        local playerKey = NormalizePlayerName(rollInfo.name)
        if playerKey ~= "" and not seenPlayers[playerKey] then
            seenPlayers[playerKey] = true
            playerCount = playerCount + 1
        end
    end

    return playerCount
end

local function MarkRollAsWinner(item, rollInfo)
    if not item or not rollInfo or not rollInfo.rollId then
        return
    end

    item.selectedRollId = rollInfo.rollId
    item.statusText = rollInfo.name .. " with " .. rollInfo.roll
    RememberWinner(item, rollInfo)
    SaveSession()
    UpdateDialog()
end

local function ShowRollContextMenu(row, item, rollInfo)
    if not SLM.rollContextMenuFrame then
        SLM.rollContextMenuFrame = CreateFrame("Frame", "SkyvasLootmasterRollContextMenu", UIParent, "UIDropDownMenuTemplate")
    end

    local rollText = (rollInfo.roll or "?") .. " - " .. (rollInfo.name or "?")
    local itemIndex = GetItemIndex(item)
    local itemCount = table.getn(SLM.items or {})
    local previousItemIndex = itemIndex and itemIndex - 1 or nil
    local nextItemIndex = itemIndex and itemIndex + 1 or nil
    local canMovePrevious = previousItemIndex and previousItemIndex >= 1
    local canMoveNext = nextItemIndex and nextItemIndex <= itemCount
    local menu = {
        {
            text = rollText,
            isTitle = true,
            notCheckable = true,
        },
        {
            text = "Mark as winner",
            notCheckable = true,
            func = function()
                MarkRollAsWinner(item, rollInfo)
            end,
        },
        {
            text = "Move to previous item",
            notCheckable = true,
            disabled = not canMovePrevious,
            func = function()
                MoveRollToItemIndex(item, rollInfo, previousItemIndex)
            end,
        },
        {
            text = "Move to next item",
            notCheckable = true,
            disabled = not canMoveNext,
            func = function()
                MoveRollToItemIndex(item, rollInfo, nextItemIndex)
            end,
        },
        {
            text = "Remove roll",
            notCheckable = true,
            func = function()
                RemoveRollFromItem(item, rollInfo)
            end,
        },
        {
            text = "Cancel",
            notCheckable = true,
        },
    }

    EasyMenu(menu, SLM.rollContextMenuFrame, row, 0, 0, "MENU")
end

local function AddRollRow(index, item, rollInfo)
    local rollCount = rollInfo.rollCount or 1
    local countText = ""
    local selectedText = "  "
    local delayColor = GetRollDelayColorCode(rollInfo)

    if rollCount > 1 then
        countText = " (" .. rollCount .. ")"
    end

    if item.selectedRollId == rollInfo.rollId then
        selectedText = "|cff00ff00> |r"
    end

    AddRow(index, selectedText .. delayColor .. rollInfo.roll .. countText .. " - |r" .. ColorizeName(rollInfo.name, rollInfo.classFile), 1, 1, 1)

    local row = GetRow(index)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", function(self, button)
        if button == "RightButton" then
            ShowRollContextMenu(self, item, rollInfo)
            return
        end

        local now = GetTime()
        if not row.lastClickTime or now - row.lastClickTime > 0.35 then
            row.lastClickTime = now
            return
        end

        row.lastClickTime = nil
        MarkRollAsWinner(item, rollInfo)
    end)
    row:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Roll time: " .. GetRollTimestampText(rollInfo), 1, 1, 1)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
end

local function RemoveWishlistItem(index)
    local wishlist = GetWishlist()
    if index and wishlist[index] then
        table.remove(wishlist, index)
        SaveSession()
    end
end

function SLM.RemoveWishlistItemById(itemId)
    for index, wishlistEntry in ipairs(GetWishlist()) do
        if ExtractItemId(wishlistEntry) == itemId then
            RemoveWishlistItem(index)
            break
        end
    end
    UpdateWishlistView()
end

function SLM.ShowWishlistContextMenu(row, itemText)
    if not SLM.wishlistContextMenuFrame then
        SLM.wishlistContextMenuFrame = CreateFrame("Frame", "SkyvasLootmasterWishlistContextMenu", UIParent, "UIDropDownMenuTemplate")
    end

    EasyMenu({
        { text = itemText, isTitle = true, notCheckable = true },
        {
            text = "Remove",
            notCheckable = true,
            func = function()
                -- The list may have changed while the menu was open, so the entry is looked up again.
                for index, wishlistEntry in ipairs(GetWishlist()) do
                    if wishlistEntry == itemText then
                        RemoveWishlistItem(index)
                        break
                    end
                end
                UpdateWishlistView()
            end,
        },
        { text = "Cancel", notCheckable = true },
    }, SLM.wishlistContextMenuFrame, row, 0, 0, "MENU")
end

local function ClearWishlistRows()
    for _, row in ipairs(SLM.wishlistRows) do
        row:Hide()
    end
end

local function GetWishlistRow(index)
    if SLM.wishlistRows[index] then
        return SLM.wishlistRows[index]
    end

    local row = CreateFrame("Button", nil, SLM.wishlistContent)
    row:SetWidth(150)
    row:SetHeight(18)
    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.text:SetAllPoints(row)
    row.text:SetJustifyH("LEFT")
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    SLM.wishlistRows[index] = row
    return row
end

function UpdateWishlistView()
    if SLM.RefreshLootBrowser then
        SLM.RefreshLootBrowser()
    end

    if not SLM.wishlistFrame then
        return
    end

    ClearWishlistRows()

    local wishlist = GetWishlist()
    local rowIndex = 1

    if table.getn(wishlist) == 0 then
        local row = GetWishlistRow(rowIndex)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", SLM.wishlistContent, "TOPLEFT", 8, -8)
        row:SetScript("OnClick", nil)
        row:SetScript("OnEnter", nil)
        row:SetScript("OnLeave", nil)
        row.text:SetText("No items")
        row.text:SetTextColor(0.65, 0.65, 0.65)
        row:Show()
        rowIndex = rowIndex + 1
    else
        for wishlistIndex, itemText in ipairs(wishlist) do
            local row = GetWishlistRow(rowIndex)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", SLM.wishlistContent, "TOPLEFT", 8, -((rowIndex - 1) * 18) - 8)
            row.text:SetText(itemText)
            row.text:SetTextColor(1, 1, 1)
            row:SetScript("OnEnter", function(self)
                if string.find(itemText, "|Hitem:") then
                    SLM.ShowItemTooltip(self, itemText)
                end
            end)
            row:SetScript("OnLeave", function()
                GameTooltip:Hide()
            end)
            row:SetScript("OnClick", function(self, button)
                if button == "RightButton" then
                    SLM.ShowWishlistContextMenu(self, itemText)
                    return
                end

                local now = GetTime()
                if not self.lastClickTime or now - self.lastClickTime > 0.35 then
                    self.lastClickTime = now
                    return
                end

                self.lastClickTime = nil
                RemoveWishlistItem(wishlistIndex)
                UpdateWishlistView()
            end)
            row:Show()
            rowIndex = rowIndex + 1
        end
    end

    SLM.wishlistContent:SetHeight(math.max(50, (rowIndex - 1) * 18 + 8))
    SLM.wishlistScroll:SetVerticalScroll(0)
end

-- Dropped loot per corpse or chest. Stored newest first. The pages run from old to new like
-- the items in the loot view. Kept in the saved variables, separate from the rolls.
local History = {
    minQuality = 4,
    -- Link colors of epic, legendary and artifact items, for entries that other players share.
    sharedColors = { a335ee = true, ff8000 = true, e6cc80 = true },
    trashMinLevel = 80,
    -- Emblems count as epic, but everybody gets them anyway.
    ignoredItemIds = {
        [29434] = true, -- Badge of Justice
        [40752] = true, -- Emblem of Heroism
        [40753] = true, -- Emblem of Valor
        [45624] = true, -- Emblem of Conquest
        [47241] = true, -- Emblem of Triumph
        [49426] = true, -- Emblem of Frost
    },
    maxEntries = 200,
    reopenSeconds = 2 * 60 * 60,
    mergeSecondsOutsideRaid = 10 * 60,
    openSpellSeconds = 15,
    sendInterval = 0.1,
    sendQueue = {},
    -- Slow enough for the server's spam protection, which mutes players who post too fast.
    printInterval = 0.3,
    printQueue = {},
    hint = "A player in your group with this addon has to loot the boss. Only epic or better items are listed.",
    rowHeight = 18,
    rows = {},
    current = nil,
}

function History.GetEntries()
    SkyvasLootmasterDB.lootHistory = SkyvasLootmasterDB.lootHistory or {}
    return SkyvasLootmasterDB.lootHistory
end

-- Chests are no units, so their name is only known from the "Opening" cast right before.
function History.RememberOpenedObject(unit, spellName, targetName)
    if unit ~= "player" or not targetName or targetName == "" or not GetSpellInfo then
        return
    end

    if not History.openSpellNames then
        History.openSpellNames = {}
        for _, spellId in ipairs({ 3365, 6247, 6477, 6478, 21651, 22810 }) do
            local name = GetSpellInfo(spellId)
            if name then
                History.openSpellNames[name] = true
            end
        end
    end

    if History.openSpellNames[spellName] then
        History.openedObject = { name = targetName, expiresAt = GetTime() + History.openSpellSeconds }
    end
end

function History.GetLootSource()
    local openedObject = History.openedObject
    History.openedObject = nil
    if openedObject and GetTime() <= openedObject.expiresAt then
        return openedObject.name, "object:" .. openedObject.name
    end

    for _, unit in ipairs({ "target", "mouseover" }) do
        if UnitExists(unit) and UnitIsDead(unit) and not UnitIsPlayer(unit) then
            return UnitName(unit), UnitGUID(unit), unit
        end
    end

    return "Unknown", "unknown"
end

-- Identifies an item with its random suffix. Links differ between players in other parts, such as the level.
function History.GetItemKey(link)
    local itemId, suffixId = string.match(link or "", "item:(%d+):[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:(%-?%d+)")
    if itemId then
        return itemId .. ":" .. suffixId
    end
    return tostring(ExtractItemId(link) or link)
end

function History.CountItems(items)
    local counts = {}
    for _, item in ipairs(items) do
        local itemKey = History.GetItemKey(item.link)
        counts[itemKey] = (counts[itemKey] or 0) + item.count
    end
    return counts
end

function History.ContainsItems(items, searchedItems)
    local counts = History.CountItems(items)
    for itemKey, count in pairs(History.CountItems(searchedItems)) do
        if count > (counts[itemKey] or 0) then
            return false
        end
    end
    return true
end

-- The mob id is the GUID of the corpse. It returns with the next raid id, and 10 and 25 player raids share it,
-- so the raid size and the character belong to it and it only counts for a limited time.
function History.FindEntry(key, items)
    local characterKey = GetCharacterKey()
    local isRaidKey = tonumber(string.match(key, "@(%d+)$")) > 5
    local mergeSeconds = isRaidKey and History.reopenSeconds or History.mergeSecondsOutsideRaid
    local sourceType = string.match(key, "^%a+")

    for _, entry in ipairs(History.GetEntries()) do
        local age = time() - entry.time
        if age > mergeSeconds then
            return nil
        end
        if entry.character == characterKey and entry.key then
            local entryType = string.match(entry.key, "^%a+")
            if entry.key == key and sourceType ~= "unknown" then
                return entry
            end
            -- Chests have no id and their name depends on the client language, so compare what was in them.
            local hasNoId = sourceType == "unknown" or entryType == "unknown" or (sourceType == "object" and entryType == "object")
            if hasNoId and History.ContainsItems(entry.items, items) then
                return entry
            end
        end
    end
    return nil
end

-- Adds what is missing to the entry of this mob, or creates the entry. Returns the items that were new.
function History.AddItems(name, key, items, sharedBy)
    local entries = History.GetEntries()
    local entry = History.FindEntry(key, items)
    local isNewEntry = not entry
    if isNewEntry then
        entry = { name = name, key = key, time = time(), items = {}, character = GetCharacterKey(), sharedBy = sharedBy }
    end

    local newItems = {}
    for _, item in ipairs(items) do
        local itemKey = History.GetItemKey(item.link)
        local knownItem = nil
        for _, entryItem in ipairs(entry.items) do
            if History.GetItemKey(entryItem.link) == itemKey then
                knownItem = entryItem
                break
            end
        end
        if not knownItem then
            table.insert(entry.items, { link = item.link, count = item.count })
            table.insert(newItems, item)
        elseif item.count > knownItem.count then
            knownItem.count = item.count
            table.insert(newItems, item)
        end
    end
    if table.getn(newItems) == 0 then
        return newItems
    end

    if isNewEntry then
        table.insert(entries, 1, entry)
        while table.getn(entries) > History.maxEntries do
            table.remove(entries)
        end
        -- Like in the loot view, new loot becomes the current page.
        History.current = nil
    end
    if SLM.currentView == "history" and SLM.frame and SLM.frame:IsShown() then
        History.Update()
    end
    return newItems
end

function History.GetGroupChannel()
    if IsInInstance then
        local _, instanceType = IsInInstance()
        if instanceType == "pvp" or instanceType == "arena" then
            return nil
        end
    end
    if IsInRaidGroup() then
        return "RAID"
    elseif GetNumPartyMembers and GetNumPartyMembers() > 0 then
        return "PARTY"
    end
    return nil
end

-- One message per item, because a message only holds about 250 characters. Sent one after the other.
function History.ShareItems(name, key, items)
    if not GetMasterLootSettings().shareHistoryEnabled or not History.GetGroupChannel() or string.find(key, "^unknown") then
        return
    end

    for _, item in ipairs(items) do
        local message = table.concat({ "LOOT", key, name, item.count, item.link }, "~")
        if string.len(ADDON_MESSAGE_PREFIX) + string.len(message) < 250 then
            table.insert(History.sendQueue, message)
        end
    end
    if table.getn(History.sendQueue) == 0 then
        return
    end

    History.sendFrame = History.sendFrame or CreateFrame("Frame")
    History.sendFrame.elapsed = History.sendInterval
    History.sendFrame:SetScript("OnUpdate", function(self, elapsed)
        self.elapsed = self.elapsed + elapsed
        if self.elapsed < History.sendInterval then
            return
        end
        self.elapsed = 0

        local message = table.remove(History.sendQueue, 1)
        local channel = History.GetGroupChannel()
        if message and channel then
            SendAddonMessage(ADDON_MESSAGE_PREFIX, message, channel)
        end
        if table.getn(History.sendQueue) == 0 then
            self:SetScript("OnUpdate", nil)
        end
    end)
end

-- Anybody in the group can send such messages, so only store what looks exactly like an entry.
function History.HandleSharedLoot(prefix, message, channel, sender)
    if prefix ~= ADDON_MESSAGE_PREFIX or (channel ~= "RAID" and channel ~= "PARTY") or IsOwnMessage(sender) then
        return
    end

    local key, name, count, link = string.match(message or "", "^LOOT~([^~|]+)~([^~|]+)~(%d+)~([^~]+)$")
    count = tonumber(count)
    if not key or not (string.find(key, "^0x%x+@%d+$") or string.find(key, "^object:.+@%d+$")) then
        return
    end
    if count < 1 or count > 1000 or not string.find(link, "^|c%x%x%x%x%x%x%x%x|Hitem:%d[%d:%-]*|h%[[^%]|]+%]|h|r$") then
        return
    end

    if not History.sharedColors[string.lower(string.sub(link, 5, 10))] or History.ignoredItemIds[ExtractItemId(link)] then
        return
    end

    History.AddItems(name, key, { { link = link, count = count } }, GetShortPlayerName(sender))
end

-- Only calls it trash when that is certain. Raid bosses show a skull instead of a level. Bosses of older raids
-- partly do not, and those of dungeons never do, so everything there is kept, just like chests.
function History.IsRaidTrash(unit)
    if SkyvasLootmasterDB.historyDebug or not unit or not IsInInstance then
        return false
    end

    local _, instanceType = IsInInstance()
    return instanceType == "raid"
        and UnitClassification(unit) ~= "worldboss"
        and (UnitLevel(unit) or -1) >= History.trashMinLevel
end

-- Switches the trash filter off, in case it ever hides a boss.
function History.ToggleDebug()
    SkyvasLootmasterDB.historyDebug = not SkyvasLootmasterDB.historyDebug
    if SkyvasLootmasterDB.historyDebug then
        PrintVersionMessage("History debug is ON. Epic loot from trash is listed as well.")
    else
        PrintVersionMessage("History debug is OFF. Epic loot from raid trash is skipped.")
    end
end

function History.RecordLoot()
    local sourceName, sourceKey, sourceUnit = History.GetLootSource()
    if (IsFishingLoot and IsFishingLoot()) or History.IsRaidTrash(sourceUnit) then
        return
    end

    local items = {}
    local itemByKey = {}
    for slot = 1, GetNumLootItems() do
        local link = GetLootSlotLink(slot)
        if link then
            local _, _, count, quality = GetLootSlotInfo(slot)
            if (quality or 0) >= History.minQuality and not History.ignoredItemIds[ExtractItemId(link)] then
                local itemKey = History.GetItemKey(link)
                count = math.max(1, tonumber(count) or 1)
                if itemByKey[itemKey] then
                    itemByKey[itemKey].count = itemByKey[itemKey].count + count
                else
                    itemByKey[itemKey] = { link = link, count = count }
                    table.insert(items, itemByKey[itemKey])
                end
            end
        end
    end
    if table.getn(items) == 0 then
        return
    end

    local maxPlayers = 0
    if IsInInstance and IsInInstance() and GetInstanceInfo then
        maxPlayers = tonumber((select(5, GetInstanceInfo()))) or 0
    end
    sourceName = sourceName or "Unknown"
    local key = (sourceKey or "unknown") .. "@" .. maxPlayers
    History.ShareItems(sourceName, key, History.AddItems(sourceName, key, items))
end

function History.GetRow(index)
    if History.rows[index] then
        return History.rows[index]
    end

    local row = CreateFrame("Button", nil, SLM.historyContent)
    row:SetWidth(156)
    row:SetHeight(History.rowHeight)
    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.text:SetAllPoints(row)
    row.text:SetJustifyH("LEFT")
    row:SetScript("OnEnter", function(self)
        if self.link then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetHyperlink(self.link)
            GameTooltip:Show()
        end
    end)
    row:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    row:SetScript("OnClick", function(self)
        if self.link and HandleModifiedItemClick then
            HandleModifiedItemClick(self.link)
        end
    end)
    row:SetPoint("TOPLEFT", SLM.historyContent, "TOPLEFT", 4, -(index - 1) * History.rowHeight - 4)
    History.rows[index] = row
    return row
end

-- The arrows do the paging. The scroll bar only appears when one corpse holds more items than fit.
function History.ShowScrollBar(isNeeded)
    local scrollBarName = SLM.historyScroll:GetName() .. "ScrollBar"
    for _, suffix in ipairs({ "", "ScrollUpButton", "ScrollDownButton" }) do
        local part = _G[scrollBarName .. suffix]
        if isNeeded then
            part:Show()
        else
            part:Hide()
        end
    end
end

function History.Update()
    if not SLM.historyFrame then
        return
    end

    local entries = History.GetEntries()
    local count = table.getn(entries)
    local page = math.min(History.current or count, count)
    local entry = entries[count - page + 1]
    local items = entry and entry.items or {}

    SLM.historyPageText:SetText(page .. " / " .. count)
    SLM.historySourceButton.entry = entry
    if entry then
        SLM.historySourceText:SetText(entry.name .. " - " .. date("%H:%M", entry.time))
        SLM.historySourceText:SetTextColor(1, 0.82, 0)
    else
        SLM.historySourceText:SetText("No loot yet")
        SLM.historySourceText:SetTextColor(0.65, 0.65, 0.65)
    end
    SLM.historyHintText:SetText(entry and "" or History.hint)

    for index, item in ipairs(items) do
        local row = History.GetRow(index)
        row.link = item.link
        row.text:SetText(item.link .. (item.count > 1 and " x" .. item.count or ""))
        row.text:SetTextColor(1, 1, 1)
        row:Show()
    end
    for index = table.getn(items) + 1, table.getn(History.rows) do
        History.rows[index]:Hide()
    end

    local contentHeight = table.getn(items) * History.rowHeight + 8
    SLM.historyContent:SetHeight(math.max(50, contentHeight))
    History.ShowScrollBar(contentHeight > SLM.frame:GetHeight() - 80 - 66)
    SLM.historyScroll:SetVerticalScroll(0)
end

function History.ShowPage(page)
    local count = table.getn(History.GetEntries())
    if page < 1 then
        page = count
    elseif page > count then
        page = 1
    end
    History.current = page
    History.Update()
end

function History.GetPage()
    return History.current or table.getn(History.GetEntries())
end

-- Posts the current page in the group chat, one line for the boss and one per item.
function History.PrintPage()
    if table.getn(History.printQueue) > 0 then
        return
    end

    local entry = SLM.historySourceButton.entry
    if not entry then
        return
    end
    if not History.GetGroupChannel() then
        PrintVersionMessage("Printing the history is only possible in a raid or party.")
        return
    end

    table.insert(History.printQueue, entry.name)
    for _, item in ipairs(entry.items) do
        table.insert(History.printQueue, item.link .. (item.count > 1 and " x" .. item.count or ""))
    end

    History.printFrame = History.printFrame or CreateFrame("Frame")
    History.printFrame.elapsed = History.printInterval
    History.printFrame:SetScript("OnUpdate", function(self, elapsed)
        self.elapsed = self.elapsed + elapsed
        if self.elapsed < History.printInterval then
            return
        end
        self.elapsed = 0

        local line = table.remove(History.printQueue, 1)
        local channel = History.GetGroupChannel()
        if line and channel then
            SendChatMessage(line, channel)
        end
        if table.getn(History.printQueue) == 0 then
            self:SetScript("OnUpdate", nil)
        end
    end)
end

function History.ConfirmReset()
    StaticPopupDialogs.SKYVAS_LOOTMASTER_RESET_HISTORY = {
        text = "Really reset the loot history?",
        button1 = "Yes",
        button2 = "No",
        OnAccept = function()
            SkyvasLootmasterDB.lootHistory = {}
            History.current = nil
            History.Update()
        end,
        timeout = 0,
        whileDead = 1,
        hideOnEscape = 1,
        preferredIndex = 3,
    }
    StaticPopup_Show("SKYVAS_LOOTMASTER_RESET_HISTORY")
end

function History.CreateView(frame)
    local historyFrame = CreateFrame("Frame", "SkyvasLootmasterHistoryView", frame)
    historyFrame:SetAllPoints(frame)
    historyFrame:Hide()

    local title = historyFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOP", historyFrame, "TOP", 0, -42)
    title:SetText("History")

    local scroll = CreateFrame("ScrollFrame", "SkyvasLootmasterHistoryScrollFrame", historyFrame, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", historyFrame, "TOPLEFT", 18, -80)
    scroll:SetPoint("BOTTOMRIGHT", historyFrame, "BOTTOMRIGHT", -42, 66)

    -- Tells the scroll template to keep the bar hidden while everything fits.
    scroll.scrollBarHideable = 1

    local content = CreateFrame("Frame", "SkyvasLootmasterHistoryContent", scroll)
    content:SetWidth(166)
    content:SetHeight(50)
    scroll:SetScrollChild(content)
    Style.SkinScrollBar(scroll)

    local pageText = historyFrame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    pageText:SetPoint("TOPRIGHT", historyFrame, "TOPRIGHT", -20, -42)
    pageText:SetWidth(60)
    pageText:SetHeight(14)
    pageText:SetJustifyH("RIGHT")

    local sourceButton = CreateFrame("Button", "SkyvasLootmasterHistorySourceButton", historyFrame)
    sourceButton:SetPoint("TOP", historyFrame, "TOP", 0, -60)
    sourceButton:SetWidth(190)
    sourceButton:SetHeight(18)
    sourceButton:SetScript("OnEnter", function(self)
        if self.entry then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(self.entry.name, 1, 1, 1)
            GameTooltip:AddLine(date("%d.%m.%Y %H:%M", self.entry.time), 1, 1, 1)
            if self.entry.sharedBy then
                GameTooltip:AddLine("Shared by " .. self.entry.sharedBy, 1, 1, 1)
            end
            GameTooltip:AddLine(History.hint, 0.65, 0.65, 0.65, 1)
            GameTooltip:Show()
        end
    end)
    sourceButton:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    local sourceText = sourceButton:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    sourceText:SetAllPoints(sourceButton)
    sourceText:SetJustifyH("CENTER")

    local hintText = historyFrame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hintText:SetPoint("TOP", historyFrame, "TOP", 0, -90)
    hintText:SetWidth(170)
    hintText:SetJustifyH("CENTER")

    -- Same order and meaning as in the loot view: left is older, right is newer.
    local firstButton = CreateButton(historyFrame, "SkyvasLootmasterHistoryFirstButton", "<<", 30)
    firstButton:SetPoint("BOTTOMLEFT", historyFrame, "BOTTOMLEFT", 18, 34)
    firstButton:SetScript("OnClick", function()
        History.ShowPage(1)
    end)

    local previousButton = CreateButton(historyFrame, "SkyvasLootmasterHistoryPreviousButton", "<", 24)
    previousButton:SetPoint("LEFT", firstButton, "RIGHT", 2, 0)
    previousButton:SetScript("OnClick", function()
        History.ShowPage(History.GetPage() - 1)
    end)

    local printButton = CreateButton(historyFrame, "SkyvasLootmasterHistoryPrintButton", "Print", 74)
    printButton:SetPoint("LEFT", previousButton, "RIGHT", 2, 0)
    printButton:SetScript("OnClick", History.PrintPage)
    Style.SetBorderColor(printButton.box, Style.accent)
    Style.AddTooltip(printButton, "Print", "Posts this page in the raid or party chat, one line per item.")

    local resetButton = CreateButton(historyFrame, "SkyvasLootmasterHistoryResetButton", "Reset", 74)
    resetButton:SetPoint("TOP", printButton, "BOTTOM", 0, 0)
    resetButton:SetScript("OnClick", History.ConfirmReset)

    local nextButton = CreateButton(historyFrame, "SkyvasLootmasterHistoryNextButton", ">", 24)
    nextButton:SetPoint("LEFT", printButton, "RIGHT", 2, 0)
    nextButton:SetScript("OnClick", function()
        History.ShowPage(History.GetPage() + 1)
    end)

    local latestButton = CreateButton(historyFrame, "SkyvasLootmasterHistoryLatestButton", ">>", 30)
    latestButton:SetPoint("LEFT", nextButton, "RIGHT", 2, 0)
    latestButton:SetScript("OnClick", function()
        History.ShowPage(table.getn(History.GetEntries()))
    end)

    SLM.historyPageText = pageText
    SLM.historySourceButton = sourceButton
    SLM.historySourceText = sourceText
    SLM.historyHintText = hintText
    SLM.historyFrame = historyFrame
    SLM.historyScroll = scroll
    SLM.historyContent = content
end

-- The active tab has no line towards the window, so both look like one surface.
local function UpdateViewTabs()
    for _, tab in ipairs(SLM.viewTabs or {}) do
        local isActive = tab.view == SLM.currentView
        Style.SetColor(tab:GetNormalTexture(), isActive and Style.window or Style.inactiveTab)
        Style.SetColor(tab.box.right, isActive and Style.accent or Style.border)
        tab.box.left:SetAlpha(isActive and 0 or 1)
        if isActive then
            tab.label:SetVertexColor(1, 0.82, 0)
        else
            tab.label:SetVertexColor(0.65, 0.65, 0.68)
        end
    end
end

local function ShowView(view)
    SLM.currentView = view
    for name, viewFrame in pairs({
        loot = SLM.lootFrame,
        wishlist = SLM.wishlistFrame,
        history = SLM.historyFrame,
        settings = SLM.settingsFrame,
    }) do
        if name == view then
            viewFrame:Show()
        else
            viewFrame:Hide()
        end
    end
    UpdateViewTabs()
    UpdateDialog()
end

function UpdateMasterLootSettingsView()
    if not SLM.settingsFrame then
        return
    end

    UpdateMasterLootIcon()
    UpdateHeroicIcon()

    local settings = GetMasterLootSettings()
    SLM.masterLootEnabledButton:SetChecked(settings.enabled and true or false)
    SLM.masterLootLockButton:SetChecked(settings.locked and true or false)
    SLM.assistantWhisperButton:SetChecked(settings.assistantWhisperEnabled and true or false)
    SLM.itemStatsButton:SetChecked(settings.itemStatsEnabled and true or false)
    SLM.shareHistoryButton:SetChecked(settings.shareHistoryEnabled and true or false)
    SLM.masterLootTargetInput:SetText(settings.lootTarget or "")
    SLM.masterLootShardInput:SetText(settings.shardTarget or "")
    SLM.autoInviteInput:SetText(settings.autoInviteKeyword or "")
    UpdateMasterLootShardCounterText()
    UpdateLootThresholdButton()
    UpdatePlayerMenuButton(SLM.masterLootTargetInput, settings.locked)
    UpdatePlayerMenuButton(SLM.masterLootShardInput, settings.locked)
    if settings.locked then
        SLM.masterLootTargetInput:ClearFocus()
        SLM.masterLootShardInput:ClearFocus()
        SLM.autoInviteInput:ClearFocus()
        SLM.masterLootTargetInput:EnableMouse(false)
        SLM.masterLootShardInput:EnableMouse(false)
        SLM.autoInviteInput:EnableMouse(false)
        SLM.masterLootTargetInput:SetTextColor(0.55, 0.55, 0.55)
        SLM.masterLootShardInput:SetTextColor(0.55, 0.55, 0.55)
        SLM.autoInviteInput:SetTextColor(0.55, 0.55, 0.55)
    else
        SLM.masterLootTargetInput:EnableMouse(true)
        SLM.masterLootShardInput:EnableMouse(true)
        SLM.autoInviteInput:EnableMouse(true)
        SLM.masterLootTargetInput:SetTextColor(1, 1, 1)
        SLM.masterLootShardInput:SetTextColor(1, 1, 1)
        SLM.autoInviteInput:SetTextColor(1, 1, 1)
    end
end

function UpdateDialog()
    if not SLM.frame then
        return
    end

    UpdateTitleIconButtonLayers()
    UpdateMasterLootIcon()
    UpdateHeroicIcon()

    if SLM.currentView == "wishlist" then
        UpdateWishlistView()
        return
    elseif SLM.currentView == "history" then
        History.Update()
        return
    elseif SLM.currentView == "settings" then
        UpdateMasterLootSettingsView()
        return
    end

    ClearRows()

    local item = GetCurrentItem()
    if not item then
        SLM.itemButton.link = nil
        SLM.timestampText:SetText("--:--:--")
        SLM.pageText:SetText("0 / 0")
        SLM.itemText:SetText("No item")
        SLM.statusText:SetText("")
        SLM.content:SetHeight(50)
        return
    end

    EnsureRollBuckets(item)

    SLM.itemButton.link = item.link
    local tradeMarker = ""
    if item.traded then
        tradeMarker = " TRD"
    end
    SLM.timestampText:SetText((item.timestamp or "--:--:--") .. tradeMarker)
    SLM.itemText:SetText(item.link)
    SLM.pageText:SetText(SLM.currentIndex .. " / " .. table.getn(SLM.items))

    local rowIndex = 1
    local winnerRoll, winnerGroup, isManualWinner = GetWinner(item)
    if item.statusText then
        SLM.statusText:SetText(item.statusText)
    elseif winnerRoll and winnerGroup and not isManualWinner then
        SLM.statusText:SetText(ColorizeName(winnerRoll.name, winnerRoll.classFile) .. " with " .. winnerRoll.roll)
    else
        SLM.statusText:SetText("")
    end

    if false and winnerRoll and winnerGroup then
        local winnerPrefix = "Current winner: "
        if isManualWinner then
            winnerPrefix = "Selected winner: "
        end
        AddRow(rowIndex, winnerPrefix .. winnerRoll.roll .. " - " .. ColorizeName(winnerRoll.name, winnerRoll.classFile) .. " (" .. winnerGroup.label .. ")", 0.2, 1, 0.2)
        rowIndex = rowIndex + 1
        AddRow(rowIndex, " ", 1, 1, 1)
        rowIndex = rowIndex + 1
    end

    for _, group in ipairs(GROUP_ORDER) do
        local rolls = item.rolls[group.key]
        table.sort(rolls, SortRolls)

        if group.key ~= "Main" and table.getn(rolls) == 0 then
            -- Only show optional categories once someone rolled for them.
        else
        local playerCount = GetUniqueRollPlayerCount(rolls)
        AddRow(rowIndex, group.label .. " (" .. group.range .. ") - " .. playerCount .. (playerCount == 1 and " player" or " players"), 1, 0.82, 0, GetSmallHeaderFont())
        rowIndex = rowIndex + 1

        if table.getn(rolls) == 0 then
            AddRow(rowIndex, "  No rolls", 0.65, 0.65, 0.65)
            rowIndex = rowIndex + 1
        else
            for _, rollInfo in ipairs(rolls) do
                AddRollRow(rowIndex, item, rollInfo)
                rowIndex = rowIndex + 1
            end
        end

        end
    end

    SLM.content:SetHeight(math.max(50, (rowIndex - 1) * 18 + 8))
    SLM.scroll:SetVerticalScroll(0)
end

function CreateButton(parent, name, text, width)
    local button = CreateFrame("Button", name, parent)
    button:SetWidth(width)
    button:SetHeight(24)
    -- One unit of space above and below, so that stacked button rows do not touch.
    Style.SkinButton(button, 0, 0, 1, 1)

    local label = button:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    label:SetPoint("CENTER", button, "CENTER", 0, 0)
    button:SetFontString(label)
    button:SetNormalFontObject(GameFontHighlight)
    button:SetHighlightFontObject(GameFontNormal)
    button:SetDisabledFontObject(GameFontDisable)
    button:SetPushedTextOffset(1, -1)
    button:SetText(text)
    return button
end

local function CreateViewTab(parent, index, view, textureName)
    local tab = CreateFrame("Button", "SkyvasLootmasterViewTab" .. index, parent)
    tab:SetWidth(VIEW_TAB_WIDTH)
    tab:SetHeight(VIEW_TAB_HEIGHT)
    -- Overlaps the window by one unit to cover its border line.
    tab:SetPoint("TOPLEFT", parent, "TOPRIGHT", -1, -37 - (index - 1) * (VIEW_TAB_HEIGHT + 3))
    Style.SkinButton(tab)
    tab.view = view

    -- The 3.3.5 client cannot rotate text, so the labels are white images that get their color here.
    tab.label = tab:CreateTexture(nil, "OVERLAY")
    tab.label:SetTexture("Interface\\AddOns\\" .. (ADDON_FOLDER or "SkyvasLootmaster") .. "\\Textures\\" .. textureName)
    tab.label:SetWidth(16)
    tab.label:SetHeight(64)
    tab.label:SetPoint("CENTER", tab, "CENTER", 0, 0)

    tab:SetScript("OnClick", function()
        ShowView(view)
    end)
    return tab
end

local function CreateDialog()
    if SLM.frame then
        return
    end

    local frame = CreateFrame("Frame", "SkyvasLootmasterFrame", UIParent)
    frame:SetWidth(226)
    frame:SetHeight(324)
    frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    Style.AddBox(frame, Style.window)

    local header = frame:CreateTexture(nil, "BORDER")
    header:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    header:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
    header:SetHeight(32)
    Style.SetColor(header, Style.header)

    local headerLine = frame:CreateTexture(nil, "ARTWORK")
    headerLine:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, 0)
    headerLine:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT", 0, 0)
    headerLine:SetHeight(2)
    Style.SetColor(headerLine, Style.accent)

    frame:SetMovable(true)
    -- Keeps the tabs reachable when the window is moved to the right edge of the screen.
    frame:SetClampedToScreen(true)
    frame:SetClampRectInsets(0, VIEW_TAB_WIDTH, 0, 0)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:SetScript("OnShow", function()
        Style.Refresh()
        UpdateTitleIconButtonLayers()
        UpdateMasterLootIcon()
        UpdateHeroicIcon()
        ScheduleHeroicIconUpdate()
    end)
    frame:Hide()

    local close = CreateButton(frame, "SkyvasLootmasterCloseButton", "×", 20)
    close:SetHeight(22)
    close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -6, -5)
    close:SetScript("OnClick", function()
        frame:Hide()
    end)

    local viewTabs = {
        CreateViewTab(frame, 1, "loot", "Tab-Loot"),
        CreateViewTab(frame, 2, "wishlist", "Tab-Wishlist"),
        CreateViewTab(frame, 3, "history", "Tab-History"),
        CreateViewTab(frame, 4, "settings", "Tab-Settings"),
    }

    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    -- Slightly smaller than the default font, so both title icons fit beside the close button.
    title:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", 11, "")
    title:SetPoint("TOP", frame, "TOP", -4, -11)
    title:SetText("Skyva's Lootmaster")

    local masterLootIcon = frame:CreateTexture(nil, "OVERLAY")
    masterLootIcon:SetWidth(18)
    masterLootIcon:SetHeight(18)
    masterLootIcon:SetTexture("Interface\\GroupFrame\\UI-Group-MasterLooter")
    masterLootIcon:SetPoint("RIGHT", title, "LEFT", -4, 0)
    masterLootIcon:SetAlpha(0.35)

    local masterLootButton = CreateFrame("Button", "SkyvasLootmasterMasterLootButton", frame)
    masterLootButton:SetPoint("CENTER", masterLootIcon, "CENTER", 0, 0)
    masterLootButton:SetWidth(24)
    masterLootButton:SetHeight(24)
    masterLootButton:RegisterForClicks("LeftButtonUp")
    masterLootButton:SetScript("OnClick", function(self, button)
        if button ~= "LeftButton" then
            return
        end

        local now = GetTime()
        if not self.lastClickTime or now - self.lastClickTime > 0.35 then
            self.lastClickTime = now
            return
        end

        self.lastClickTime = nil
        ToggleMasterLootFromTitle()
    end)
    masterLootButton.getTooltip = function()
        return IsPlayerMasterLooter() and "Disable master looter" or "Enable master looter"
    end
    masterLootButton:SetScript("OnEnter", ShowTitleIconTooltip)
    masterLootButton:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    local heroicIcon = frame:CreateTexture(nil, "OVERLAY")
    heroicIcon:SetWidth(24)
    heroicIcon:SetHeight(24)
    heroicIcon:SetTexture("Interface\\LFGFrame\\UI-LFG-ICON-HEROIC")
    heroicIcon:SetPoint("LEFT", title, "RIGHT", 4, -7)
    heroicIcon:SetVertexColor(0.45, 0.45, 0.45)
    heroicIcon:SetAlpha(0.75)

    local heroicButton = CreateFrame("Button", "SkyvasLootmasterHeroicButton", frame)
    heroicButton:SetPoint("CENTER", heroicIcon, "CENTER", 0, 0)
    heroicButton:SetWidth(28)
    heroicButton:SetHeight(28)
    heroicButton:RegisterForClicks("LeftButtonUp")
    heroicButton:SetScript("OnClick", function(self, button)
        if button ~= "LeftButton" then
            return
        end

        local now = GetTime()
        if not self.lastClickTime or now - self.lastClickTime > 0.35 then
            self.lastClickTime = now
            return
        end

        self.lastClickTime = nil
        ToggleHeroicDifficultyFromTitle()
    end)
    heroicButton.getTooltip = function()
        return IsHeroicDifficulty() and "Switch to NHC" or "Switch to HC"
    end
    heroicButton:SetScript("OnEnter", ShowTitleIconTooltip)
    heroicButton:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    local lootFrame = CreateFrame("Frame", "SkyvasLootmasterLootView", frame)
    lootFrame:SetAllPoints(frame)

    local wishlistFrame = CreateFrame("Frame", "SkyvasLootmasterWishlistView", frame)
    wishlistFrame:SetAllPoints(frame)
    wishlistFrame:Hide()

    local wishlistTitle = wishlistFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    wishlistTitle:SetPoint("TOP", wishlistFrame, "TOP", 0, -42)
    wishlistTitle:SetText("Wishlist")

    local settingsFrame = CreateFrame("Frame", "SkyvasLootmasterSettingsView", frame)
    settingsFrame:SetAllPoints(frame)
    settingsFrame:Hide()

    local settingsTitle = settingsFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    settingsTitle:SetPoint("TOP", settingsFrame, "TOP", 0, -42)
    settingsTitle:SetText("Settings")

    local timestampText = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    timestampText:SetPoint("TOPLEFT", frame, "TOPLEFT", 28, -46)
    timestampText:SetWidth(100)
    timestampText:SetHeight(14)
    timestampText:SetJustifyH("LEFT")
    timestampText:SetText("--:--:--")

    local timestampButton = CreateFrame("Button", "SkyvasLootmasterTimestampButton", frame)
    timestampButton:SetPoint("TOPLEFT", timestampText, "TOPLEFT", 0, 0)
    timestampButton:SetWidth(100)
    timestampButton:SetHeight(14)
    timestampButton:SetScript("OnEnter", function(self)
        local item = GetCurrentItem()
        if item and item.traded and item.tradedTo then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText("Traded to: " .. item.tradedTo, 1, 1, 1)
            if item.tradedAt then
                GameTooltip:AddLine("Time: " .. item.tradedAt, 1, 1, 1)
            end
            GameTooltip:Show()
        end
    end)
    timestampButton:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    local pageText = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    pageText:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -28, -46)
    pageText:SetWidth(45)
    pageText:SetHeight(14)
    pageText:SetJustifyH("RIGHT")
    pageText:SetText("0 / 0")

    local itemButton = CreateFrame("Button", "SkyvasLootmasterItemButton", frame)
    itemButton:SetPoint("TOP", frame, "TOP", 0, -60)
    itemButton:SetWidth(165)
    itemButton:SetHeight(22)
    itemButton:SetScript("OnClick", function(self, button)
        if self.link then
            local itemString = string.match(self.link, "|H([^|]+)|h")
            if itemString then
                SetItemRef(itemString, self.link, button)
            end
        end
    end)
    itemButton:SetScript("OnEnter", function(self)
        if self.link then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetHyperlink(self.link)
            GameTooltip:Show()
        end
    end)
    itemButton:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    local itemText = itemButton:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    itemText:SetAllPoints(itemButton)
    itemText:SetHeight(22)
    itemText:SetJustifyH("CENTER")
    itemText:SetText("No item")

    local scroll = CreateFrame("ScrollFrame", "SkyvasLootmasterScrollFrame", frame, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 15, -80)
    scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -42, 82)

    local content = CreateFrame("Frame", "SkyvasLootmasterScrollContent", scroll)
    content:SetWidth(166)
    content:SetHeight(50)
    scroll:SetScrollChild(content)

    local statusText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    statusText:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 18, 62)
    statusText:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -18, 62)
    statusText:SetHeight(18)
    statusText:SetJustifyH("CENTER")
    statusText:SetText("")

    local firstButton = CreateButton(frame, "SkyvasLootmasterFirstButton", "<<", 30)
    firstButton:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 18, 34)
    firstButton:SetScript("OnClick", function()
        if table.getn(SLM.items) == 0 then
            return
        end

        SLM.currentIndex = 1
        SLM.activeItem = GetCurrentItem()
        SaveSession()
        UpdateDialog()
    end)

    local previousButton = CreateButton(frame, "SkyvasLootmasterPreviousButton", "<", 24)
    previousButton:SetPoint("LEFT", firstButton, "RIGHT", 2, 0)
    previousButton:SetScript("OnClick", function()
        if table.getn(SLM.items) == 0 then
            return
        end

        SLM.currentIndex = SLM.currentIndex - 1
        if SLM.currentIndex < 1 then
            SLM.currentIndex = table.getn(SLM.items)
        end
        SLM.activeItem = GetCurrentItem()
        SaveSession()
        UpdateDialog()
    end)

    local announceButton = CreateButton(frame, "SkyvasLootmasterAnnounceButton", "Winner", 74)
    announceButton:SetPoint("LEFT", previousButton, "RIGHT", 2, 0)
    announceButton:SetScript("OnClick", function()
        local item = GetCurrentItem()
        local winnerRoll, winnerGroup, isManualWinner = GetWinner(item)

        if not item then
            SLM.statusText:SetText("No item selected.")
            return
        end

        if not winnerRoll then
            item.statusText = "No valid rolls for " .. item.name .. "."
            SaveSession()
            UpdateDialog()
            return
        end

        local winnerText = "Winner: "
        if isManualWinner then
            winnerText = "Manual winner: "
        end
        item.statusText = winnerRoll.name .. " with " .. winnerRoll.roll
        RememberWinner(item, winnerRoll)
        SendChatMessage("Gewinner: " .. winnerRoll.name .. " mit " .. winnerRoll.roll .. " (" .. (winnerGroup.chatLabel or winnerGroup.label) .. ") gewinnt " .. item.link, "RAID")
        SaveSession()
        UpdateDialog()
    end)

    local nextButton = CreateButton(frame, "SkyvasLootmasterNextButton", ">", 24)
    nextButton:SetPoint("LEFT", announceButton, "RIGHT", 2, 0)
    nextButton:SetScript("OnClick", function()
        if table.getn(SLM.items) == 0 then
            return
        end

        SLM.currentIndex = SLM.currentIndex + 1
        if SLM.currentIndex > table.getn(SLM.items) then
            SLM.currentIndex = 1
        end
        SLM.activeItem = GetCurrentItem()
        SaveSession()
        UpdateDialog()
    end)

    local latestButton = CreateButton(frame, "SkyvasLootmasterLatestButton", ">>", 30)
    latestButton:SetPoint("LEFT", nextButton, "RIGHT", 2, 0)
    latestButton:SetScript("OnClick", function()
        if table.getn(SLM.items) == 0 then
            return
        end

        SLM.currentIndex = table.getn(SLM.items)
        SLM.activeItem = GetCurrentItem()
        SaveSession()
        UpdateDialog()
    end)

    local focusRollButton = CreateButton(frame, "SkyvasLootmasterFocusRollButton", "FR", 36)
    focusRollButton:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 18, 10)
    focusRollButton:SetScript("OnClick", function()
        RandomRoll(101, 200)
    end)

    local mainRollButton = CreateButton(frame, "SkyvasLootmasterMainRollButton", "Main", 52)
    mainRollButton:SetPoint("LEFT", focusRollButton, "RIGHT", 2, 0)
    mainRollButton:SetScript("OnClick", function()
        RandomRoll(1, 100)
    end)

    local secRollButton = CreateButton(frame, "SkyvasLootmasterSecRollButton", "Sec", 44)
    secRollButton:SetPoint("LEFT", mainRollButton, "RIGHT", 2, 0)
    secRollButton:SetScript("OnClick", function()
        RandomRoll(1, 99)
    end)

    local settingsButton = CreateButton(frame, "SkyvasLootmasterSettingsButton", "Reset", 52)
    settingsButton:SetPoint("LEFT", secRollButton, "RIGHT", 2, 0)
    settingsButton:SetScript("OnClick", function()
        ConfirmResetSession()
    end)

    timestampText:SetParent(lootFrame)
    timestampButton:SetParent(lootFrame)
    pageText:SetParent(lootFrame)
    itemButton:SetParent(lootFrame)
    scroll:SetParent(lootFrame)
    statusText:SetParent(lootFrame)
    previousButton:SetParent(lootFrame)
    firstButton:SetParent(lootFrame)
    announceButton:SetParent(lootFrame)
    nextButton:SetParent(lootFrame)
    latestButton:SetParent(lootFrame)
    focusRollButton:SetParent(lootFrame)
    mainRollButton:SetParent(lootFrame)
    secRollButton:SetParent(lootFrame)
    settingsButton:SetParent(lootFrame)

    local wishlistScroll = CreateFrame("ScrollFrame", "SkyvasLootmasterWishlistScrollFrame", wishlistFrame, "UIPanelScrollFrameTemplate")
    wishlistScroll:SetPoint("TOPLEFT", wishlistFrame, "TOPLEFT", 24, -62)
    wishlistScroll:SetPoint("BOTTOMRIGHT", wishlistFrame, "BOTTOMRIGHT", -42, 102)

    local wishlistContent = CreateFrame("Frame", "SkyvasLootmasterWishlistContent", wishlistScroll)
    wishlistContent:SetWidth(150)
    wishlistContent:SetHeight(50)
    wishlistScroll:SetScrollChild(wishlistContent)

    local wishlistResetButton = CreateButton(wishlistFrame, "SkyvasLootmasterWishlistResetButton", "Reset", 72)
    wishlistResetButton:SetPoint("BOTTOMLEFT", wishlistFrame, "BOTTOMLEFT", 38, 56)
    wishlistResetButton:SetScript("OnClick", function()
        ConfirmResetWishlist()
    end)

    local wishlistBrowseButton = CreateButton(wishlistFrame, "SkyvasLootmasterWishlistBrowseButton", "Browse", 72)
    wishlistBrowseButton:SetPoint("LEFT", wishlistResetButton, "RIGHT", 6, 0)
    wishlistBrowseButton:SetScript("OnClick", function()
        SLM.ToggleLootBrowser()
    end)
    Style.SetBorderColor(wishlistBrowseButton.box, Style.accent)
    Style.AddTooltip(wishlistBrowseButton, "Loot Browser", "Browse the loot of all bosses and put items on the wishlist.")

    local wishlistSoundButton = Style.CreateCheckButton(wishlistFrame, "SkyvasLootmasterWishlistSoundButton")
    wishlistSoundButton:SetPoint("BOTTOMLEFT", wishlistFrame, "BOTTOMLEFT", 56, 28)
    wishlistSoundButton:SetScript("OnClick", function()
        SetWishlistSoundEnabled(wishlistSoundButton:GetChecked())
        UpdateWishlistSoundButton()
    end)
    SLM.wishlistSoundButton = wishlistSoundButton
    UpdateWishlistSoundButton()

    local wishlistSoundText = wishlistFrame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    wishlistSoundText:SetPoint("LEFT", wishlistSoundButton, "RIGHT", -2, 0)
    wishlistSoundText:SetText("Sound")

    local wishlistBoeButton = Style.CreateCheckButton(wishlistFrame, "SkyvasLootmasterWishlistBoeButton")
    wishlistBoeButton:SetPoint("LEFT", wishlistSoundText, "RIGHT", 8, 0)
    wishlistBoeButton:SetScript("OnClick", function()
        SetWishlistBoeEnabled(wishlistBoeButton:GetChecked())
        UpdateWishlistBoeButton()
    end)

    local wishlistBoeText = wishlistFrame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    wishlistBoeText:SetPoint("LEFT", wishlistBoeButton, "RIGHT", -2, 0)
    wishlistBoeText:SetText("BOE")

    SLM.wishlistBoeButton = wishlistBoeButton
    UpdateWishlistBoeButton()

    local onlyWishlistPopupButton = Style.CreateCheckButton(wishlistFrame, "SkyvasLootmasterOnlyWishlistPopupButton")
    onlyWishlistPopupButton:SetPoint("BOTTOMLEFT", wishlistFrame, "BOTTOMLEFT", 34, 6)
    onlyWishlistPopupButton:SetScript("OnClick", function()
        SetOnlyWishlistPopupEnabled(onlyWishlistPopupButton:GetChecked())
        UpdateOnlyWishlistPopupButton()
    end)

    local onlyWishlistPopupText = wishlistFrame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    onlyWishlistPopupText:SetPoint("LEFT", onlyWishlistPopupButton, "RIGHT", -2, 0)
    onlyWishlistPopupText:SetText("Only Wishlist Popup")

    SLM.onlyWishlistPopupButton = onlyWishlistPopupButton
    UpdateOnlyWishlistPopupButton()

    local masterLootEnabledButton = Style.CreateCheckButton(settingsFrame, "SkyvasLootmasterMasterLootEnabledButton")
    masterLootEnabledButton:SetPoint("TOPLEFT", settingsFrame, "TOPLEFT", 24, -62)
    masterLootEnabledButton:SetScript("OnClick", function()
        SaveMasterLootSettings()
    end)

    local masterLootEnabledText = settingsFrame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    masterLootEnabledText:SetPoint("LEFT", masterLootEnabledButton, "RIGHT", -2, 0)
    masterLootEnabledText:SetText("Auto Loot")
    Style.AddCheckButtonTooltip(masterLootEnabledButton, masterLootEnabledText,
        "As master looter, gives loot of green quality or better to the players set below when you open a corpse.")

    local masterLootLockButton = Style.CreateCheckButton(settingsFrame, "SkyvasLootmasterMasterLootLockButton")
    masterLootLockButton:SetPoint("LEFT", masterLootEnabledText, "RIGHT", 16, 0)
    masterLootLockButton:SetScript("OnClick", function()
        SaveMasterLootSettings()
        UpdateMasterLootSettingsView()
    end)

    local masterLootLockText = settingsFrame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    masterLootLockText:SetPoint("LEFT", masterLootLockButton, "RIGHT", -2, 0)
    masterLootLockText:SetText("Lock")
    Style.AddCheckButtonTooltip(masterLootLockButton, masterLootLockText,
        "Protects the loot threshold and the text fields below against changes.")

    local assistantWhisperButton = Style.CreateCheckButton(settingsFrame, "SkyvasLootmasterAssistantWhisperButton")
    assistantWhisperButton:SetPoint("TOPLEFT", settingsFrame, "TOPLEFT", 24, -84)
    assistantWhisperButton:SetScript("OnClick", function()
        SaveMasterLootSettings()
    end)

    local assistantWhisperText = settingsFrame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    assistantWhisperText:SetPoint("LEFT", assistantWhisperButton, "RIGHT", -2, 0)
    assistantWhisperText:SetText("Assist via Whisper")
    Style.AddCheckButtonTooltip(assistantWhisperButton, assistantWhisperText,
        "Players can whisper you !assi to get raid assist and !keinassi to give it up.",
        "Requires Lead")

    local itemStatsButton = Style.CreateCheckButton(settingsFrame, "SkyvasLootmasterItemStatsButton")
    itemStatsButton:SetPoint("TOPLEFT", settingsFrame, "TOPLEFT", 24, -106)
    itemStatsButton:SetScript("OnClick", function()
        SaveMasterLootSettings()
    end)

    local itemStatsText = settingsFrame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    itemStatsText:SetPoint("LEFT", itemStatsButton, "RIGHT", -2, 0)
    itemStatsText:SetText("Item with Stats")
    Style.AddCheckButtonTooltip(itemStatsButton, itemStatsText,
        "Adds slot, type and main stats to the raid warning when you post an item with Ctrl + Alt + right-click.")

    local shareHistoryButton = Style.CreateCheckButton(settingsFrame, "SkyvasLootmasterShareHistoryButton")
    shareHistoryButton:SetPoint("TOPLEFT", settingsFrame, "TOPLEFT", 24, -128)
    shareHistoryButton:SetScript("OnClick", function()
        SaveMasterLootSettings()
    end)
    local shareHistoryText = settingsFrame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    shareHistoryText:SetPoint("LEFT", shareHistoryButton, "RIGHT", -2, 0)
    shareHistoryText:SetText("Share History in Raid")
    Style.AddCheckButtonTooltip(shareHistoryButton, shareHistoryText,
        "Sends the loot you open to group members with this addon.",
        History.hint)

    local masterLootTargetLabel = settingsFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    masterLootTargetLabel:SetPoint("TOPLEFT", settingsFrame, "TOPLEFT", 28, -162)
    masterLootTargetLabel:SetText("Loot")
    Style.AddLabelTooltip(settingsFrame, masterLootTargetLabel, "Loot",
        "This player receives all loot except shards and fragments.",
        "Is cleared when you join a new raid.")

    -- Sits in the free space next to the "Loot" label, so the window keeps its size.
    local lootThresholdButton = CreateButton(settingsFrame, "SkyvasLootmasterLootThresholdButton", "Threshold: -", 108)
    lootThresholdButton:SetHeight(18)
    lootThresholdButton:SetPoint("TOPRIGHT", settingsFrame, "TOPLEFT", 194, -159)
    lootThresholdButton:SetNormalFontObject(GameFontHighlightSmall)
    lootThresholdButton:SetHighlightFontObject(GameFontNormalSmall)
    lootThresholdButton:SetDisabledFontObject(GameFontDisableSmall)
    lootThresholdButton:SetScript("OnClick", function(self)
        ShowLootThresholdMenu(self)
    end)
    Style.AddTooltip(lootThresholdButton, "Threshold",
        "Sets this loot threshold at once while you are master looter, otherwise when you enable it with the icon in the title.",
        "Requires Lead")

    local masterLootTargetInput = CreateFrame("EditBox", "SkyvasLootmasterMasterLootTargetInput", settingsFrame, "InputBoxTemplate")
    masterLootTargetInput:SetPoint("TOPLEFT", masterLootTargetLabel, "BOTTOMLEFT", -4, -8)
    masterLootTargetInput:SetWidth(170)
    masterLootTargetInput:SetHeight(20)
    masterLootTargetInput:SetAutoFocus(false)
    masterLootTargetInput:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        SaveMasterLootSettings()
    end)
    masterLootTargetInput:SetScript("OnEditFocusLost", function()
        SaveMasterLootSettings()
    end)
    masterLootTargetInput:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
    end)

    local masterLootShardLabel = settingsFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    masterLootShardLabel:SetPoint("TOPLEFT", masterLootTargetInput, "BOTTOMLEFT", 4, -14)
    masterLootShardLabel:SetText("Shard/Frag (0)")
    Style.AddLabelTooltip(settingsFrame, masterLootShardLabel, "Shard/Frag",
        "This player receives Shadowfrost Shards and Fragments of Val'anyr. The number counts how many were given.",
        "Is cleared when you join a new raid.")

    local masterLootShardInput = CreateFrame("EditBox", "SkyvasLootmasterMasterLootShardInput", settingsFrame, "InputBoxTemplate")
    masterLootShardInput:SetPoint("TOPLEFT", masterLootShardLabel, "BOTTOMLEFT", -4, -8)
    masterLootShardInput:SetWidth(170)
    masterLootShardInput:SetHeight(20)
    masterLootShardInput:SetAutoFocus(false)
    masterLootShardInput:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        SaveMasterLootSettings()
    end)
    masterLootShardInput:SetScript("OnEditFocusLost", function()
        SaveMasterLootSettings()
    end)
    masterLootShardInput:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
    end)

    local autoInviteLabel = settingsFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    autoInviteLabel:SetPoint("TOPLEFT", masterLootShardInput, "BOTTOMLEFT", 4, -14)
    autoInviteLabel:SetText("AutoInv")
    Style.AddLabelTooltip(settingsFrame, autoInviteLabel, "AutoInv",
        "Invites everyone who whispers you one of these words.",
        "Separate several words with commas.")

    local autoInviteInput = CreateFrame("EditBox", "SkyvasLootmasterAutoInviteInput", settingsFrame, "InputBoxTemplate")
    autoInviteInput:SetPoint("TOPLEFT", autoInviteLabel, "BOTTOMLEFT", -4, -8)
    autoInviteInput:SetWidth(170)
    autoInviteInput:SetHeight(20)
    autoInviteInput:SetAutoFocus(false)
    autoInviteInput:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        SaveMasterLootSettings()
    end)
    autoInviteInput:SetScript("OnEditFocusLost", function()
        SaveMasterLootSettings()
    end)
    autoInviteInput:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
    end)

    History.CreateView(frame)
    Style.SetBorderColor(announceButton.box, Style.accent)
    Style.SkinScrollBar(scroll)
    Style.SkinScrollBar(wishlistScroll)
    Style.SkinInput(masterLootTargetInput)
    Style.SkinInput(masterLootShardInput)
    Style.SkinInput(autoInviteInput)
    CreatePlayerMenuButton(masterLootTargetInput)
    CreatePlayerMenuButton(masterLootShardInput)

    SLM.frame = frame
    SLM.viewTabs = viewTabs
    SLM.closeButton = close
    SLM.masterLootIcon = masterLootIcon
    SLM.masterLootButton = masterLootButton
    SLM.heroicIcon = heroicIcon
    SLM.heroicButton = heroicButton
    SLM.lootFrame = lootFrame
    SLM.wishlistFrame = wishlistFrame
    SLM.settingsFrame = settingsFrame
    SLM.timestampText = timestampText
    SLM.timestampButton = timestampButton
    SLM.itemButton = itemButton
    SLM.itemText = itemText
    SLM.pageText = pageText
    SLM.statusText = statusText
    SLM.scroll = scroll
    SLM.content = content
    SLM.wishlistScroll = wishlistScroll
    SLM.wishlistContent = wishlistContent
    SLM.masterLootEnabledButton = masterLootEnabledButton
    SLM.masterLootLockButton = masterLootLockButton
    SLM.assistantWhisperButton = assistantWhisperButton
    SLM.itemStatsButton = itemStatsButton
    SLM.shareHistoryButton = shareHistoryButton
    SLM.masterLootTargetInput = masterLootTargetInput
    SLM.lootThresholdButton = lootThresholdButton
    SLM.masterLootShardLabel = masterLootShardLabel
    SLM.masterLootShardInput = masterLootShardInput
    SLM.autoInviteInput = autoInviteInput
    UpdateTitleIconButtonLayers()
    UpdateViewTabs()
    UpdateMasterLootSettingsView()
end

local function AddItem(itemLink, openDialog)
    RestoreSession()
    CreateDialog()
    if openDialog == nil then
        openDialog = true
    end

    local item = {
        link = itemLink,
        name = ExtractItemName(itemLink),
        timestamp = GetTimestamp(),
        startedAt = time(),
        rolls = {
            UlduarMount = {},
            FR = {},
            Main = {},
            Sec = {},
            Third = {},
        },
        rollCountByPlayer = {},
        nextRollId = 1,
    }

    table.insert(SLM.items, item)
    SLM.activeItem = item
    SLM.currentIndex = table.getn(SLM.items)
    if openDialog then
        SLM.frame:Show()
        UpdateDialog()
    else
        if SLM.frame:IsShown() then
            UpdateDialog()
        end
    end
    SaveSession()
end

local function AddRoll(name, roll, groupKey, maxRoll)
    RestoreSession()
    local item = GetLatestItem()
    if not item then
        return
    end

    EnsureRollBuckets(item)

    if item.traded or time() - (item.startedAt or 0) > ROLL_WINDOW_SECONDS then
        return
    end

    local rollCount = (item.rollCountByPlayer[name] or 0) + 1
    item.rollCountByPlayer[name] = rollCount

    local rollInfo = {
        rollId = item.nextRollId or 1,
        name = name,
        roll = roll,
        groupKey = groupKey,
        maxRoll = maxRoll,
        classFile = FindPlayerClass(name),
        rollCount = rollCount,
        timestamp = GetTimestamp(),
        elapsedSeconds = time() - (item.startedAt or time()),
    }
    item.nextRollId = rollInfo.rollId + 1

    table.insert(item.rolls[groupKey], rollInfo)
    RememberCurrentWinner(item)
    SaveSession()

    if SLM.frame and SLM.frame:IsShown() then
        UpdateDialog()
    end
end

local function AnnounceRollItem(itemLink)
    if not itemLink then
        return
    end

    CreateDialog()
    SLM.frame:Show()
    ShowView("loot")

    local analysisItemLink = GetBaseItemLink(itemLink)
    local boeText = ""
    if IsBindOnEquip(analysisItemLink) then
        boeText = " BOE"
    end
    local statsText = ""
    local equipLocation = GetItemEquipLocationText(analysisItemLink)
    if GetMasterLootSettings().itemStatsEnabled and equipLocation ~= "" and not IsRecipeLikeItem(analysisItemLink) then
        local itemParts = {}
        local armorType = GetItemArmorTypeText(analysisItemLink)
        local weaponType = GetItemWeaponTypeText(analysisItemLink)
        local itemStats = GetItemStatText(analysisItemLink)
        if armorType ~= "" then
            table.insert(itemParts, armorType)
        end
        table.insert(itemParts, equipLocation)
        if weaponType ~= "" then
            table.insert(itemParts, weaponType)
        end
        if itemStats ~= "" then
            table.insert(itemParts, itemStats)
        end
        if table.getn(itemParts) > 0 then
            statsText = " " .. table.concat(itemParts, " ")
        end
    end

    SendChatMessage("Roll " .. itemLink .. boeText .. statsText, "RAID_WARNING")
end

local function HandleItemShortcut(itemLink)
    if SLM.currentView == "wishlist" then
        AddWishlistItemLink(itemLink)
    else
        AnnounceRollItem(itemLink)
    end
end

local function GetChatItemLink(link, text)
    if text and string.find(text, "|Hitem:") then
        return text
    end

    local _, itemLink = GetItemInfo(link)
    if itemLink then
        return itemLink
    end

    local itemId = ExtractItemId(link)
    if itemId then
        local itemName = ExtractItemName(text)
        if not itemName or itemName == "" or itemName == text then
            itemName = "item:" .. itemId
        end
        return "|cffffffff|H" .. link .. "|h[" .. itemName .. "]|h|r"
    end

    return nil
end

local function InstallChatItemShortcut()
    if SLM.chatItemShortcutHooked or type(SetItemRef) ~= "function" then
        return
    end

    local originalSetItemRef = SetItemRef
    SetItemRef = function(link, text, button, chatFrame)
        if button == "RightButton"
            and IsAltKeyDown()
            and IsControlKeyDown()
            and link
            and string.sub(link, 1, 5) == "item:"
        then
            local itemLink = GetChatItemLink(link, text)
            if itemLink then
                AnnounceRollItem(itemLink)
                return
            end
        end

        return originalSetItemRef(link, text, button, chatFrame)
    end

    SLM.chatItemShortcutHooked = true
end

local function IsItemShortcut(mouseButton)
    return mouseButton == "RightButton" and IsAltKeyDown() and IsControlKeyDown()
end

local function GetBagSlotFromButton(button)
    if not button then
        return nil, nil
    end

    local parent = button:GetParent()
    local bag = button.bagID or button.BagID or button.bag or button.Bag
    local slot = button.slotID or button.SlotID or button.slot or button.Slot
    local name = button:GetName()

    if name and (not bag or not slot) then
        local nameBag, nameSlot = string.match(name, "Bag(%d+)Slot(%d+)")
        if not nameBag or not nameSlot then
            nameBag, nameSlot = string.match(name, "Bag(%d+)Item(%d+)")
        end
        bag = bag or tonumber(nameBag)
        slot = slot or tonumber(nameSlot)
    end

    if not slot then
        slot = button:GetID()
    end

    if not bag and parent then
        bag = parent.bagID or parent.BagID or parent.bag or parent.Bag or parent:GetID()
    end

    return tonumber(bag), tonumber(slot)
end

local function HandleItemShortcutButton(button, mouseButton)
    if not IsItemShortcut(mouseButton) then
        return
    end

    local bag, slot = GetBagSlotFromButton(button)
    if bag and slot then
        local itemLink = GetContainerItemLink(bag, slot)
        local now = GetTime()
        if SLM.lastShortcutItemLink == itemLink and SLM.lastShortcutTime and now - SLM.lastShortcutTime < 0.08 then
            return
        end
        SLM.lastShortcutItemLink = itemLink
        SLM.lastShortcutTime = now
        HandleItemShortcut(itemLink)
    end
end

local function HookItemShortcutButton(button)
    if button and not SLM.shortcutHookedButtons[button] then
        button:HookScript("OnMouseUp", function(self, mouseButton)
            HandleItemShortcutButton(self, mouseButton)
        end)
        SLM.shortcutHookedButtons[button] = true
    end
end

local function InstallItemShortcut()
    local maxBagSlots = 24

    -- Blizzard's container buttons are static, so scanning them once is enough.
    if not SLM.blizzardShortcutScanComplete then
        local frameCount = NUM_CONTAINER_FRAMES or 13

        for frameIndex = 1, frameCount do
            for slotIndex = 1, maxBagSlots do
                HookItemShortcutButton(_G["ContainerFrame" .. frameIndex .. "Item" .. slotIndex])
            end
        end

        SLM.blizzardShortcutScanComplete = true
    end

    -- ElvUI creates the individual bag tables lazily. Walking the actual
    -- container avoids hundreds of unnecessary global name lookups.
    local elvContainer = _G["ElvUI_ContainerFrame"]
    if elvContainer and elvContainer.Bags then
        for bag = 0, 4 do
            local elvBag = elvContainer.Bags[bag]
            if elvBag then
                for slot = 1, math.min(GetContainerNumSlots(bag) or 0, maxBagSlots) do
                    HookItemShortcutButton(elvBag[slot])
                end
            end
        end
        return
    end

    -- Compatibility fallback for older ElvUI versions without a public Bags table.
    for bag = 0, 4 do
        for slot = 1, math.min(GetContainerNumSlots(bag) or 0, maxBagSlots) do
            HookItemShortcutButton(_G["ElvUI_ContainerFrameBag" .. bag .. "Slot" .. slot])
            HookItemShortcutButton(_G["ElvUI_ContainerFrameBag" .. bag .. "Item" .. slot])
            HookItemShortcutButton(_G["ElvUI_Bag" .. bag .. "Slot" .. slot])
        end
    end
end

local function RunScheduledItemShortcutInstall(self, elapsed)
    SLM.itemShortcutInstallDelay = (SLM.itemShortcutInstallDelay or 0) - elapsed
    if SLM.itemShortcutInstallDelay <= 0 then
        SLM.itemShortcutInstallDelay = nil
        self:SetScript("OnUpdate", nil)
        InstallItemShortcut()
    end
end

local function ScheduleItemShortcutInstall(delay)
    SLM.itemShortcutInstallDelay = delay or 0.05

    if not SLM.itemShortcutTimerFrame then
        SLM.itemShortcutTimerFrame = CreateFrame("Frame")
    end

    SLM.itemShortcutTimerFrame:SetScript("OnUpdate", RunScheduledItemShortcutInstall)
end

SLM:SetScript("OnEvent", function(_, event, message, sender, addonChannel, addonSender)
    if event == "ADDON_LOADED" then
        if message == ADDON_FOLDER or message == "SkyvasLootmaster" then
            RestoreSession()
            InstallChatItemShortcut()
            RegisterVersionMessagePrefix()
        end
        return
    end

    if event == "PLAYER_LOGIN" then
        SLM.wasInRaidGroup = IsInRaidGroup() and true or false
        if not SLM.wasInRaidGroup and SkyvasLootmasterDB.lastRaidCharacter == GetCharacterKey() then
            SLM.raidRestoreUntil = GetTime() + LOGIN_RAID_RESTORE_SECONDS
        end
        InstallItemShortcut()
        ScheduleItemShortcutInstall(0.5)
        InstallChatItemShortcut()
        RegisterVersionMessagePrefix()
        UpdateHeroicIcon()
        return
    end

    if event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_DIFFICULTY_CHANGED" or event == "ZONE_CHANGED" or event == "ZONE_CHANGED_INDOORS" or event == "ZONE_CHANGED_NEW_AREA" or event == "INSTANCE_DIFFICULTY_CHANGED" then
        if event == "PLAYER_ENTERING_WORLD" then
            ScheduleItemShortcutInstall(0.5)
        end
        UpdateHeroicIcon()
        ScheduleHeroicIconUpdate()
        return
    end

    if event == "BAG_OPEN" then
        ScheduleItemShortcutInstall(0.05)
        return
    end

    if event == "CHAT_MSG_ADDON" then
        HandleVersionAddonMessage(message, sender, addonChannel, addonSender)
        History.HandleSharedLoot(message, sender, addonChannel, addonSender)
        return
    end

    if event == "RAID_ROSTER_UPDATE" then
        HandleRaidRosterUpdate()
        if SLM.masterLootWindowOpen and SLM.masterLootFallbackDialog and SLM.masterLootFallbackDialog:IsShown() then
            RefreshMasterLootFallbackDialog()
        end
        UpdateMasterLootIcon()
        UpdateHeroicIcon()
        return
    end

    if event == "PARTY_LOOT_METHOD_CHANGED" then
        CloseMasterLootSelectionIfNotMasterLooter()
        ApplyPendingLootThreshold()
        UpdateMasterLootIcon()
        UpdateHeroicIcon()
        return
    end

    if event == "PLAYER_LOGOUT" then
        SkyvasLootmasterDB.lastRaidCharacter = SLM.wasInRaidGroup and GetCharacterKey() or nil
        SaveSession()
        return
    end

    if event == "TRADE_SHOW" then
        HandleTradeShow()
        return
    end

    if event == "LOOT_OPENED" then
        SLM.masterLootWindowOpen = true
        ForgetLootAttemptSlots()
        -- A dialog left over from an earlier attempt would show an outdated player list.
        SLM.masterLootSelectionPending = false
        if SLM.masterLootFallbackDialog then
            SLM.masterLootFallbackDialog:Hide()
        end
        History.RecordLoot()
        HandleMasterLootOpened()
        return
    end

    if event == "UNIT_SPELLCAST_SENT" then
        -- Unit, spell, rank and target of the player's own casts.
        History.RememberOpenedObject(message, sender, addonSender)
        return
    end

    if event == "LOOT_SLOT_CLEARED" then
        HandleLootSlotCleared(message)
        return
    end

    if event == "CHAT_MSG_LOOT" then
        HandleLootMessage(message)
        return
    end

    if event == "LOOT_CLOSED" then
        SLM.masterLootWindowOpen = false
        CancelMasterLootAssignments()
        return
    end

    if event == "CHAT_MSG_WHISPER" then
        HandleAssistantWhisper(message, sender)
        return
    end

    if event == "UI_INFO_MESSAGE" and message == ERR_TRADE_COMPLETE then
        HandleTradeSuccess()
        return
    end

    if event == "CHAT_MSG_RAID_WARNING" then
        local itemLink = ExtractSingleItemLink(message)
        if itemLink and not string.match(message, "^Gewinner:") and not string.match(message, "^Keine ") then
            local isWishlistItem = WishlistContainsItem(itemLink)
            local isBoePopupItem = IsWishlistBoeEnabled() and IsEpicNotSoulbound(itemLink)
            local shouldShowPopup = isWishlistItem or isBoePopupItem
            local shouldOpenDialog = not IsOnlyWishlistPopupEnabled() or shouldShowPopup
            if shouldShowPopup then
                ShowWishlistAlert()
                PlayWishlistSound()
            end
            AddItem(itemLink, shouldOpenDialog)
        end
        return
    end

    if event == "CHAT_MSG_SYSTEM" then
        local name, roll, groupKey, maxRoll = ParseSystemRoll(message)
        if name then
            AddRoll(name, roll, groupKey, maxRoll)
        end
    end
end)

SLASH_SKYVASLOOTMASTER1 = "/slm"
SLASH_SKYVASLOOTMASTER2 = "/skyvaloot"
SlashCmdList.SKYVASLOOTMASTER = function(input)
    local command = string.lower(string.match(input or "", "^%s*(.-)%s*$") or "")
    if command == "ver" or command == "version" then
        RequestRaidVersions()
        return
    end
    if command == "debug" then
        History.ToggleDebug()
        return
    end

    RestoreSession()
    CreateDialog()
    SLM.frame:Show()
    UpdateTitleIconButtonLayers()
    UpdateDialog()
end

SLM:RegisterEvent("ADDON_LOADED")
SLM:RegisterEvent("PLAYER_LOGIN")
SLM:RegisterEvent("PLAYER_ENTERING_WORLD")
SLM:RegisterEvent("PLAYER_DIFFICULTY_CHANGED")
SLM:RegisterEvent("ZONE_CHANGED")
SLM:RegisterEvent("ZONE_CHANGED_INDOORS")
SLM:RegisterEvent("ZONE_CHANGED_NEW_AREA")
SLM:RegisterEvent("INSTANCE_DIFFICULTY_CHANGED")
SLM:RegisterEvent("PLAYER_LOGOUT")
SLM:RegisterEvent("RAID_ROSTER_UPDATE")
SLM:RegisterEvent("PARTY_LOOT_METHOD_CHANGED")
SLM:RegisterEvent("BAG_OPEN")
SLM:RegisterEvent("TRADE_SHOW")
SLM:RegisterEvent("LOOT_OPENED")
SLM:RegisterEvent("UNIT_SPELLCAST_SENT")
SLM:RegisterEvent("LOOT_CLOSED")
SLM:RegisterEvent("LOOT_SLOT_CLEARED")
SLM:RegisterEvent("CHAT_MSG_LOOT")
SLM:RegisterEvent("UI_INFO_MESSAGE")
SLM:RegisterEvent("CHAT_MSG_RAID_WARNING")
SLM:RegisterEvent("CHAT_MSG_SYSTEM")
SLM:RegisterEvent("CHAT_MSG_WHISPER")
SLM:RegisterEvent("CHAT_MSG_ADDON")

-- Used by LootBrowser.lua.
SLM.Style = Style
SLM.CreateButton = CreateButton
SLM.GetWishlistSettings = GetWishlistSettings
SLM.AddWishlistItem = AddWishlistItem
SLM.WishlistContainsItem = WishlistContainsItem
SLM.UpdateWishlistView = UpdateWishlistView
