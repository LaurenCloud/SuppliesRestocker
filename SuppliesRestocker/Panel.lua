local addonName, SuppliesRestocker = ...
local panel, shortcut, tabs
local listTop, visibleRows, rowHeight = 76, 8, 39
local footerHeight = 46
local maximumStacks = SuppliesRestocker.maximumStacks
local countLeft, countWidth = 433, 36
local trackLeft, trackWidth, thumbWidth = 484, 150, 18
local targetLeft, targetWidth = 648, 70
local supplyOffset, resultOffset = 0, 0
local supplyDrag
local showingResults, collecting = false, false
local nativeOrder

StaticPopupDialogs["SUPPLIES_RESTOCKER_PRICE_LIMIT"] = {
    text = "%s", button1 = OK, timeout = 0, hideOnEscape = true,
}

function SuppliesRestocker.Visible()
    return panel and panel:IsVisible()
end

local function reviewing(order)
    if order.bottlePrice then
        local frame = AuctionHouseFrame.ItemBuyFrame
        return nativeOrder == order and frame:IsVisible() and frame.itemKey and frame.itemKey.itemID == order.supply.itemID
    end
    local frame = AuctionHouseFrame.CommoditiesBuyFrame
    return nativeOrder == order and frame:IsVisible() and frame.BuyDisplay:GetItemID() == order.supply.itemID
end

-- Select the same result as a browse click. Blizzard owns both purchase
-- buttons and the final price. Only prefill once, after its refresh finishes.
function SuppliesRestocker.OpenNative(order)
    order.key = C_AuctionHouse.MakeItemKey(order.supply.itemID)
    local info = C_AuctionHouse.GetItemKeyInfo(order.key)
    local expectedCommodity = order.bottlePrice == nil
    if not SuppliesRestocker.Visible() or InCombatLockdown() or not info or info.isCommodity ~= expectedCommodity
        or SuppliesRestocker.Missing(order.supply) ~= order.missing or GetMoney() < (order.bottlePrice or order.displayedCost) then
        SuppliesRestocker.Close()
        SuppliesRestocker.status = "Order changed. Check your supplies again."
        SuppliesRestocker.Render()
        return
    end
    panel:Hide()
    nativeOrder = order
    order.attempt.outcome = "Native review"
    AuctionHouseFrame:SelectBrowseResult({itemKey = order.key, minPrice = order.attempt.unitPrice})
    if order.bottlePrice then return end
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
        if reviewing(order) and not InCombatLockdown() then
            panel.returningOrder = order
            tabs:SetSelected(addonName)
            panel.returningOrder = nil
        end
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

local function stripe(parent, left, top, width, height, opacity)
    local texture = parent:CreateTexture(nil, "BACKGROUND")
    texture:SetPoint("TOPLEFT", left, -top)
    texture:SetSize(width, height)
    texture:SetColorTexture(0.76, 0.58, 0.30, opacity)
    return texture
end

local function hideTooltip(owner)
    if GameTooltip:IsOwned(owner) then GameTooltip:Hide() end
end

local function showItemTooltip(row, owner)
    if supplyDrag or not row.item then return end
    local itemID = row.item.itemID
    local bag, slot = SuppliesRestocker.BagLocation(itemID)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    if bag then
        GameTooltip:SetBagItem(bag, slot)
    else
        GameTooltip:SetItemByID(itemID)
    end
    if owner == row.targetSlot and row.stackSize and not SuppliesRestocker.Busy() then
        GameTooltip:AddLine("Click to set an exact quantity", 1, 0.82, 0)
    elseif owner == row.iconHover and row.index and #SuppliesRestockerDB.supplies > 1 and not SuppliesRestocker.Busy() and not SuppliesRestocker.Checking() then
        GameTooltip:AddLine("Drag to reorder", 1, 0.82, 0)
    end
    GameTooltip:Show()
end

local function itemHover(row, left, width, height)
    local hover = CreateFrame("Frame", nil, row)
    hover:SetPoint("LEFT", left, 0)
    hover:SetSize(width, height)
    hover:SetMouseMotionEnabled(true)
    hover:SetMouseClickEnabled(false)
    hover:SetScript("OnEnter", function(self) showItemTooltip(row, self) end)
    hover:SetScript("OnLeave", hideTooltip)
    hover:SetScript("OnHide", hideTooltip)
    return hover
end

local function itemRow(kind, nameWidth, index)
    local row = CreateFrame(kind, nil, panel)
    row:SetPoint("TOPLEFT", 14, -listTop - (index - 1) * rowHeight)
    row:SetSize(752, rowHeight)
    stripe(row, 0, 0, 752, rowHeight - 1, index % 2 == 0 and 0.10 or 0.04)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(24, 24)
    row.icon:SetPoint("LEFT", 5, 0)
    row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    -- Let the row receive search clicks and supply drags through the icon.
    row.iconHover = itemHover(row, 1, 32, rowHeight - 3)
    row.name = label(row, "GameFontHighlight", 36, 6, nameWidth)
    row.stackLimit = label(row, "GameFontHighlightSmall", 36, 21, nameWidth)
    local font, size, flags = row.stackLimit:GetFont()
    row.stackLimit:SetFont(font, size - 1, flags)
    row:EnableMouse(true)
    row:SetScript("OnEnter", function()
        if not supplyDrag and row.item and row.name:IsTruncated() then
            GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
            GameTooltip:SetText(row.item.name)
            GameTooltip:Show()
        end
    end)
    row:SetScript("OnLeave", hideTooltip)
    row:SetScript("OnHide", hideTooltip)
    return row
end

local function showSupplies()
    showingResults = false
    panel.query:ClearFocus()
    panel.query:SetText("")
    SuppliesRestocker.results = {}
    if SuppliesRestocker.Busy() then SuppliesRestocker.Render() return end
    SuppliesRestocker.Prepare(false, panel.returningOrder)
end

local function resultRow(index)
    local row = itemRow("Button", 606, index)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.symbol = label(row, "GameFontNormal", 644, 13, 96, "RIGHT")
    row:SetScript("OnClick", function()
        local item = row.item
        if not item or SuppliesRestocker.Busy() or SuppliesRestocker.Find(item.itemID) then return end
        local supplies = SuppliesRestockerDB.supplies
        table.insert(supplies, {itemID = item.itemID, name = item.name, stacks = 1})
        supplyOffset = math.max(0, #supplies - visibleRows)
        showSupplies()
    end)
    return row
end

local function showTotal(supply, previewTarget)
    local cost = SuppliesRestocker.TotalCost(supply, previewTarget)
    panel.status:SetWidth(cost and 336 or 548)
    if not cost then
        panel.estimate:SetText("")
    elseif cost == 0 then
        panel.estimate:SetText("Total 0")
    else
        panel.estimate:SetText("Total " .. C_CurrencyInfo.GetCoinTextureString(cost))
    end
end

local function closeEditor()
    local editor = panel.targetEditor
    if not editor.row then return end
    editor.row.targetSlot:Show()
    editor.row = nil
    editor:ClearFocus()
    editor:Hide()
end

local function previewQuantity(editor)
    local row = editor.row
    if not row then return end
    local maximum = maximumStacks * row.stackSize
    local text = editor:GetText()
    local quantity = text:match("^%d+$") and tonumber(text)
    if not quantity or quantity > maximum then
        panel.status:SetText(string.format("|cffff8066Enter a whole number from 0 to %d.|r", maximum))
        showTotal()
        return
    end
    panel.status:SetText(string.format("Keep 0–%d  •  Enter to save  •  Esc to cancel", maximum))
    showTotal(row.item, quantity)
    return quantity
end

local function targetEditor()
    local editor = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
    editor:Hide()
    editor:SetSize(52, 26)
    editor:SetAutoFocus(false)
    editor:SetNumeric(true)
    editor:SetJustifyH("CENTER")
    editor:SetScript("OnTextChanged", previewQuantity)
    local function cancel()
        if not editor.row then return end
        closeEditor()
        SuppliesRestocker.Render()
    end
    editor:SetScript("OnEscapePressed", cancel)
    editor:SetScript("OnEditFocusLost", cancel)
    editor:SetScript("OnEnterPressed", function(self)
        local row = self.row
        local quantity = previewQuantity(self)
        if not quantity or SuppliesRestocker.Busy() then return end
        closeEditor()
        SuppliesRestocker.SetTarget(row.item, quantity, row.stackSize)
        SuppliesRestocker.Recalculate()
    end)
    return editor
end

local function targetSlot(row)
    local size = 28
    local slot = CreateFrame("Button", nil, row)
    slot:SetPoint("LEFT", targetLeft + (targetWidth - size) / 2, 0)
    slot:SetSize(size, size)
    slot:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    slot:SetScript("OnEnter", function(self) showItemTooltip(row, self) end)
    slot:SetScript("OnLeave", hideTooltip)
    slot:SetScript("OnHide", hideTooltip)
    slot:SetScript("OnClick", function(self)
        if not row.item or not row.stackSize or SuppliesRestocker.Busy() then return end
        closeEditor()
        panel.query:ClearFocus()
        local editor = panel.targetEditor
        editor.row = row
        editor:ClearAllPoints()
        editor:SetPoint("CENTER", self, "CENTER")
        self:Hide()
        editor:SetText(tostring(SuppliesRestocker.Target(row.item, row.stackSize)))
        editor:Show()
        editor:SetFocus()
        editor:HighlightText()
        SuppliesRestocker.Render()
    end)
    slot.icon = slot:CreateTexture(nil, "BACKGROUND")
    slot.icon:SetAllPoints()
    slot.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    local border = slot:CreateTexture(nil, "ARTWORK")
    border:SetTexture("Interface\\Buttons\\UI-Quickslot2")
    -- The action button frame has transparent padding around the 36px icon.
    border:SetSize(size * 64 / 36, size * 64 / 36)
    border:SetPoint("CENTER")
    slot.customBorder = slot:CreateTexture(nil, "ARTWORK", nil, 1)
    slot.customBorder:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    slot.customBorder:SetSize(size * 1.75, size * 1.75)
    slot.customBorder:SetPoint("CENTER")
    slot.customBorder:SetBlendMode("ADD")
    slot.customBorder:SetVertexColor(1, 0.65, 0.05)
    local count = slot:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    count:SetPoint("BOTTOMRIGHT", -1, 1)
    local font = count:GetFont()
    count:SetFont(font, 14, "THICKOUTLINE")
    count:SetTextColor(1, 1, 1)
    count:SetShadowColor(0, 0, 0, 1)
    count:SetShadowOffset(1.5, -1.5)
    return slot, count
end

local function showTarget(row, target)
    local slider = row.stackSlider
    local custom = row.previewTarget == nil and row.item.customQuantity ~= nil
    local stacks = target and row.stackSize and math.floor(target / row.stackSize) or row.item.stacks
    -- Live item data can replace a larger fallback size after an exact count was saved.
    local position = math.min(stacks or 0, maximumStacks)
    row.rendering = true
    if slider:GetValue() ~= position then slider:SetValue(position) end
    row.rendering = false
    slider.handle:ClearAllPoints()
    slider.handle:SetPoint("CENTER", slider.notches[position], "CENTER", 0, 0)
    slider.handle:SetShown(not custom)
    slider:GetParent():SetAlpha(custom and 0.45 or 1)
    if position > 0 then slider.fill:SetWidth(trackWidth * position / maximumStacks) end
    slider.fill:SetShown(not custom and position > 0)
    row.stacks:SetText(custom and "–" or stacks or "–")
    row.targetSlot.customBorder:SetShown(custom)
    row.targetSlot.icon:SetDesaturated(not target or target == 0)
    row.target:SetText(target or "–")
end

local function setStacks(row, value, preview)
    local supply = row.item
    if not supply or not row.stackSize or SuppliesRestocker.Busy() then return end
    local editing = panel.targetEditor.row ~= nil
    if editing then closeEditor() end
    local stacks = math.max(0, math.min(maximumStacks, math.floor(value + 0.5)))
    local target = stacks * row.stackSize
    if preview then
        row.previewTarget = target
        if editing then
            SuppliesRestocker.Render()
        else
            showTarget(row, target)
            showTotal(supply, target)
        end
        return
    end
    row.previewTarget = nil
    if stacks ~= supply.stacks then
        SuppliesRestocker.SetTarget(supply, target, row.stackSize)
        SuppliesRestocker.Recalculate()
    elseif editing then
        SuppliesRestocker.Render()
    end
end

local function stackSlider(row)
    -- The native slider reserves half a thumb at either end. Keep that
    -- padding in the hit area, outside the visible track.
    local track = CreateFrame("Frame", nil, row)
    track:SetSize(trackWidth, 8)
    track:SetPoint("LEFT", trackLeft, 0)
    local trough = track:CreateTexture(nil, "BACKGROUND")
    trough:SetAllPoints()
    trough:SetColorTexture(0.08, 0.06, 0.04, 0.9)
    local slider = CreateFrame("Slider", nil, track)
    slider:SetOrientation("HORIZONTAL")
    slider:SetSize(trackWidth + thumbWidth, 36)
    slider:SetPoint("CENTER", track, "CENTER", 0, 0)
    slider:SetHitRectInsets(-4, -4, 0, 0)
    slider.fill = track:CreateTexture(nil, "ARTWORK")
    slider.fill:SetPoint("LEFT")
    slider.fill:SetHeight(6)
    slider.fill:SetTexture("Interface\\TargetingFrame\\UI-StatusBar")
    slider.fill:SetVertexColor(0.95, 0.61, 0.16)
    slider.notches = {}
    for stack = 0, maximumStacks do
        local notch = slider:CreateTexture(nil, "ARTWORK", nil, -1)
        notch:SetSize(3, 3)
        notch:SetPoint("CENTER", track, "LEFT", stack * trackWidth / maximumStacks, 0)
        notch:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
        notch:SetVertexColor(1, 0.86, 0.57)
        notch:SetSnapToPixelGrid(false)
        notch:SetTexelSnappingBias(0)
        slider.notches[stack] = notch
    end
    slider:SetMinMaxValues(0, maximumStacks)
    -- Keep native dragging, but draw the handle at the selected stop even
    -- when a paused row starts at zero without a value-change event.
    slider:SetThumbTexture("Interface\\Buttons\\WHITE8X8")
    local thumb = slider:GetThumbTexture()
    thumb:SetSize(thumbWidth, 36)
    thumb:SetColorTexture(0, 0, 0, 0)
    slider.handle = slider:CreateTexture(nil, "OVERLAY")
    slider.handle:SetAtlas("Minimal_SliderBar_Button", true)
    local readout = label(row, "GameFontNormal", countLeft, 13, countWidth, "CENTER")
    local function highlight()
        readout:SetTextColor(1, 0.95, 0.68)
    end
    local function clearHighlight(owner)
        hideTooltip(owner)
        readout:SetTextColor(1, 0.82, 0)
    end
    slider:SetScript("OnEnter", highlight)
    slider:SetScript("OnLeave", clearHighlight)
    slider:SetScript("OnHide", function(self)
        self:SetScript("OnUpdate", nil)
        row.previewTarget = nil
        clearHighlight(self)
    end)
    slider:SetValueStep(1)
    slider:SetObeyStepOnDrag(true)
    local function finishDrag(self)
        self:SetScript("OnUpdate", nil)
        setStacks(row, self:GetValue(), false)
    end
    local function checkRelease(self)
        -- Mouse-up can land outside the control.
        if not IsMouseButtonDown("LeftButton") then finishDrag(self) end
    end
    slider:SetScript("OnValueChanged", function(self, value)
        if row.rendering then return end
        local preview = self:IsDraggingThumb() or IsMouseButtonDown("LeftButton")
        if preview then self:SetScript("OnUpdate", checkRelease) end
        setStacks(row, value, preview)
    end)
    slider:SetScript("OnMouseUp", function(self, mouseButton)
        if mouseButton == "LeftButton" then finishDrag(self) end
    end)
    local stepButton = CreateFrame("Button", nil, row)
    slider.stepButton = stepButton
    stepButton:SetPoint("LEFT", countLeft, 0)
    stepButton:SetSize(countWidth, 36)
    stepButton:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    stepButton:SetScript("OnClick", function(_, mouseButton)
        local lower = row.item.customQuantity and slider:GetValue() or slider:GetValue() - 1
        setStacks(row, mouseButton == "RightButton" and lower or slider:GetValue() + 1, false)
    end)
    stepButton:SetScript("OnEnter", function(self)
        if supplyDrag then return end
        highlight()
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(row.item.customQuantity and "Left-click for the next full stack" or "Left-click to add one stack")
        GameTooltip:AddLine(row.item.customQuantity and "Right-click for the previous full stack" or "Right-click to remove one stack", 1, 1, 1)
        GameTooltip:Show()
    end)
    stepButton:SetScript("OnLeave", clearHighlight)
    stepButton:SetScript("OnHide", clearHighlight)
    return slider, readout
end

local function renderStacks(row, busy)
    showTarget(row, row.previewTarget or SuppliesRestocker.Target(row.item, row.stackSize))
    local enabled = not busy and row.stackSize ~= nil
    row.targetSlot:SetEnabled(enabled)
    row.stackSlider:SetEnabled(enabled)
    row.stackSlider.stepButton:SetEnabled(enabled)
end

local function draggingTarget()
    for _, row in ipairs(panel.rows) do
        if row.previewTarget or row.stackSlider:IsDraggingThumb() then return true end
    end
    return false
end

StaticPopupDialogs["SUPPLIES_RESTOCKER_FORGET_DELIVERY"] = {
    text = "Stop counting %d × %s as incoming? Supplies Restocker may offer to buy them again. Your mailbox will stay unchanged.",
    button1 = "Stop counting", button2 = CANCEL, timeout = 0, hideOnEscape = true,
    OnAccept = function(_, data)
        if SuppliesRestocker.Busy() or SuppliesRestockerDB.mail[data.itemID] ~= data.delivery or data.delivery.quantity ~= data.quantity then return end
        SuppliesRestockerDB.mail[data.itemID] = nil
        if SuppliesRestocker.Visible() and not showingResults then SuppliesRestocker.Prepare(true) end
    end,
}

local function showDelivery(button)
    if supplyDrag then return end
    local item = button.item
    local delivery = item and SuppliesRestockerDB.mail[item.itemID]
    if not delivery then return end
    GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
    GameTooltip:SetText(string.format("%d × %s", delivery.quantity, item.name))
    if delivery.unconfirmed then
        GameTooltip:AddLine("Purchase unconfirmed. Check your mail before ordering again.", 1, 0.5, 0.3, true)
    else
        GameTooltip:AddLine("On the way from the auction house.", 1, 1, 1, true)
    end
    GameTooltip:AddLine("Supplies Restocker tracks its own orders. Matching items picked up at a mailbox reduce this count.", 1, 1, 1, true)
    GameTooltip:AddLine("Right-click to correct this count.", 1, 0.82, 0, true)
    GameTooltip:Show()
end

local function clampOffset(offset, count)
    return math.max(0, math.min(offset, count - visibleRows))
end

local function dropPosition()
    local firstRow = panel.rows[1]
    local cursorX, cursorY = GetCursorPosition()
    local scale = firstRow:GetEffectiveScale()
    local left, top = firstRow:GetLeft(), firstRow:GetTop()
    if not left or not top then return end
    local x, y = cursorX / scale - left, top - cursorY / scale
    if x < 0 or x > firstRow:GetWidth() or y < 0 or y >= rowHeight * visibleRows then return end
    local direction = 0
    if y < 14 then direction = -1 elseif y >= rowHeight * visibleRows - 14 then direction = 1 end
    return math.min(#supplyDrag.preview, supplyOffset + math.floor(y / rowHeight) + 1), direction
end

local function cancelSupplyDrag()
    if not supplyDrag then return end
    supplyOffset = supplyDrag.originalOffset
    supplyDrag = nil
    panel:SetScript("OnUpdate", nil)
end

local function finishSupplyDrag()
    if not supplyDrag then return end
    local supplies = SuppliesRestockerDB.supplies
    local destination = dropPosition()
    local drag = supplyDrag
    if not destination or destination == drag.origin or showingResults or SuppliesRestocker.Busy() or SuppliesRestocker.Checking()
        or supplies[drag.origin] ~= drag.item or #supplies ~= #drag.preview then
        cancelSupplyDrag()
        SuppliesRestocker.Render()
        return
    end
    panel:SetScript("OnUpdate", nil)
    supplyDrag = nil
    table.remove(supplies, drag.origin)
    table.insert(supplies, destination, drag.item)
    -- Keep the dropped item in view until the next purchase click.
    panel.keepScroll = true
    SuppliesRestocker.Recalculate()
    panel.keepScroll = nil
end

local function updateSupplyDrag(_, elapsed)
    if not IsMouseButtonDown("LeftButton") then finishSupplyDrag() return end
    local drag = supplyDrag
    local destination, direction = dropPosition()
    if direction ~= drag.direction then
        drag.direction, drag.scrollDelay = direction, 0.35
    end
    if direction and direction ~= 0 then
        drag.scrollDelay = drag.scrollDelay - elapsed
        if drag.scrollDelay <= 0 then
            drag.scrollDelay = 0.18
            supplyOffset = clampOffset(supplyOffset + direction, #drag.preview)
            destination = dropPosition()
        end
    end
    -- Preview by item identity. The eight visible rows are reused while scrolling.
    destination = destination or drag.origin
    if destination ~= drag.position then
        table.remove(drag.preview, drag.position)
        table.insert(drag.preview, destination, drag.item)
        drag.position = destination
        SuppliesRestocker.Render()
    end
end

local function startSupplyDrag(row)
    if supplyDrag or showingResults or SuppliesRestocker.Busy() or SuppliesRestocker.Checking() or draggingTarget() then return end
    local supplies = SuppliesRestockerDB.supplies
    local origin = supplyOffset + row.index
    if #supplies < 2 or not row.item or supplies[origin] ~= row.item then return end
    closeEditor()
    panel.query:ClearFocus()
    hideTooltip(row)
    hideTooltip(row.iconHover)
    local preview = {}
    for index, item in ipairs(supplies) do preview[index] = item end
    supplyDrag = {item = row.item, origin = origin, position = origin, originalOffset = supplyOffset, preview = preview}
    panel:SetScript("OnUpdate", updateSupplyDrag)
    SuppliesRestocker.Render()
end

local function supplyRow(index)
    local row = itemRow("Frame", 184, index)
    row:RegisterForDrag("LeftButton")
    row:SetScript("OnDragStart", startSupplyDrag)
    row:SetScript("OnDragStop", finishSupplyDrag)
    row.dragHighlight = stripe(row, 0, 0, 752, rowHeight - 1, 1)
    row.dragHighlight:SetColorTexture(0.25, 0.68, 1, 0.28)
    row.highlight = stripe(row, 0, 0, 752, rowHeight - 1, 0.24)
    row.highlight:SetColorTexture(1, 0.65, 0.12, 0.22)
    row.marker = stripe(row, 0, 0, 3, rowHeight - 1, 1)
    row.marker:SetColorTexture(1, 0.79, 0.23, 1)
    row.missing = label(row, "GameFontNormal", 244, 13, 64, "CENTER")
    row.order = label(row, "GameFontHighlight", 308, 13, 120, "CENTER")
    row.delivery = CreateFrame("Button", nil, row)
    row.delivery:SetPoint("LEFT", 220, 0)
    row.delivery:SetSize(24, 24)
    row.delivery:SetHitRectInsets(0, 0, -6, -6)
    row.delivery:SetNormalTexture("Interface\\Minimap\\Tracking\\Mailbox")
    row.delivery:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    row.uncertain = label(row.delivery, "GameFontNormal", 14, 12, 10, "CENTER")
    row.uncertain:SetText("?")
    row.delivery:RegisterForClicks("RightButtonUp")
    row.delivery:SetScript("OnEnter", showDelivery)
    row.delivery:SetScript("OnLeave", hideTooltip)
    row.delivery:SetScript("OnHide", hideTooltip)
    row.delivery:SetScript("OnClick", function()
        if supplyDrag then return end
        local itemID = row.item.itemID
        local delivery = SuppliesRestockerDB.mail[itemID]
        if not delivery or SuppliesRestocker.Busy() then return end
        StaticPopup_Show("SUPPLIES_RESTOCKER_FORGET_DELIVERY", delivery.quantity, row.item.name,
            {itemID = itemID, delivery = delivery, quantity = delivery.quantity})
    end)
    row.stackSlider, row.stacks = stackSlider(row)
    row.targetSlot, row.target = targetSlot(row)
    row.remove = button(row, "×", 720, 7, 27, function()
        if SuppliesRestocker.Busy() then return end
        table.remove(SuppliesRestockerDB.supplies, SuppliesRestocker.Find(row.item.itemID))
        SuppliesRestocker.Prepare()
    end)
    row.remove:SetHitRectInsets(-1, -4, -6, -6)
    return row
end

local function renderItem(row, item)
    if row.item ~= item then row.previewTarget = nil end
    row.item = item
    row:SetShown(item ~= nil)
    if item then
        local icon = item.icon or C_Item.GetItemIconByID(item.itemID) or 134400
        row.icon:SetTexture(icon)
        if row.targetSlot then row.targetSlot.icon:SetTexture(icon) end
        row.name:SetText(item.name)
        row.stackSize = SuppliesRestocker.StackLimit(item.itemID)
        row.stackLimit:SetText("|cffb7ad98Max stack " .. (row.stackSize or "unknown") .. "|r")
        if GameTooltip:IsOwned(row.iconHover) then showItemTooltip(row, row.iconHover) end
        if row.targetSlot and GameTooltip:IsOwned(row.targetSlot) then showItemTooltip(row, row.targetSlot) end
    end
end

local function showPriceLimit(button)
    local hint = SuppliesRestocker.PriceLimitHint()
    if not hint then
        if GameTooltip:IsOwned(button) then GameTooltip:Hide() end
        return
    end
    GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
    GameTooltip:SetText(SuppliesRestocker.NextOrderIsBottle() and "Individual auction" or "Stock Up price limit")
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
    local editor = panel.targetEditor
    if supplyDrag and (busy or showingResults or SuppliesRestocker.Checking()) then cancelSupplyDrag() end
    local supplies = supplyDrag and supplyDrag.preview or SuppliesRestockerDB.supplies
    supplyOffset = clampOffset(supplyOffset, #supplies)
    if editor.row and (busy or showingResults or editor.row.item ~= supplies[supplyOffset + editor.row.index]) then
        closeEditor()
    end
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
    local nextIsBottle = SuppliesRestocker.NextOrderIsBottle()
    panel.clickHint:SetText(nextIsBottle and "Review bottle in Buy" or "Click once per item type")
    local showHint = not showingResults and (multiple == true or nextIsBottle == true)
    panel.clickHint:SetShown(showHint)
    panel.footer:SetHeight(footerHeight + (showHint and 12 or 0))
    panel.purchase:SetShown(not showingResults)
    panel.back:SetShown(showingResults)
    panel.title:SetText(showingResults and "Search results" or "My supplies")
    for _, heading in ipairs(panel.headings) do heading:SetShown(not showingResults) end
    panel.resultHeading:SetShown(showingResults)
    panel.purchase:SetEnabled(not supplyDrag and not editor.row and not busy and not SuppliesRestocker.Checking())
    if GameTooltip:IsOwned(panel.purchase) then showPriceLimit(panel.purchase) end
    local message = SuppliesRestocker.status
    if not showingResults and not editor.row and message == "" then message = SuppliesRestocker.BagWarning() end
    panel.status:SetText(message)
    panel.status:SetShown(editor.row ~= nil or message ~= "")
    panel.search:SetEnabled(not supplyDrag and not busy)
    local active = SuppliesRestocker.ActiveSupply()
    -- Show the order again on click if the player scrolled away while it was ready.
    if not supplyDrag and not panel.keepScroll and not editor.row and active and (active ~= panel.followedSupply or (busy and not panel.wasBusy)) then
        local position = SuppliesRestocker.Find(active.itemID)
        if position and (position <= supplyOffset or position > supplyOffset + visibleRows) and not draggingTarget() then
            supplyOffset = position - 1
        end
    end
    panel.followedSupply, panel.wasBusy = active, busy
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
    local previewRow
    for index, row in ipairs(panel.rows) do
        local item = not showingResults and supplies[supplyOffset + index] or nil
        renderItem(row, item)
        local selected = item ~= nil and item == active
        local purchasing = selected and busy == true
        row.dragHighlight:SetShown(supplyDrag ~= nil and item == supplyDrag.item)
        row.highlight:SetShown(purchasing)
        row.marker:SetShown(purchasing)
        if item then
            local _, pending, missing = SuppliesRestocker.Counts(item)
            local delivery = SuppliesRestockerDB.mail[item.itemID]
            local order = SuppliesRestocker.orders[item.itemID]
            local priced = missing > 0 and order and order.missing == missing
            if purchasing then
                row.order:SetText(delivery and delivery.unconfirmed and "Awaiting receipt…" or "Checking price…")
            elseif priced then
                row.order:SetText(C_CurrencyInfo.GetCoinTextureString(order.displayedCost))
            elseif delivery and delivery.unconfirmed then
                row.order:SetText("Check mail")
            elseif item.stacks == 0 then
                row.order:SetText("Paused")
            elseif not row.stackSize then
                row.order:SetText("No stack size")
            elseif pending > 0 and missing == 0 then
                row.order:SetText("|cff81dc94Purchased|r")
            elseif missing == 0 then
                row.order:SetText("|cff81dc94Stocked|r")
            elseif SuppliesRestocker.Unavailable(item.itemID) then
                row.order:SetText("Unavailable")
            else
                row.order:SetText("")
            end
            row.delivery.item = item
            row.delivery:SetShown(pending > 0)
            row.uncertain:SetShown(delivery ~= nil and delivery.unconfirmed ~= nil and not purchasing)
            if GameTooltip:IsOwned(row.delivery) then showDelivery(row.delivery) end
            if not row.stackSize and item.stacks ~= 0 then
                row.missing:SetText("–")
            elseif priced and order.partial then
                row.missing:SetText(string.format("%d/%d", order.quantity, missing))
            else
                row.missing:SetText(missing > 0 and missing or "|cff70cf85–|r")
            end
            renderStacks(row, busy or supplyDrag ~= nil)
            if row.previewTarget then previewRow = row end
            row.remove:SetEnabled(not supplyDrag and not busy)
        end
    end
    if editor.row then
        previewQuantity(editor)
    else
        showTotal(previewRow and previewRow.item, previewRow and previewRow.previewTarget)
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
    panel.query = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
    panel.query:SetPoint("TOPLEFT", 421, -14)
    panel.query:SetSize(241, 24)
    panel.query:SetAutoFocus(false)
    panel.query:SetMaxLetters(60)
    local function search()
        local text = strtrim(panel.query:GetText())
        if supplyDrag or SuppliesRestocker.Busy() or text == "" then return end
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
    for _, column in ipairs({{"Item", 20, 210}, {"Need", 258, 64}, {"Cost", 322, 120},
        {"Stacks", 14 + trackLeft, trackWidth}, {"Target", 14 + targetLeft, targetWidth}}) do
        local heading = label(panel, "GameFontNormalSmall", column[2], 56, column[3], column[1] == "Item" and "LEFT" or "CENTER")
        heading:SetText(column[1])
        table.insert(panel.headings, heading)
    end
    panel.matches, panel.rows = {}, {}
    panel.targetEditor = targetEditor()
    for index = 1, visibleRows do
        panel.matches[index] = resultRow(index)
        panel.rows[index] = supplyRow(index)
        panel.rows[index].index = index
    end
    panel:EnableMouseWheel(true)
    panel:SetScript("OnMouseWheel", function(_, delta)
        if showingResults then
            resultOffset = clampOffset(resultOffset - delta, #SuppliesRestocker.results)
        else
            if draggingTarget() then return end
            supplyOffset = clampOffset(supplyOffset - delta, #SuppliesRestockerDB.supplies)
        end
        SuppliesRestocker.Render()
    end)
    panel.range = label(panel, "GameFontHighlightSmall", 209, 21, 176, "RIGHT")
    local footerTop = listTop + visibleRows * rowHeight + 9
    panel.footer = stripe(panel, 14, footerTop, 752, footerHeight, 0.14)
    panel.purchase = button(panel, "Stock Up", 596, footerTop + 8, 160, SuppliesRestocker.Click)
    panel.purchase:SetSize(160, 30)
    panel.purchase:SetScript("OnEnter", showPriceLimit)
    panel.purchase:SetScript("OnLeave", hideTooltip)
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
        cancelSupplyDrag()
        closeEditor()
        SuppliesRestocker.CancelStackRequests()
        SuppliesRestocker.Close()
        SuppliesRestocker.Render()
    end)
    tabs:CreateTab(addonName, panel, "Supplies")
    local function leaveNative()
        nativeOrder = nil
    end
    AuctionHouseFrame.CommoditiesBuyFrame:HookScript("OnHide", leaveNative)
    AuctionHouseFrame.ItemBuyFrame:HookScript("OnHide", leaveNative)
    -- Only observe a confirmed buyout for the bottle selected in Blizzard's Buy tab.
    hooksecurefunc(C_AuctionHouse, "PlaceBid", function(auctionID, amount)
        if not nativeOrder or not nativeOrder.bottlePrice or nativeOrder.native or not reviewing(nativeOrder) then return end
        local frame = AuctionHouseFrame.ItemBuyFrame
        if auctionID == frame.auctionID and amount > 0 and amount == frame:GetBuyoutAmount() then
            SuppliesRestocker.NativeSubmitted(nativeOrder, 1, auctionID, amount)
        end
    end)
    hooksecurefunc(C_AuctionHouse, "ConfirmCommoditiesPurchase", function(itemID, quantity)
        if nativeOrder and not nativeOrder.bottlePrice and not nativeOrder.native and nativeOrder.supply.itemID == itemID and reviewing(nativeOrder) then
            SuppliesRestocker.NativeSubmitted(nativeOrder, quantity)
        end
    end)
end

local events = CreateFrame("Frame")
for _, event in ipairs({
    "PLAYER_LOGIN", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "BAG_UPDATE_DELAYED", "ITEM_DATA_LOAD_RESULT", "MAIL_SHOW", "MAIL_CLOSED",
    "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED", "AUCTION_HOUSE_BROWSE_FAILURE",
    "COMMODITY_SEARCH_RESULTS_UPDATED", "COMMODITY_SEARCH_RESULTS_ADDED", "COMMODITY_PRICE_UPDATED",
    "ITEM_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_ADDED", "AUCTION_HOUSE_PURCHASE_COMPLETED",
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
        if SuppliesRestocker.Visible() then SuppliesRestocker.Recalculate() end
    elseif event == "ITEM_DATA_LOAD_RESULT" then
        SuppliesRestocker.ItemLoaded(...)
    else
        SuppliesRestocker.MarketEvent(event, ...)
    end
end)
