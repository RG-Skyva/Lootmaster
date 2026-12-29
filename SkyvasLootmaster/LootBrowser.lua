-- Window for browsing the loot tables and putting items on the wishlist.
-- The loot data was generated from AtlasLoot Enhanced (see LICENSE-AtlasLoot.txt). The window itself
-- is part of Skyva's Lootmaster and does not need AtlasLoot to be installed.
local SLM = SkyvasLootmasterCore
local Style = SLM.Style

local Browser = {
    rowsPerColumn = 15,
    itemRowHeight = 27,
    itemRowWidth = 256,
    treeRowHeight = 18,
    treeRowWidth = 178,
    doubleClickSeconds = 0.35,
    minSearchLength = 3,
    treeRows = {},
    itemRows = {},
    variantButtons = {},
    -- Path of the open menu, for example "1/3". Opening one menu closes the others.
    openPath = "1",
    variant = 1,
    pageIndex = 1,
    searchIndexes = {},
}

local QUALITY_COLORS = {
    [0] = "ff9d9d9d", "ffffffff", "ff1eff00", "ff0070dd", "ffa335ee", "ffff8000", "ffe6cc80", "ffe6cc80",
}
local UMLAUTS = { ["Ä"] = "ä", ["Ö"] = "ö", ["Ü"] = "ü" }

local function SplitLines(text)
    local lines = {}
    for line in string.gmatch(text, "([^\n]*)\n") do
        table.insert(lines, line)
    end
    return lines
end

-- The data files hold long strings, which are only taken apart when the window is opened for the first time.
function Browser.LoadData()
    if Browser.pages then
        return
    end

    Browser.menus = SkyvasLootmasterLootData.menus
    Browser.leaves = SkyvasLootmasterLootData.leaves
    Browser.pages = SplitLines(SkyvasLootmasterLootData.pages)
    Browser.strings = SplitLines(SkyvasLootmasterLootText.strings)
    Browser.names = {}
    for itemId, name in string.gmatch(SkyvasLootmasterLootText.names, "(%d+)=([^\n]*)\n") do
        Browser.names[tonumber(itemId)] = name
    end
    Browser.parsedPages = {}
    Browser.itemLevelText = SkyvasLootmasterLootData.itemLevels
    SkyvasLootmasterLootData = nil
    SkyvasLootmasterLootText = nil
end

-- Professions, classes and faction icons are placeholders in the data, because the client knows them itself.
local function ResolvePlaceholder(key)
    local spellId = string.match(key, "^(%d+)$")
    if spellId then
        return (GetSpellInfo(tonumber(spellId))) or ""
    end

    local rankSpellId = string.match(key, "^(%d+):r$")
    if rankSpellId then
        return (select(2, GetSpellInfo(tonumber(rankSpellId)))) or ""
    end

    local isHorde = UnitFactionGroup("player") == "Horde"
    if key == "FACTION" then
        return "|TInterface\\PVPFrame\\PVP-Currency-" .. (isHorde and "Horde" or "Alliance") .. ":14:14|t"
    elseif key == "MARK" then
        return "|TInterface\\Icons\\INV_Misc_Token_" .. (isHorde and "Thrallmar" or "HonorHold") .. ":0|t"
    end
    return LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[key] or key
end

function Browser.GetString(index)
    local text = Browser.strings[tonumber(index) or 0] or ""
    if string.find(text, "@", 1, true) then
        text = string.gsub(text, "@([%w:]+)@", ResolvePlaceholder)
    end
    return text
end

-- Page format: title;slot:0:text:subtext:icon;slot:itemId:quality:description:price:dropRate;...
function Browser.GetPage(index)
    if Browser.parsedPages[index] then
        return Browser.parsedPages[index]
    end

    local titleIndex, rest = string.match(Browser.pages[index], "^(%d+);(.*)$")
    local page = { title = Browser.GetString(titleIndex), entries = {} }
    for part in string.gmatch(rest, "[^;]+") do
        local slot, itemId, a, b, c, drop = string.match(part, "^(%d+):(%d+):(%d*):(%d*):([^:]*):?(.*)$")
        local entry = { slot = tonumber(slot) }
        if itemId == "0" then
            entry.text = Browser.GetString(a)
            entry.description = Browser.GetString(b)
            entry.icon = c
        else
            entry.itemId = tonumber(itemId)
            entry.quality = tonumber(a) or 1
            entry.description = Browser.GetString(b)
            entry.price = Browser.GetString(c)
            entry.drop = drop
        end
        table.insert(page.entries, entry)
    end
    Browser.parsedPages[index] = page
    return page
end

-- The WotLK filter has its own menu, which only leads to the matching loot.
function Browser.GetRootMenu()
    return SLM.GetWishlistSettings().browserOnlyLevel80 and "ROOT80" or "ROOT"
end

function Browser.GetVariants(leafIndex)
    local leaf = Browser.leaves[leafIndex]
    local variants = UnitFactionGroup("player") == "Horde" and leaf.H or leaf.A
    local lists = {}
    for variant = 1, 4 do
        local list = {}
        for pageIndex in string.gmatch(variants[variant], "%d+") do
            table.insert(list, tonumber(pageIndex))
        end
        lists[variant] = list
    end
    return lists
end

function Browser.GetVariantLabel(lists, variant)
    if table.getn(lists[3]) > 0 or table.getn(lists[4]) > 0 then
        return ({ "10", "10 HC", "25", "25 HC" })[variant]
    end
    return ({ "Normal", "Heroic" })[variant]
end

-- Items the client has not seen yet have no link of their own, so it is built from the loot data.
function Browser.GetItemLink(entry)
    local name, link, quality = GetItemInfo(entry.itemId)
    if link then
        return link, name, quality
    end

    name = Browser.names[entry.itemId] or ("item:" .. entry.itemId)
    link = "|c" .. (QUALITY_COLORS[entry.quality] or QUALITY_COLORS[1])
        .. "|Hitem:" .. entry.itemId .. ":0:0:0:0:0:0:0:0|h[" .. name .. "]|h|r"
    return link, name, entry.quality
end

-- Hovering an unknown item makes the client ask the server for it. The tooltip is filled once the answer arrives.
local tooltipUpdater = CreateFrame("Frame")
tooltipUpdater:Hide()
tooltipUpdater:SetScript("OnUpdate", function(self, elapsed)
    self.elapsed = self.elapsed + elapsed
    if self.elapsed < 0.25 then
        return
    end

    self.elapsed = 0
    if not self.owner or not self.owner:IsVisible() or not GameTooltip:IsOwned(self.owner) then
        self:Hide()
    elseif GetItemInfo(self.itemId) then
        self:Hide()
        SLM.ShowItemTooltip(self.owner, self.link, self.lines)
        Browser.UpdateItems()
    end
end)

function SLM.ShowItemTooltip(owner, link, lines)
    local itemId = tonumber(string.match(link or "", "item:(%d+)"))
    if not itemId then
        return
    end

    GameTooltip:SetOwner(owner, "ANCHOR_TOP")
    GameTooltip:SetHyperlink(link)
    if GameTooltip:NumLines() == 0 then
        GameTooltip:SetText((string.gsub(link, "|H.-|h%[(.-)%]|h", "%1")))
    end
    for _, line in ipairs(lines or {}) do
        GameTooltip:AddLine(line, 0.65, 0.65, 0.65)
    end
    GameTooltip:Show()

    if not GetItemInfo(itemId) then
        tooltipUpdater.owner = owner
        tooltipUpdater.itemId = itemId
        tooltipUpdater.link = link
        tooltipUpdater.lines = lines
        tooltipUpdater.elapsed = 0
        tooltipUpdater:Show()
    end
end

-- string.lower only knows ASCII letters.
local function ToLower(text)
    text = string.lower(text)
    for upper, lower in pairs(UMLAUTS) do
        text = string.gsub(text, upper, lower)
    end
    return text
end

-- Lists every item of the current menu once, with the first place where it appears.
function Browser.GetSearchIndex()
    local rootMenu = Browser.GetRootMenu()
    if Browser.searchIndexes[rootMenu] then
        return Browser.searchIndexes[rootMenu]
    end

    local searchIndex = {}
    Browser.searchIndexes[rootMenu] = searchIndex
    local knownItems = {}
    local visitedMenus = {}

    local function AddLeaf(leafIndex, label, parentLabel)
        local lists = Browser.GetVariants(leafIndex)
        local variantCount = 0
        for variant = 1, 4 do
            variantCount = variantCount + (table.getn(lists[variant]) > 0 and 1 or 0)
        end
        for variant = 1, 4 do
            for listIndex, pageIndex in ipairs(lists[variant]) do
                for part in string.gmatch(Browser.pages[pageIndex], ";([^;]+)") do
                    local itemId, quality = string.match(part, "^%d+:(%d+):(%d+)")
                    itemId = tonumber(itemId)
                    if itemId and itemId > 0 and not knownItems[itemId] then
                        knownItems[itemId] = true
                        local source = label
                        if variantCount > 1 then
                            source = source .. " (" .. Browser.GetVariantLabel(lists, variant) .. ")"
                        end
                        if parentLabel then
                            source = source .. " - " .. parentLabel
                        end
                        table.insert(searchIndex, {
                            itemId = itemId,
                            quality = tonumber(quality) or 1,
                            description = source,
                            leafIndex = leafIndex,
                            variant = variant,
                            pageIndex = listIndex,
                        })
                    end
                end
            end
        end
    end

    local function AddMenu(menuKey, label)
        if visitedMenus[menuKey] then
            return
        end
        visitedMenus[menuKey] = true
        for _, node in ipairs(Browser.menus[menuKey] or {}) do
            if type(node[2]) == "string" then
                AddMenu(node[2], Browser.GetString(node[1]))
            else
                AddLeaf(node[2], Browser.GetString(node[1]), label)
            end
        end
    end
    AddMenu(rootMenu)
    return searchIndex
end

-- The client only knows the level of items it has seen. The loot data covers all others.
function Browser.GetItemLevel(itemId)
    if not Browser.itemLevels then
        Browser.itemLevels = {}
        for level, itemIds in string.gmatch(Browser.itemLevelText, "(%d+)=([%d,]+)") do
            for id in string.gmatch(itemIds, "%d+") do
                Browser.itemLevels[tonumber(id)] = tonumber(level)
            end
        end
        Browser.itemLevelText = nil
    end
    return select(4, GetItemInfo(itemId)) or Browser.itemLevels[itemId] or 0
end

function Browser.Search(text)
    local searchText = ToLower(string.gsub(string.gsub(text or "", "^%s+", ""), "%s+$", ""))
    if string.len(searchText) < Browser.minSearchLength then
        Browser.hint:SetText("Enter at least " .. Browser.minSearchLength .. " characters.")
        return
    end

    local results = {}
    for _, item in ipairs(Browser.GetSearchIndex()) do
        local name = GetItemInfo(item.itemId) or Browser.names[item.itemId] or ""
        if string.find(ToLower(name), searchText, 1, true) then
            table.insert(results, { item = item, name = name, level = Browser.GetItemLevel(item.itemId) })
        end
    end
    table.sort(results, function(a, b)
        if a.level ~= b.level then
            return a.level > b.level
        elseif a.item.quality ~= b.item.quality then
            return a.item.quality > b.item.quality
        elseif a.name ~= b.name then
            return a.name < b.name
        end
        return a.item.itemId < b.item.itemId
    end)

    Browser.searchText = text
    Browser.leafIndex = nil
    Browser.pageIndex = 1
    Browser.searchPages = {}
    local perPage = Browser.rowsPerColumn * 2
    for index, result in ipairs(results) do
        local pageNumber = math.floor((index - 1) / perPage) + 1
        local page = Browser.searchPages[pageNumber]
        if not page then
            page = { title = "Search: " .. text .. " (" .. table.getn(results) .. ")", entries = {} }
            Browser.searchPages[pageNumber] = page
        end
        result.item.slot = (index - 1) % perPage + 1
        table.insert(page.entries, result.item)
    end
    if table.getn(results) == 0 then
        Browser.searchPages[1] = { title = "Search: " .. text .. " (0)", entries = {} }
    end
    Browser.UpdateTree()
    Browser.UpdateItems()
end

function Browser.SelectLeaf(leafIndex, variant, pageIndex)
    Browser.searchPages = nil
    Browser.leafIndex = leafIndex
    Browser.pageIndex = pageIndex or 1
    Browser.variant = variant or Browser.variant
    Browser.UpdateTree()
    Browser.UpdateItems()
end

-- The chosen difficulty is kept while changing bosses. Bosses without it show the closest one they have.
function Browser.GetShownVariant(lists)
    local fallbacks = ({ { 1, 2, 3, 4 }, { 2, 1, 4, 3 }, { 3, 4, 1, 2 }, { 4, 3, 2, 1 } })[Browser.variant]
    for _, variant in ipairs(fallbacks) do
        if table.getn(lists[variant]) > 0 then
            return variant
        end
    end
    return 1
end

function Browser.IsLeafInMenu(menuKey, leafIndex)
    for _, node in ipairs(Browser.menus[menuKey] or {}) do
        if node[2] == leafIndex or type(node[2]) == "string" and Browser.IsLeafInMenu(node[2], leafIndex) then
            return true
        end
    end
    return false
end

function Browser.SetOnlyLevel80(enabled)
    SLM.GetWishlistSettings().browserOnlyLevel80 = enabled and true or false
    Browser.openPath = "1"
    if Browser.searchPages then
        Browser.Search(Browser.searchText)
        return
    end

    if Browser.leafIndex and not Browser.IsLeafInMenu(Browser.GetRootMenu(), Browser.leafIndex) then
        Browser.leafIndex = nil
    end
    Browser.UpdateTree()
    Browser.UpdateItems()
end

-- Adds the item, or removes it when it is already on the wishlist. Both refresh this window as well.
function Browser.ToggleWishlist(entry)
    local link = Browser.GetItemLink(entry)
    if SLM.WishlistContainsItem(link) then
        SLM.RemoveWishlistItemById(entry.itemId)
    else
        SLM.AddWishlistItem(link)
        SLM.UpdateWishlistView()
    end
end

function Browser.ShowItemMenu(row)
    local entry = row.entry
    if not Browser.menuFrame then
        Browser.menuFrame = CreateFrame("Frame", "SkyvasLootmasterBrowserContextMenu", UIParent, "UIDropDownMenuTemplate")
    end

    local link = Browser.GetItemLink(entry)
    local menu = {
        { text = link, isTitle = true, notCheckable = true },
    }
    table.insert(menu, {
        text = SLM.WishlistContainsItem(link) and "Remove from wishlist" or "Add to wishlist",
        notCheckable = true,
        func = function()
            Browser.ToggleWishlist(entry)
        end,
    })
    if entry.leafIndex then
        table.insert(menu, {
            text = "Show source",
            notCheckable = true,
            func = function()
                Browser.SelectLeaf(entry.leafIndex, entry.variant, entry.pageIndex)
            end,
        })
    end
    table.insert(menu, { text = "Cancel", notCheckable = true })
    EasyMenu(menu, Browser.menuFrame, row, 0, 0, "MENU")
end

function Browser.CreateItemRow(index)
    local row = CreateFrame("Button", nil, Browser.frame)
    local column = index > Browser.rowsPerColumn and 1 or 0
    row:SetWidth(Browser.itemRowWidth)
    row:SetHeight(Browser.itemRowHeight - 1)
    row:SetPoint("TOPLEFT", Browser.frame, "TOPLEFT",
        216 + column * (Browser.itemRowWidth + 6),
        -84 - ((index - 1) % Browser.rowsPerColumn) * Browser.itemRowHeight)
    local highlight = Style.SetStateTexture(row, "Highlight", { 0.85, 0.65, 0.13, 0.15 }, 0, 0, 0, 0)
    highlight:SetBlendMode("ADD")

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetWidth(22)
    row.icon:SetHeight(22)
    row.icon:SetPoint("LEFT", row, "LEFT", 2, 0)
    -- Cuts off the rounded frame that is part of every icon.
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    row.check = row:CreateTexture(nil, "OVERLAY")
    row.check:SetWidth(16)
    row.check:SetHeight(16)
    row.check:SetPoint("BOTTOMRIGHT", row.icon, "BOTTOMRIGHT", 4, -3)
    row.check:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")

    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.name:SetPoint("TOPLEFT", row, "TOPLEFT", 30, -1)
    row.name:SetWidth(Browser.itemRowWidth - 32)
    row.name:SetHeight(13)
    row.name:SetJustifyH("LEFT")

    row.right = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.right:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -4, 1)
    row.right:SetHeight(11)
    row.right:SetJustifyH("RIGHT")

    row.description = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.description:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 30, 1)
    row.description:SetPoint("RIGHT", row.right, "LEFT", -4, 0)
    row.description:SetHeight(11)
    row.description:SetJustifyH("LEFT")

    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", function(self, button)
        local entry = self.entry
        if not entry or not entry.itemId then
            return
        elseif button == "RightButton" then
            Browser.ShowItemMenu(self)
            return
        elseif IsModifiedClick() then
            HandleModifiedItemClick((Browser.GetItemLink(entry)))
            return
        end

        -- Both clicks must hit the same item, the page may have changed in between.
        local now = GetTime()
        if self.lastClickEntry ~= entry or now - self.lastClickTime > Browser.doubleClickSeconds then
            self.lastClickEntry = entry
            self.lastClickTime = now
            return
        end
        self.lastClickEntry = nil
        Browser.ToggleWishlist(entry)
    end)
    row:SetScript("OnEnter", function(self)
        local entry = self.entry
        if not entry or not entry.itemId then
            return
        end

        local lines = {}
        if entry.leafIndex then
            table.insert(lines, entry.description)
        end
        if entry.price and entry.price ~= "" then
            table.insert(lines, "Price: " .. entry.price)
        end
        if entry.drop and entry.drop ~= "" then
            table.insert(lines, "Drop rate: " .. entry.drop)
        end
        SLM.ShowItemTooltip(self, (Browser.GetItemLink(entry)), lines)
    end)
    row:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    return row
end

function Browser.UpdateItemRow(row, entry)
    row.entry = entry
    if not entry then
        row:Hide()
        return
    end

    row.description:SetText(entry.description or "")
    if entry.itemId then
        local link, name, quality = Browser.GetItemLink(entry)
        row.icon:SetTexture(GetItemIcon(entry.itemId) or "Interface\\Icons\\INV_Misc_QuestionMark")
        row.name:SetText("|c" .. (QUALITY_COLORS[quality] or QUALITY_COLORS[1]) .. name .. "|r")
        row.right:SetText(entry.price and entry.price ~= "" and entry.price or entry.drop or "")
        if SLM.WishlistContainsItem(link) then
            row.check:Show()
        else
            row.check:Hide()
        end
        row:EnableMouse(true)
    else
        row.icon:SetTexture(entry.icon ~= "" and "Interface\\Icons\\" .. entry.icon or nil)
        row.name:SetText(entry.text)
        row.name:SetTextColor(1, 0.82, 0)
        row.right:SetText("")
        row.check:Hide()
        row:EnableMouse(false)
    end
    row:Show()
end

function Browser.UpdateItems()
    if not Browser.frame or not Browser.frame:IsShown() then
        return
    end

    local lists, shownVariant, page, pageCount
    if Browser.searchPages then
        pageCount = table.getn(Browser.searchPages)
        page = Browser.searchPages[Browser.pageIndex]
    elseif Browser.leafIndex then
        lists = Browser.GetVariants(Browser.leafIndex)
        shownVariant = Browser.GetShownVariant(lists)
        pageCount = table.getn(lists[shownVariant])
        Browser.pageIndex = math.min(Browser.pageIndex, pageCount)
        page = Browser.GetPage(lists[shownVariant][Browser.pageIndex])
    end

    local entries = {}
    for _, entry in ipairs(page and page.entries or {}) do
        entries[entry.slot] = entry
    end
    for index, row in ipairs(Browser.itemRows) do
        Browser.UpdateItemRow(row, entries[index])
    end

    Browser.title:SetText(page and page.title or "Select a boss or search for an item")
    Browser.hint:SetText(page and table.getn(page.entries) == 0 and "Nothing found."
        or "Double-click: add/remove   Right-click: menu")

    -- Only difficulties that exist are shown, side by side from the right edge.
    -- A lone "Normal" button is left out: such a page often lists both modes under their own headings.
    local offset = -12
    local canSwitch = lists and (table.getn(lists[3]) > 0 or table.getn(lists[4]) > 0
        or table.getn(lists[1]) > 0 and table.getn(lists[2]) > 0)
    for variant = 4, 1, -1 do
        local button = Browser.variantButtons[variant]
        if canSwitch and table.getn(lists[variant]) > 0 then
            button:SetText(Browser.GetVariantLabel(lists, variant))
            button:ClearAllPoints()
            button:SetPoint("TOPRIGHT", Browser.frame, "TOPRIGHT", offset, -42)
            offset = offset - 60
            Style.SetBorderColor(button.box, variant == shownVariant and Style.accent or Style.border)
            button:Show()
        else
            button:Hide()
        end
    end

    if pageCount and pageCount > 1 then
        Browser.pageText:SetText(Browser.pageIndex .. " / " .. pageCount)
        Browser.previousButton:Show()
        Browser.nextButton:Show()
    else
        Browser.pageText:SetText("")
        Browser.previousButton:Hide()
        Browser.nextButton:Hide()
    end
    Browser.pageCount = pageCount or 1
end

function Browser.ChangePage(step)
    Browser.pageIndex = (Browser.pageIndex - 1 + step) % Browser.pageCount + 1
    Browser.UpdateItems()
end

-- Dungeons are sorted by their name in the client's language. Bosses keep the order of the dungeon.
function Browser.GetMenuNodes(menuKey)
    Browser.sortedMenus = Browser.sortedMenus or {}
    if not Browser.sortedMenus[menuKey] then
        local nodes = {}
        for _, node in ipairs(Browser.menus[menuKey] or {}) do
            table.insert(nodes, { label = Browser.GetString(node[1]), target = node[2] })
        end
        if string.find(menuKey, "^C%d$") or menuKey == "C80" or menuKey == "RAIDS3" then
            table.sort(nodes, function(a, b)
                return a.label < b.label
            end)
        end
        Browser.sortedMenus[menuKey] = nodes
    end
    return Browser.sortedMenus[menuKey]
end

function Browser.GetTreeRow(index)
    if Browser.treeRows[index] then
        return Browser.treeRows[index]
    end

    local row = CreateFrame("Button", nil, Browser.treeContent)
    row:SetWidth(Browser.treeRowWidth)
    row:SetHeight(Browser.treeRowHeight)
    row:SetPoint("TOPLEFT", Browser.treeContent, "TOPLEFT", 0, -(index - 1) * Browser.treeRowHeight)
    local highlight = Style.SetStateTexture(row, "Highlight", { 0.85, 0.65, 0.13, 0.15 }, 0, 0, 0, 0)
    highlight:SetBlendMode("ADD")
    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.text:SetHeight(Browser.treeRowHeight)
    row.text:SetJustifyH("LEFT")
    row:SetScript("OnClick", function(self)
        if type(self.target) == "string" then
            Browser.openPath = self.isOpen and (string.match(self.path, "^(.*)/%d+$") or "") or self.path
            Browser.UpdateTree(self.path)
        else
            Browser.selectedPath = self.path
            Browser.SelectLeaf(self.target)
        end
    end)
    -- Long names are cut off in the list.
    row:SetScript("OnEnter", function(self)
        if self.text:GetStringWidth() > self.text:GetWidth() - 2 then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(self.label, 1, 1, 1)
            GameTooltip:Show()
        end
    end)
    row:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    Browser.treeRows[index] = row
    return row
end

function Browser.UpdateTree(clickedPath)
    local rowIndex = 0
    local clickedIndex

    local function AddNodes(menuKey, parentPath, depth)
        for index, node in ipairs(Browser.GetMenuNodes(menuKey)) do
            local path = parentPath == "" and tostring(index) or parentPath .. "/" .. index
            local isMenu = type(node.target) == "string"
            local isOpen = isMenu and string.sub(Browser.openPath .. "/", 1, string.len(path) + 1) == path .. "/"
            rowIndex = rowIndex + 1
            if path == clickedPath then
                clickedIndex = rowIndex
            end

            local row = Browser.GetTreeRow(rowIndex)
            row.path, row.target, row.isOpen, row.label = path, node.target, isOpen, node.label
            row.text:ClearAllPoints()
            row.text:SetPoint("LEFT", row, "LEFT", 4 + depth * 10, 0)
            row.text:SetWidth(Browser.treeRowWidth - 6 - depth * 10)
            row.text:SetText((isMenu and (isOpen and "- " or "+ ") or "") .. node.label)
            if isMenu and depth == 0 or not isMenu and Browser.leafIndex == node.target then
                row.text:SetTextColor(1, 0.82, 0)
            elseif isMenu then
                row.text:SetTextColor(1, 1, 1)
            else
                row.text:SetTextColor(0.75, 0.75, 0.78)
            end
            row:Show()
            if isOpen then
                AddNodes(node.target, path, depth + 1)
            end
        end
    end
    AddNodes(Browser.GetRootMenu(), "", 0)

    for index = rowIndex + 1, table.getn(Browser.treeRows) do
        Browser.treeRows[index]:Hide()
    end

    local contentHeight = math.max(50, rowIndex * Browser.treeRowHeight)
    local viewHeight = Browser.treeViewHeight
    local position = Browser.treeScroll:GetVerticalScroll()
    -- Closing another menu moves the clicked row, so the list follows it.
    if clickedIndex then
        local rowTop = (clickedIndex - 1) * Browser.treeRowHeight
        if rowTop < position or rowTop > position + viewHeight - 4 * Browser.treeRowHeight then
            position = rowTop
        end
    end
    Browser.treeContent:SetHeight(contentHeight)
    Browser.treeScroll:UpdateScrollChildRect()
    Browser.treeScroll:SetVerticalScroll(math.max(0, math.min(position, contentHeight - viewHeight)))
end

function Browser.Create()
    if Browser.frame then
        return
    end

    Browser.LoadData()
    local frame = CreateFrame("Frame", "SkyvasLootmasterBrowserFrame", UIParent)
    frame:Hide()
    frame:SetWidth(746)
    frame:SetHeight(544)
    frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    frame:SetToplevel(true)
    Style.AddBox(frame, Style.window)
    Browser.frame = frame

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
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:SetScript("OnShow", function()
        Style.Refresh()
        Browser.UpdateTree()
        Browser.UpdateItems()
    end)
    -- Lets the Escape key close the window.
    table.insert(UISpecialFrames, "SkyvasLootmasterBrowserFrame")

    local windowTitle = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    windowTitle:SetPoint("LEFT", frame, "TOPLEFT", 14, -16)
    windowTitle:SetText("Skyva's Lootmaster - Loot Browser")

    local credits = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    credits:SetPoint("LEFT", windowTitle, "RIGHT", 8, 0)
    credits:SetText("Data: AtlasLoot Enhanced")

    local close = SLM.CreateButton(frame, "SkyvasLootmasterBrowserCloseButton", "×", 20)
    close:SetHeight(22)
    close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -6, -5)
    close:SetScript("OnClick", function()
        frame:Hide()
    end)

    local searchButton = SLM.CreateButton(frame, "SkyvasLootmasterBrowserSearchButton", "Search", 60)
    searchButton:SetHeight(22)
    searchButton:SetPoint("RIGHT", close, "LEFT", -8, 0)

    local searchInput = CreateFrame("EditBox", "SkyvasLootmasterBrowserSearchInput", frame, "InputBoxTemplate")
    searchInput:SetWidth(170)
    searchInput:SetHeight(20)
    searchInput:SetPoint("RIGHT", searchButton, "LEFT", -4, 0)
    searchInput:SetAutoFocus(false)
    searchInput:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        Browser.Search(self:GetText())
    end)
    searchInput:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
    end)
    Style.SkinInput(searchInput)
    searchButton:SetScript("OnClick", function()
        searchInput:ClearFocus()
        Browser.Search(searchInput:GetText())
    end)

    local treeScroll = CreateFrame("ScrollFrame", "SkyvasLootmasterBrowserScrollFrame", frame, "UIPanelScrollFrameTemplate")
    treeScroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -42)
    treeScroll:SetWidth(Browser.treeRowWidth)
    Browser.treeViewHeight = 544 - 42 - 10
    treeScroll:SetHeight(Browser.treeViewHeight)
    local treeContent = CreateFrame("Frame", "SkyvasLootmasterBrowserContent", treeScroll)
    treeContent:SetWidth(Browser.treeRowWidth)
    treeContent:SetHeight(50)
    treeScroll:SetScrollChild(treeContent)
    Style.SkinScrollBar(treeScroll)
    Browser.treeScroll = treeScroll
    Browser.treeContent = treeContent

    Browser.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    Browser.title:SetPoint("TOPLEFT", frame, "TOPLEFT", 218, -46)
    Browser.title:SetWidth(256)
    Browser.title:SetHeight(16)
    Browser.title:SetJustifyH("LEFT")

    for variant = 1, 4 do
        local button = SLM.CreateButton(frame, "SkyvasLootmasterBrowserVariantButton" .. variant, "", 56)
        button:SetScript("OnClick", function()
            Browser.SelectLeaf(Browser.leafIndex, variant)
        end)
        Browser.variantButtons[variant] = button
    end

    for index = 1, Browser.rowsPerColumn * 2 do
        Browser.itemRows[index] = Browser.CreateItemRow(index)
    end

    Browser.nextButton = SLM.CreateButton(frame, "SkyvasLootmasterBrowserNextButton", ">", 24)
    Browser.nextButton:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -12, 6)
    Browser.nextButton:SetScript("OnClick", function()
        Browser.ChangePage(1)
    end)
    Browser.pageText = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    Browser.pageText:SetPoint("RIGHT", Browser.nextButton, "LEFT", -2, 0)
    Browser.pageText:SetWidth(60)
    Browser.previousButton = SLM.CreateButton(frame, "SkyvasLootmasterBrowserPreviousButton", "<", 24)
    Browser.previousButton:SetPoint("RIGHT", Browser.pageText, "LEFT", -2, 0)
    Browser.previousButton:SetScript("OnClick", function()
        Browser.ChangePage(-1)
    end)

    Browser.hint = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")

    local levelButton = Style.CreateCheckButton(frame, "SkyvasLootmasterBrowserLevel80Button")
    local levelText = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    levelText:SetText("Only WotLK loot")
    -- Two rows: the hint on top, the filter and the page buttons below.
    Browser.hint:SetPoint("LEFT", frame, "BOTTOMLEFT", 218, 42)
    levelButton:SetPoint("LEFT", frame, "BOTTOMLEFT", 213, 18)
    levelText:SetPoint("LEFT", levelButton, "RIGHT", 1, 0)
    Browser.hint:SetJustifyH("LEFT")
    levelButton:SetChecked(SLM.GetWishlistSettings().browserOnlyLevel80)
    levelButton:SetScript("OnClick", function(self)
        Browser.SetOnlyLevel80(self:GetChecked())
    end)
    Style.AddCheckButtonTooltip(levelButton, levelText,
        "Limits the list and the search to:",
        "- WotLK raids",
        "- WotLK dungeons (normal and heroic)",
        "- Tier 7 to Tier 10 sets",
        "- WotLK professions")
end

function SLM.ToggleLootBrowser()
    Browser.Create()
    if Browser.frame:IsShown() then
        Browser.frame:Hide()
    else
        Browser.frame:Show()
    end
end

-- Called whenever the wishlist changes, so the check marks stay correct.
SLM.RefreshLootBrowser = Browser.UpdateItems
SLM.LootBrowser = Browser
