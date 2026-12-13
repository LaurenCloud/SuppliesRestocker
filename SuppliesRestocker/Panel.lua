local addonName, SuppliesRestocker = ...
local panel, shortcut, tabs
local visibleRows = 8
local supplyOffset, resultOffset = 0, 0
local showingResults, collecting = false, false
local nativeOrder

StaticPopupDialogs["SUPPLIES_RESTOCKER_PRICE_LIMIT"] = {
    text = "%s", button1 = OK, timeout = 0, hideOnEscape = true,
}

function SuppliesRestocker.Visible()
    return panel and panel:IsVisible()
end

local function reviewing(order)
    local frame = AuctionHouseFrame.CommoditiesBuyFrame
    return nativeOrder == order and frame:IsVisible() and frame.BuyDisplay:GetItemID() == order.supply.itemID
end

-- Select the same result as a browse click. Blizzard owns both purchase
-- buttons and the final price. Only prefill once, after its refresh finishes.
function SuppliesRestocker.OpenNative(order)
    local info = C_AuctionHouse.GetItemKeyInfo(order.key)
    if not SuppliesRestocker.Visible() or InCombatLockdown() or not info or not info.isCommodity
        or SuppliesRestocker.Missing(order.supply) ~= order.missing or GetMoney() < order.displayedCost then
        SuppliesRestocker.Close()
        SuppliesRestocker.status = "Order changed. Check your supplies again."
        SuppliesRestocker.Render()
        return
    end
    panel:Hide()
    nativeOrder = order
    order.attempt.outcome = "Native review"
    AuctionHouseFrame:SelectBrowseResult({itemKey = order.key, minPrice = order.attempt.unitPrice})
    local function prefill(remaining)
        if not reviewing(order) or order.native or InCombatLockdown() then return end
        local display = AuctionHouseFrame.CommoditiesBuyFrame.BuyDisplay
        if not display.resultsLoaded or not C_AuctionHouse.HasSearchResults(order.key) then
            if remaining > 0 then C_Timer.After(0.1, function() prefill(remaining - 1) end) end
            return
        end
        if display:GetQuantitySelected() > 1 or AuctionHouseFrame.BuyDialog:IsShown() then return end
        local quantity = order.quantity
        if SuppliesRestocker.Missing(order.supply) ~= order.missing then return end
        local available, total = AuctionHouseUtil.AggregateSearchResultsByQuantity(order.supply.itemID, quantity)
        if available == quantity and total > order.maximum then
            order.attempt.outcome = SuppliesRestocker.PriceWarning(order, total)
            StaticPopup_Show("SUPPLIES_RESTOCKER_PRICE_LIMIT", order.attempt.outcome)
            return
        end
        if available ~= quantity or total <= 0 or total > GetMoney() then
            order.attempt.outcome = "Native listing changed"
            return
        end
        AuctionHouseFrame:TriggerEvent(AuctionHouseFrameMixin.Event.CommoditiesQuantitySelectionChanged, quantity)
        order.attempt.prefilled = display:GetQuantitySelected()
    end
    C_Timer.After(0, function() prefill(100) end)
end

function SuppliesRestocker.ReturnFromNative(order)
    C_Timer.After(0, function()
        if reviewing(order) and not InCombatLockdown() then tabs:SetSelected(addonName) end
    end)
end

local function label(parent, font, left, top, width, alignment)
    local text = parent:CreateFontString(nil, "OVERLAY", font)
    text:SetPoint("TOPLEFT", left, -top)
    text:SetWidth(width)
    text:SetJustifyH(alignment or "LEFT")
    text:SetWordWrap(false)
    return text
end

local function button(parent, text, left, top, width, callback)
    local control = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    control:SetPoint("TOPLEFT", left, -top)
    control:SetSize(width, 24)
    control:SetText(text)
    control:SetScript("OnClick", callback)
    return control
end

local function field(parent, left, top, width, length)
    local input = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    input:SetPoint("TOPLEFT", left, -top)
    input:SetSize(width, 24)
    input:SetAutoFocus(false)
    input:SetMaxLetters(length)
    input:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    input:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    return input
end

local function stripe(parent, left, top, width, height, opacity)
    local texture = parent:CreateTexture(nil, "BACKGROUND")
    texture:SetPoint("TOPLEFT", left, -top)
    texture:SetSize(width, height)
    texture:SetColorTexture(0.76, 0.58, 0.30, opacity)
    return texture
end

local function itemRow(kind, left, top, width, height, nameWidth, index)
    local row = CreateFrame(kind, nil, panel)
    row:SetPoint("TOPLEFT", left, -top)
    row:SetSize(width, height)
    stripe(row, 0, 0, width, height - 1, index % 2 == 0 and 0.10 or 0.04)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(24, 24)
    row.icon:SetPoint("LEFT", 5, 0)
    row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    row.name = label(row, "GameFontHighlight", 36, 5, nameWidth)
    row.stackLimit = label(row, "GameFontHighlightSmall", 36, 20, nameWidth)
    local font, size, flags = row.stackLimit:GetFont()
    row.stackLimit:SetFont(font, size - 1, flags)
    row:EnableMouse(true)
    row:SetScript("OnEnter", function()
        if row.item and row.name:IsTruncated() then
            GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
            GameTooltip:SetText(row.item.name)
            GameTooltip:Show()
        end
    end)
    local function hideName()
        if GameTooltip:IsOwned(row) then GameTooltip:Hide() end
    end
    row:SetScript("OnLeave", hideName)
    row:SetScript("OnHide", hideName)
    return row
end

local function showSupplies()
    showingResults = false
    panel.query:ClearFocus()
    panel.query:SetText("")
    SuppliesRestocker.results = {}
    if SuppliesRestocker.Busy() then SuppliesRestocker.Render() return end
    SuppliesRestocker.Prepare()
end

local function resultRow(index)
    local row = itemRow("Button", 14, 76 + (index - 1) * 37, 752, 37, 606, index)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.symbol = label(row, "GameFontNormal", 644, 12, 96, "RIGHT")
    row:SetScript("OnClick", function()
        local item = row.item
        if not item or SuppliesRestocker.Busy() or SuppliesRestocker.Find(item.itemID) then return end
        local supplies = SuppliesRestockerDB.supplies
        table.insert(supplies, {itemID = item.itemID, name = item.name, target = 20})
        supplyOffset = math.max(0, #supplies - visibleRows)
        showSupplies()
    end)
    return row
end

local function setTarget(row, value)
    local supply = row.item
    if not supply or SuppliesRestocker.Busy() then return end
    local target = math.min(9999, math.max(0, math.floor(value + 0.5)))
    if target ~= supply.target then
        supply.target = target
        SuppliesRestocker.TargetChanged(supply)
    end
    row.input:SetText(tostring(target))
end

StaticPopupDialogs["SUPPLIES_RESTOCKER_FORGET_DELIVERY"] = {
    text = "Stop counting %d × %s as incoming? Supplies Restocker may offer to buy them again. Your mailbox will stay unchanged.",
    button1 = "Stop counting", button2 = CANCEL, timeout = 0, hideOnEscape = true,
    OnAccept = function(_, data)
        if SuppliesRestocker.Busy() or SuppliesRestockerDB.mail[data.itemID] ~= data.delivery or data.delivery.quantity ~= data.quantity then return end
        SuppliesRestockerDB.mail[data.itemID] = nil
        if SuppliesRestocker.Visible() and not showingResults then SuppliesRestocker.Changed() end
    end,
}

local function supplyRow(index)
    local row = itemRow("Frame", 14, 76 + (index - 1) * 37, 752, 37, 184, index)
    row.highlight = stripe(row, 0, 0, 752, 36, 0.24)
    row.highlight:SetColorTexture(1, 0.65, 0.12, 0.22)
    row.marker = stripe(row, 0, 0, 3, 36, 1)
    row.marker:SetColorTexture(1, 0.79, 0.23, 1)
    row.carried = label(row, "GameFontHighlight", 222, 12, 48, "CENTER")
    row.ordered = label(row, "GameFontHighlight", 270, 12, 60, "CENTER")
    row.missing = label(row, "GameFontNormal", 330, 12, 76, "CENTER")
    row.order = label(row, "GameFontHighlight", 406, 12, 136, "CENTER")
    row.delivery = CreateFrame("Button", nil, row)
    row.delivery:SetPoint("TOPLEFT", 270, 0)
    row.delivery:SetSize(60, 37)
    row.delivery:RegisterForClicks("RightButtonUp")
    row.delivery:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Ordered through Supplies Restocker")
        GameTooltip:AddLine("Supplies Restocker tracks its own orders. It cannot see your inbox here.", 1, 1, 1, true)
        GameTooltip:AddLine("Items added to your bags at a mailbox reduce this count.", 1, 1, 1, true)
        local delivery = SuppliesRestockerDB.mail[row.item.itemID]
        if delivery then
            if delivery.unconfirmed then GameTooltip:AddLine("Purchase receipt missing. Check your mail.", 1, 0.5, 0.3, true) end
            GameTooltip:AddLine("Right-click to correct this count.", 1, 0.82, 0, true)
        end
        GameTooltip:Show()
    end)
    local function hideMailTooltip(self)
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end
    row.delivery:SetScript("OnLeave", hideMailTooltip)
    row.delivery:SetScript("OnHide", hideMailTooltip)
    row.delivery:SetScript("OnClick", function()
        local itemID = row.item.itemID
        local delivery = SuppliesRestockerDB.mail[itemID]
        if not delivery or SuppliesRestocker.Busy() then return end
        StaticPopup_Show("SUPPLIES_RESTOCKER_FORGET_DELIVERY", delivery.quantity, row.item.name,
            {itemID = itemID, delivery = delivery, quantity = delivery.quantity})
    end)
    row.slider = CreateFrame("Slider", nil, row)
    row.slider:SetOrientation("HORIZONTAL")
    -- WoW keeps the entire thumb inside the slider. Extend the frame so
    -- the thumb's center travels the full length of the visible track.
    local trackWidth, thumbSize = 108, 24
    row.slider:SetSize(trackWidth + thumbSize, 20)
    row.slider:SetPoint("LEFT", 551 - thumbSize / 2, 0)
    row.track = stripe(row.slider, thumbSize / 2, 8, trackWidth, 4, 0.64)
    row.slider:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
    row.slider:GetThumbTexture():SetSize(thumbSize, thumbSize)
    row.slider:SetValueStep(1)
    row.slider:SetObeyStepOnDrag(true)
    row.slider:SetScript("OnValueChanged", function(_, value)
        if not row.rendering then setTarget(row, value) end
    end)
    row.input = field(row, 671, 6, 42, 4)
    row.input:SetNumeric(true)
    row.input:SetJustifyH("CENTER")
    row.input:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
    row.input:SetScript("OnEscapePressed", function(self)
        self:SetText(tostring(row.item.target))
        self:ClearFocus()
    end)
    row.input:SetScript("OnEditFocusLost", function(self)
        if row.item then setTarget(row, tonumber(self:GetText()) or row.item.target) end
    end)
    row.remove = button(row, "×", 720, 6, 27, function()
        if SuppliesRestocker.Busy() then return end
        table.remove(SuppliesRestockerDB.supplies, SuppliesRestocker.Find(row.item.itemID))
        SuppliesRestocker.Changed()
    end)
    return row
end

local function clampOffset(offset, count)
    return math.max(0, math.min(offset, count - visibleRows))
end

local function renderItem(row, item)
    row.item = item
    row:SetShown(item ~= nil)
    if item then
        row.icon:SetTexture(item.icon or C_Item.GetItemIconByID(item.itemID) or 134400)
        row.name:SetText(item.name)
        local limit = SuppliesRestocker.StackLimit(item.itemID)
        row.stackLimit:SetText("|cffb7ad98Max stack " .. (limit or "…") .. "|r")
    end
end

local function showPriceLimit(button)
    local hint = SuppliesRestocker.PriceLimitHint()
    if not hint then
        if GameTooltip:IsOwned(button) then GameTooltip:Hide() end
        return
    end
    GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
    GameTooltip:SetText("Stock Up price limit")
    GameTooltip:AddLine(hint, 1, 1, 1, true)
    GameTooltip:Show()
end

function SuppliesRestocker.Render()
    if not panel then return end
    local visible = SuppliesRestocker.Visible()
    local busy = SuppliesRestocker.Busy()
    shortcut:SetShown(not visible)
    shortcut:SetEnabled(not busy)
    if not visible then return end
    local caption = "Stock Up"
    local position, total = SuppliesRestocker.Progress()
    local multiple = total and total > 1
    if busy then
        caption = "Buying…"
    elseif SuppliesRestocker.Checking() then
        caption = "Checking…"
    elseif multiple then
        caption = string.format("Stock Up (%d of %d)", position, total)
    end
    panel.purchase:SetText(caption)
    panel.clickHint:SetShown(not showingResults and multiple == true)
    panel.purchase:SetShown(not showingResults)
    panel.back:SetShown(showingResults)
    panel.title:SetText(showingResults and "Search results" or "My supplies")
    for _, heading in ipairs(panel.headings) do heading:SetShown(not showingResults) end
    panel.resultHeading:SetShown(showingResults)
    panel.purchase:SetEnabled(not busy and not SuppliesRestocker.Checking())
    if GameTooltip:IsOwned(panel.purchase) then showPriceLimit(panel.purchase) end
    local message = SuppliesRestocker.status
    if not showingResults and message == "" then message = SuppliesRestocker.BagWarning() end
    panel.status:SetWidth(SuppliesRestocker.estimate == "" and 548 or 336)
    panel.status:SetText(message)
    panel.status:SetShown(message ~= "")
    panel.estimate:SetText(SuppliesRestocker.estimate)
    panel.search:SetEnabled(not busy)
    local supplies = SuppliesRestockerDB.supplies
    local active = SuppliesRestocker.ActiveSupply()
    -- Reveal each new order once. Manual scrolling still works while it's ready.
    if active and active ~= panel.followedSupply then
        local position = SuppliesRestocker.Find(active.itemID)
        local editing = false
        for _, row in ipairs(panel.rows) do
            if row.input:HasFocus() or row.slider:IsDraggingThumb() then editing = true break end
        end
        if not editing and position and (position <= supplyOffset or position > supplyOffset + visibleRows) then
            supplyOffset = position - 1
        end
    end
    panel.followedSupply = active
    supplyOffset = clampOffset(supplyOffset, #supplies)
    resultOffset = clampOffset(resultOffset, #SuppliesRestocker.results)
    local offset = showingResults and resultOffset or supplyOffset
    local count = showingResults and #SuppliesRestocker.results or #supplies
    panel.range:SetText(count > visibleRows and string.format("%d–%d of %d", offset + 1, offset + visibleRows, count) or "")
    for index, row in ipairs(panel.matches) do
        local item = showingResults and SuppliesRestocker.results[resultOffset + index] or nil
        renderItem(row, item)
        if item then
            local added = SuppliesRestocker.Find(item.itemID)
            row.symbol:SetText(added and "Added" or "+ Add")
            row:SetEnabled(not busy and not added)
        end
    end
    for index, row in ipairs(panel.rows) do
        local item = not showingResults and supplies[supplyOffset + index] or nil
        renderItem(row, item)
        local selected = item ~= nil and item == active
        row.highlight:SetShown(selected)
        row.marker:SetShown(selected)
        if item then
            local carried, pending, missing = SuppliesRestocker.Counts(item)
            local delivery = SuppliesRestockerDB.mail[item.itemID]
            local order = SuppliesRestocker.orders[item.itemID]
            local priced = missing > 0 and order and order.missing == missing
            if selected and busy then
                row.order:SetText(delivery and delivery.unconfirmed and "Awaiting receipt…" or "Checking price…")
            elseif priced then
                row.order:SetText(C_CurrencyInfo.GetCoinTextureString(order.displayedCost))
            elseif delivery and delivery.unconfirmed then
                row.order:SetText("Check mail")
            elseif selected then
                row.order:SetText("Refreshing…")
            elseif pending > 0 and missing == 0 then
                row.order:SetText("|cff81dc94Purchased|r")
            elseif missing == 0 then
                row.order:SetText(item.target == 0 and "Paused" or "|cff81dc94Stocked|r")
            elseif SuppliesRestocker.Unavailable(item.itemID) then
                row.order:SetText("Unavailable")
            else
                row.order:SetText("")
            end
            row.carried:SetText(carried)
            local uncertain = delivery and delivery.unconfirmed and not (selected and busy)
            row.ordered:SetText(uncertain and pending .. "?" or pending)
            if priced and order.partial then
                row.missing:SetText(string.format("%d/%d", order.quantity, missing))
            else
                row.missing:SetText(missing > 0 and missing or "|cff70cf85–|r")
            end
            row.rendering = true
            if row.slider.maximum == nil or item.target > row.slider.maximum or row.slider.supply ~= item then
                row.slider.maximum = math.max(100, item.target)
                row.slider.supply = item
                row.slider:SetMinMaxValues(0, row.slider.maximum)
            end
            row.slider:SetValue(item.target)
            row.rendering = false
            if not row.input:HasFocus() then row.input:SetText(tostring(item.target)) end
            row.input:SetEnabled(not busy)
            row.slider:SetEnabled(not busy)
            row.remove:SetEnabled(not busy)
        end
    end
end

local function createPanel()
    if panel or not AuctionHouseFrame or not AuctionHouseFrame:IsShown() then return end
    tabs = LibStub("LibAHTab-1-0")
    panel = CreateFrame("Frame", "SuppliesRestockerPanel", AuctionHouseFrame, "BackdropTemplate")
    panel:Hide()
    panel:SetPoint("TOPLEFT", 10, -42)
    panel:SetPoint("BOTTOMRIGHT", -10, 31)
    panel:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12})
    panel:SetBackdropColor(0.068, 0.061, 0.054, 1)
    panel:SetBackdropBorderColor(0.55, 0.46, 0.29, 1)

    shortcut = button(AuctionHouseFrame, "Stock Up", 75, 2, 114, function()
        tabs:SetSelected(addonName)
    end)
    shortcut:SetFrameLevel(AuctionHouseFrame:GetFrameLevel() + 20)
    panel.title = label(panel, "GameFontNormalLarge", 20, 19, 192)
    panel.back = button(panel, "Back to supplies", 214, 14, 146, showSupplies)
    panel.query = field(panel, 421, 14, 241, 60)
    local function search()
        local text = strtrim(panel.query:GetText())
        if SuppliesRestocker.Busy() or text == "" then return end
        for _, row in ipairs(panel.rows) do row.input:ClearFocus() end
        panel.query:ClearFocus()
        showingResults, resultOffset = true, 0
        SuppliesRestocker.Search(text)
    end
    panel.search = button(panel, "Search", 669, 14, 95, search)
    panel.query:SetScript("OnEnterPressed", search)
    panel.query:SetScript("OnEscapePressed", function(self)
        if showingResults then showSupplies() else self:ClearFocus() end
    end)
    stripe(panel, 14, 49, 752, 26, 0.14)
    panel.resultHeading = label(panel, "GameFontNormalSmall", 20, 56, 700)
    panel.resultHeading:SetText("Select an item to add it to your supplies")
    panel.headings = {}
    for _, column in ipairs({{"Item", 20, 210}, {"Bags", 236, 48}, {"Ordered", 284, 60}, {"Need", 344, 76},
        {"Cost", 420, 136}, {"Keep", 565, 162}}) do
        local heading = label(panel, "GameFontNormalSmall", column[2], 56, column[3], column[1] == "Item" and "LEFT" or "CENTER")
        heading:SetText(column[1])
        table.insert(panel.headings, heading)
    end
    panel.matches, panel.rows = {}, {}
    for index = 1, visibleRows do
        panel.matches[index] = resultRow(index)
        panel.rows[index] = supplyRow(index)
    end
    panel:EnableMouseWheel(true)
    panel:SetScript("OnMouseWheel", function(_, delta)
        if showingResults then
            resultOffset = clampOffset(resultOffset - delta, #SuppliesRestocker.results)
        else
            for _, row in ipairs(panel.rows) do row.input:ClearFocus() end
            supplyOffset = clampOffset(supplyOffset - delta, #SuppliesRestockerDB.supplies)
        end
        SuppliesRestocker.Render()
    end)
    panel.range = label(panel, "GameFontHighlightSmall", 209, 21, 176, "RIGHT")
    stripe(panel, 14, 380, 752, 72, 0.14)
    panel.purchase = button(panel, "Stock Up", 596, 401, 160, function()
        for _, row in ipairs(panel.rows) do
            if row.input:HasFocus() then row.input:ClearFocus() return end
        end
        SuppliesRestocker.Click()
    end)
    panel.purchase:SetSize(160, 30)
    panel.purchase:SetScript("OnEnter", showPriceLimit)
    panel.purchase:SetScript("OnLeave", function(self)
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end)
    panel.clickHint = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    panel.clickHint:SetPoint("TOP", panel.purchase, "BOTTOM", 0, -1)
    panel.clickHint:SetText("Click once per item type")
    panel.status = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    panel.status:SetPoint("LEFT", panel.purchase, "LEFT", -571, 0)
    panel.status:SetWidth(336)
    panel.status:SetJustifyH("LEFT")
    panel.status:SetWordWrap(true)
    panel.estimate = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    panel.estimate:SetPoint("RIGHT", panel.purchase, "LEFT", -14, 0)
    panel.estimate:SetWidth(210)
    panel.estimate:SetJustifyH("RIGHT")
    panel.estimate:SetWordWrap(false)
    panel:SetScript("OnShow", function()
        nativeOrder = nil
        SuppliesRestocker.InvalidateBags()
        showSupplies()
    end)
    panel:SetScript("OnHide", function()
        SuppliesRestocker.Close()
        SuppliesRestocker.Render()
    end)
    tabs:CreateTab(addonName, panel, "Supplies")
    AuctionHouseFrame.CommoditiesBuyFrame:HookScript("OnHide", function() nativeOrder = nil end)
    hooksecurefunc(C_AuctionHouse, "ConfirmCommoditiesPurchase", function(itemID, quantity)
        if nativeOrder and not nativeOrder.native and nativeOrder.supply.itemID == itemID and reviewing(nativeOrder) then
            SuppliesRestocker.NativeSubmitted(nativeOrder, quantity)
        end
    end)
end

local events = CreateFrame("Frame")
for _, event in ipairs({
    "PLAYER_LOGIN", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "BAG_UPDATE_DELAYED", "ITEM_DATA_LOAD_RESULT", "MAIL_SHOW", "MAIL_CLOSED",
    "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED", "AUCTION_HOUSE_BROWSE_FAILURE",
    "COMMODITY_SEARCH_RESULTS_UPDATED", "COMMODITY_SEARCH_RESULTS_ADDED", "COMMODITY_PRICE_UPDATED",
    "COMMODITY_PRICE_UNAVAILABLE", "COMMODITY_PURCHASE_FAILED", "COMMODITY_PURCHASED",
    "AUCTION_HOUSE_SHOW_COMMODITY_WON_NOTIFICATION", "COMMODITY_PURCHASE_SUCCEEDED",
    "AUCTION_HOUSE_THROTTLED_MESSAGE_SENT", "AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED",
    "AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED", "AUCTION_HOUSE_THROTTLED_SYSTEM_READY",
    "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN",
    "AUCTION_HOUSE_SHOW_ERROR", "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED",
}) do events:RegisterEvent(event) end

events:SetScript("OnEvent", function(_, event, ...)
    if event == "PLAYER_LOGIN" then
        SuppliesRestocker.Initialize()
    elseif not SuppliesRestockerDB then
        return
    elseif event == "AUCTION_HOUSE_SHOW" then
        C_Timer.After(0, createPanel)
    elseif event == "AUCTION_HOUSE_CLOSED" then
        if panel then panel:Hide() end
        SuppliesRestocker.Close()
    elseif event == "MAIL_SHOW" then
        collecting = true
        SuppliesRestocker.UpdateMail(false)
    elseif event == "MAIL_CLOSED" then
        SuppliesRestocker.UpdateMail(true)
        collecting = false
    elseif event == "BAG_UPDATE_DELAYED" then
        SuppliesRestocker.InvalidateBags()
        SuppliesRestocker.UpdateMail(collecting)
        if SuppliesRestocker.Visible() then SuppliesRestocker.BagsChanged() end
    elseif event == "ITEM_DATA_LOAD_RESULT" then
        SuppliesRestocker.ItemLoaded(...)
    else
        SuppliesRestocker.MarketEvent(event, ...)
    end
end)
