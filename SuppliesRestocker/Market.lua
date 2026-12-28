local addonName, SuppliesRestocker = ...
local auctionHouse = C_AuctionHouse
local cheapestFirst = {{sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false}}
local cheapestBuyoutFirst = {{sortOrder = Enum.AuctionHouseSortOrder.Buyout, reverseSort = false}}
local current, snapshot, totalCost
local snapshotLifetime = 10 * 60
local completedOrders = 0
local priceTolerance = 20
SuppliesRestocker.results = {}
SuppliesRestocker.status = ""
SuppliesRestocker.orders = {}

local function clearOrders()
    SuppliesRestocker.orders = {}
    totalCost = nil
    snapshot = nil
    completedOrders = 0
end

function SuppliesRestocker.Busy()
    return current and (current.phase == "quoting" or current.phase == "submitted")
end

function SuppliesRestocker.Ready()
    return current and current.phase == "ready"
end

function SuppliesRestocker.Progress()
    if SuppliesRestocker.Ready() then return completedOrders + 1, completedOrders + current.remainingOrders end
end

function SuppliesRestocker.Unavailable(itemID)
    local levels = snapshot and snapshot.listings[itemID]
    return levels and #levels == 0
end

-- Price discovery visits every item. Only point at the order the player can
-- act on, and keep it selected until the purchase has a matching receipt.
function SuppliesRestocker.ActiveSupply()
    if current and (SuppliesRestocker.Ready() or SuppliesRestocker.Busy() or current.phase == "waiting") then
        return current.supply
    end
end

function SuppliesRestocker.Checking()
    return current and not SuppliesRestocker.Busy() and not SuppliesRestocker.Ready()
end

local function status(message)
    SuppliesRestocker.status = message
    SuppliesRestocker.Render()
end

local function stop(message)
    local cancel = current and current.phase == "quoting"
    if current and current.attempt then current.attempt.outcome = message ~= "" and message or "Closed" end
    current = nil
    clearOrders()
    if cancel then auctionHouse.CancelCommoditiesPurchase() end
    status(message)
end

function SuppliesRestocker.Close()
    if current and current.phase == "submitted" then return end
    stop("")
end

local function changePhase(request, phase, message)
    current = request
    request.phase = phase
    request.step = (request.step or 0) + 1
    local step = request.step
    status(message)
    if phase == "ready" then return end
    C_Timer.After(15, function()
        if current ~= request or request.step ~= step then return end
        if phase == "submitted" then
            stop("No receipt. Check auction mail before clearing the held quantity.")
        elseif phase == "quoting" then
            stop("No live price received. No order submitted.")
        elseif request.words and #SuppliesRestocker.results > 0 then
            stop("Showing known items. Live search timed out.")
        elseif phase == "waiting" or phase == "loading" or phase == "browseWait" or phase == "more" then
            stop("Auction house still busy or item data missing. Try again.")
        else
            stop("Search timed out. Try again.")
        end
    end)
end

local function whenAvailable(request, action)
    local step = request.step
    local function check()
        if current ~= request or request.step ~= step then return end
        if auctionHouse.IsThrottledMessageSystemReady() then
            action()
        else
            C_Timer.After(0.2, check)
        end
    end
    check()
end

local function showMatches(request)
    local matches, seen = {}, {}
    local function include(itemID, name, icon)
        if seen[itemID] or not name or name == "" then return end
        local lowerName = name:lower()
        if SuppliesRestocker.weaponOils[itemID] then lowerName = lowerName .. " weapon oils" end
        for _, word in ipairs(request.words) do
            if not lowerName:find(word, 1, true) then return end
        end
        seen[itemID] = true
        table.insert(matches, {itemID = itemID, name = name, icon = icon})
    end

    local names, loading = SuppliesRestocker.CatalogNames()
    for itemID, name in pairs(names) do include(itemID, name) end
    for _, supply in ipairs(SuppliesRestockerDB.supplies) do include(supply.itemID, supply.name) end
    for _, key in ipairs(request.keys) do
        local info = auctionHouse.GetItemKeyInfo(key)
        if not info or not info.itemName or info.itemName == "" then
            loading = true
        elseif info.isCommodity or SuppliesRestocker.weaponOils[key.itemID] then
            include(key.itemID, info.itemName, info.iconFileID)
        end
    end
    table.sort(matches, function(left, right) return left.name < right.name end)
    SuppliesRestocker.results = matches
    if request.pollCount >= 40 then loading = false end
    if request.complete and not loading then
        if request.failed then
            stop(#matches > 0 and "Showing known items. Live search failed." or "Live search failed. Try again.")
        else
            stop(#matches > 0 and "" or "No matching supplies. Try fewer words.")
        end
    else
        status(#matches > 0 and "" or "Looking for " .. request.text .. "…")
        if loading and not request.polling then
            request.polling = true
            C_Timer.After(0.15, function()
                request.polling = false
                request.pollCount = request.pollCount + 1
                if current == request then showMatches(request) end
            end)
        end
    end
end

-- A browse update can also come from a previous price check. Keep listening
-- briefly for the actual search response, and merge late pages by item ID.
local function finishBrowse(request)
    local page = request.page
    C_Timer.After(#request.keys == 0 and 2 or 0.6, function()
        if current ~= request or request.page ~= page then return end
        request.complete = true
        showMatches(request)
    end)
end

function SuppliesRestocker.Search(text)
    if SuppliesRestocker.Busy() or not SuppliesRestocker.Visible() then return end
    text = strtrim(text):gsub("%s+", " ")
    if text == "" then return end
    clearOrders()
    SuppliesRestocker.results = {}
    local request = {text = text, words = {}, keys = {}, seen = {}, pollCount = 0, page = 0}
    for word in text:lower():gmatch("%S+") do table.insert(request.words, word) end
    changePhase(request, "browseWait", "Looking for " .. text .. "…")
    showMatches(request)
    whenAvailable(request, function()
        changePhase(request, "browsing", SuppliesRestocker.status)
        auctionHouse.SendBrowseQuery({searchString = text, sorts = {}, filters = {}})
    end)
end

local function browsePage(request, results)
    request.page = request.page + 1
    request.complete = false
    for _, result in ipairs(results) do
        local key = result.itemKey
        if key.itemID > 0 and not request.seen[key.itemID] then
            request.seen[key.itemID] = true
            table.insert(request.keys, key)
        end
    end
    showMatches(request)
    if auctionHouse.HasFullBrowseResults() then
        finishBrowse(request)
    else
        changePhase(request, "browseWait", "Reading more matches…")
        whenAvailable(request, function()
            changePhase(request, "browsing", SuppliesRestocker.status)
            auctionHouse.RequestMoreBrowseResults()
        end)
    end
end

-- Only price the units missing now. The stored tiers cover the entire list,
-- independently of the targets or bag counts at the time of the scan.
local function priceOrder(supply, levels, missing)
    local quantity, total = 0, 0
    for _, level in ipairs(levels) do
        local amount = math.min(missing - quantity, level.quantity)
        quantity = quantity + amount
        total = total + level.unitPrice * amount
        if quantity == missing then break end
    end
    if quantity == 0 then return end
    return {
        supply = supply, missing = missing, quantity = quantity, partial = quantity < missing,
        bottlePrice = levels[1].auctionID and levels[1].unitPrice,
        displayedCost = total, maximum = total + math.floor(total * priceTolerance / 100),
    }
end

-- Typing and dragging preview the footer total without changing the order or its limit.
function SuppliesRestocker.TotalCost(supply, previewTarget)
    if not totalCost or not supply then return totalCost end
    local delivery = SuppliesRestockerDB.mail[supply.itemID]
    if delivery and delivery.unconfirmed then return totalCost end
    local _, _, missing = SuppliesRestocker.Counts(supply, previewTarget)
    local order = SuppliesRestocker.orders[supply.itemID]
    local preview = missing > 0 and priceOrder(supply, snapshot.listings[supply.itemID], missing)
    return totalCost - (order and order.displayedCost or 0) + (preview and preview.displayedCost or 0)
end

-- Recalculate locally on target changes, bag changes and receipts. This path
-- cannot start a scan, even if the snapshot ages past ten minutes while open.
function SuppliesRestocker.Recalculate()
    if not snapshot or SuppliesRestocker.Busy() or (current and current.phase == "opening") or not SuppliesRestocker.Visible() then
        SuppliesRestocker.Render()
        return
    end
    local short, cost, remainingOrders = 0, 0, 0
    local uncertain, firstOrder
    SuppliesRestocker.orders = {}
    for _, supply in ipairs(SuppliesRestockerDB.supplies) do
        local itemID = supply.itemID
        local delivery = SuppliesRestockerDB.mail[itemID]
        local missing = SuppliesRestocker.Missing(supply)
        if delivery and delivery.unconfirmed then
            uncertain = true
        elseif missing > 0 then
            short = short + 1
            local levels = snapshot.listings[itemID]
            local order = levels and priceOrder(supply, levels, missing)
            if order then
                SuppliesRestocker.orders[itemID] = order
                firstOrder = firstOrder or order
                cost = cost + order.displayedCost
                remainingOrders = remainingOrders + 1
            end
        end
    end
    if current and current.scanning then
        SuppliesRestocker.Render()
        return
    end
    current = nil
    totalCost = cost
    if firstOrder then
        firstOrder.remainingOrders = remainingOrders
        changePhase(firstOrder, "ready", "")
    elseif #SuppliesRestockerDB.supplies == 0 then
        status("Find an item to start your supply list.")
    elseif uncertain then
        status("Check your mail for orders marked ?. Right-click the mailbox icon to correct the count.")
    elseif short > 0 then
        status(string.format("%d %s unavailable. Click Stock Up to check again.", short, short == 1 and "item" or "items"))
    else
        status("")
    end
end

local scanNext

local function search(request)
    whenAvailable(request, function()
        local info = auctionHouse.GetItemKeyInfo(request.key)
        if not info then
            C_Timer.After(0.25, function()
                if current == request and request.phase == "loading" then search(request) end
            end)
        elseif not info.isCommodity and not SuppliesRestocker.weaponOils[request.supply.itemID] then
            snapshot.listings[request.supply.itemID] = {}
            scanNext()
        else
            request.individual = not info.isCommodity
            changePhase(request, "searching", "Checking " .. request.supply.name .. "…")
            auctionHouse.SendSearchQuery(request.key, request.individual and cheapestBuyoutFirst or cheapestFirst, false)
        end
    end)
end

scanNext = function()
    for _, supply in ipairs(SuppliesRestockerDB.supplies) do
        if not snapshot.listings[supply.itemID] then
            local request = {scanning = true, supply = supply, key = auctionHouse.MakeItemKey(supply.itemID)}
            changePhase(request, "loading", "Checking " .. supply.name .. "…")
            SuppliesRestocker.Recalculate()
            search(request)
            return
        end
    end
    -- Publish only complete scans. Adding one item must not extend the
    -- lifetime of prices copied from a previous scan.
    snapshot.scannedAt = snapshot.scannedAt or GetServerTime()
    SuppliesRestockerDB.marketSnapshot = snapshot
    current = nil
    SuppliesRestocker.Recalculate()
end

function SuppliesRestocker.Prepare(forceScan, returningOrder)
    if SuppliesRestocker.Busy() or not SuppliesRestocker.Visible() then return end
    clearOrders()
    if returningOrder then
        completedOrders = returningOrder.completedOrders
        if SuppliesRestocker.Missing(returningOrder.supply) == 0 or returningOrder.quantity >= returningOrder.attempt.quantity then
            completedOrders = completedOrders + 1
        end
    end
    snapshot = {listings = {}}
    local saved = SuppliesRestockerDB.marketSnapshot
    local age = saved and saved.listings and saved.scannedAt and GetServerTime() - saved.scannedAt
    if not forceScan and age and age >= 0 and age <= snapshotLifetime then
        for _, supply in ipairs(SuppliesRestockerDB.supplies) do
            local levels = saved.listings[supply.itemID]
            if levels then
                snapshot.listings[supply.itemID] = levels
                snapshot.scannedAt = saved.scannedAt
            end
        end
    end
    scanNext()
end

local function readOffers(request)
    local itemID = request.supply.itemID
    local key = request.individual and request.key or itemID
    local hasFullResults = request.individual and auctionHouse.HasFullItemSearchResults or auctionHouse.HasFullCommoditySearchResults
    local requestMore = request.individual and auctionHouse.RequestMoreItemSearchResults or auctionHouse.RequestMoreCommoditySearchResults
    local resultCount = request.individual and auctionHouse.GetNumItemSearchResults or auctionHouse.GetNumCommoditySearchResults
    local resultInfo = request.individual and auctionHouse.GetItemSearchResultInfo or auctionHouse.GetCommoditySearchResultInfo
    -- Results accumulate across pages. Read the final set once, including
    -- the tiers needed if a stocked or paused item is raised later.
    if not hasFullResults(key) then
        changePhase(request, "more", "Reading more listings for " .. request.supply.name .. "…")
        whenAvailable(request, function()
            changePhase(request, "searching", SuppliesRestocker.status)
            requestMore(key)
        end)
        return
    end
    local levels = {}
    for index = 1, resultCount(key) do
        local offer = resultInfo(key, index)
        local offeredItemID = offer and (offer.itemID or (offer.itemKey and offer.itemKey.itemID))
        if offeredItemID ~= itemID then
            stop("Incomplete listing data. Check again.")
            return
        end
        local owned = offer.numOwnerItems or 0
        if request.individual then
            if not offer.containsAccountItem and not offer.containsOwnerItem and offer.quantity == 1 and offer.buyoutAmount and offer.buyoutAmount > 0 then
                table.insert(levels, {auctionID = offer.auctionID, quantity = 1, unitPrice = offer.buyoutAmount})
            end
        elseif not offer.containsAccountItem and (not offer.containsOwnerItem or owned > 0) and offer.unitPrice > 0 then
            local available = offer.quantity - owned
            if available > 0 then
                table.insert(levels, {quantity = available, unitPrice = offer.unitPrice})
            end
        end
    end
    snapshot.listings[itemID] = levels
    scanNext()
end

-- Deduct the selected bottle by auction ID and commodities cheapest first.
local function consumeListings(itemID, quantity, auctionID)
    local saved = SuppliesRestockerDB.marketSnapshot
    local levels = saved and saved.listings[itemID]
    if not levels then return end
    if auctionID then
        for index, listing in ipairs(levels) do
            if listing.auctionID == auctionID then
                table.remove(levels, index)
                break
            end
        end
        return
    end
    while quantity > 0 and levels[1] do
        local level = levels[1]
        local taken = math.min(level.quantity, quantity)
        level.quantity = level.quantity - taken
        quantity = quantity - taken
        if level.quantity == 0 then table.remove(levels, 1) end
    end
end

local coins = C_CurrencyInfo.GetCoinTextureString

function SuppliesRestocker.PriceWarning(order, total)
    return string.format("|cffff8066%s exceeds the %d%% price limit. Nothing purchased.|r\nShown %s    Quoted %s    Limit %s",
        order.supply.name, priceTolerance, coins(order.displayedCost), coins(total), coins(order.maximum))
end

function SuppliesRestocker.NextOrderIsBottle()
    return SuppliesRestocker.Ready() and current.bottlePrice ~= nil
end

function SuppliesRestocker.PriceLimitHint()
    if not SuppliesRestocker.Ready() then return end
    if current.bottlePrice then
        return string.format("Review %s in Buy. Choose and confirm one bottle at a time. Check its price and remaining charges.", current.supply.name)
    end
    return string.format("Up to %s for %d × %s (%d%% above Cost).",
        coins(current.maximum), current.quantity, current.supply.name, priceTolerance)
end

local function validOrder(order, total)
    return SuppliesRestocker.Visible() and not InCombatLockdown() and SuppliesRestocker.Missing(order.supply) == order.missing
        and total and total > 0 and total <= order.maximum and total <= GetMoney()
end

-- Only a real click calls StartCommoditiesPurchase. No timer or receipt starts the next purchase.
function SuppliesRestocker.Click()
    if SuppliesRestocker.Busy() or SuppliesRestocker.Checking() then return end
    if not SuppliesRestocker.Ready() then
        for _, supply in ipairs(SuppliesRestockerDB.supplies) do
            local delivery = SuppliesRestockerDB.mail[supply.itemID]
            if SuppliesRestocker.Missing(supply) > 0 and not (delivery and delivery.unconfirmed) then
                SuppliesRestocker.Prepare(true)
                return
            end
        end
        return
    end
    local order = current
    if not validOrder(order, order.bottlePrice or order.displayedCost) then
        stop("Check your gold, bag quantities and combat status. Nothing purchased.")
        return
    end
    if not auctionHouse.IsThrottledMessageSystemReady() then
        changePhase(order, "waiting", "Auction house busy. Click again when ready.")
        whenAvailable(order, function() changePhase(order, "ready", "") end)
        return
    end
    order.attempt = {
        itemID = order.supply.itemID, name = order.supply.name, quantity = order.quantity,
        displayedCost = order.displayedCost, outcome = "Requesting price", events = {},
    }
    SuppliesRestockerDB.lastAttempt = order.attempt
    order.completedOrders = completedOrders
    if order.bottlePrice then
        order.attempt.unitPrice = order.bottlePrice
        SuppliesRestocker.OpenNative(order)
        return
    end
    -- Request the displayed unit price. Check the live order total against the limit.
    local unitPrice = AuctionHouseUtil.SanitizeAuctionHousePrice(order.displayedCost / order.quantity)
    order.attempt.unitPrice, order.attempt.maximum = unitPrice, order.maximum
    if SuppliesRestocker.useNativeBuy then
        SuppliesRestocker.OpenNative(order)
        return
    end

    -- Record enough state for synchronous events, but keep the original button
    -- enabled and avoid dispatching widget scripts until the click is consumed.
    order.phase = "quoting"
    auctionHouse.StartCommoditiesPurchase(order.supply.itemID, order.quantity, unitPrice)
    if current == order and order.phase == "quoting" then
        changePhase(order, "quoting", "Checking the live total for " .. order.supply.name .. "…")
    end
end

local function awaitReceipt(order)
    SuppliesRestocker.Hold(order)
    SuppliesRestocker.orders[order.supply.itemID] = nil
    order.attempt.outcome = "Submitted"
    changePhase(order, "submitted", "Waiting for a receipt for " .. order.supply.name .. "…")
end

function SuppliesRestocker.NativeSubmitted(order, quantity, auctionID, buyout)
    if current or SuppliesRestocker.Visible() or not quantity or quantity < 1 then return end
    order.native = true
    order.quantity = quantity
    order.attempt.nativeQuantity = quantity
    order.attempt.auctionID, order.attempt.buyout = auctionID, buyout
    awaitReceipt(order)
end

local function confirm(order)
    if current ~= order or order.phase ~= "quoting" then return end
    if not validOrder(order, order.total) or auctionHouse.GetQuoteDurationRemaining() <= 0 then
        stop("Quote expired or order changed. Nothing purchased.")
        return
    end
    awaitReceipt(order)
    auctionHouse.ConfirmCommoditiesPurchase(order.supply.itemID, order.quantity)
end

function SuppliesRestocker.MarketEvent(event, first, second)
    local request = current
    if request and request.attempt then
        local events = request.attempt.events
        if #events < 24 then table.insert(events, event) end
    end
    if event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
        if first == addonName and request and request.attempt then
            request.attempt.blockedAction = second
            if request.phase == "quoting" and type(second) == "string" and second:find("StartCommoditiesPurchase", 1, true) then
                -- Never retry a blocked purchase. Let the player review it in Blizzard's Buy tab.
                SuppliesRestocker.useNativeBuy = true
                request.phase = "opening"
                C_Timer.After(0, function()
                    if current == request and request.phase == "opening" then SuppliesRestocker.OpenNative(request) end
                end)
            end
        end
        return
    end
    if event == "AUCTION_HOUSE_PURCHASE_COMPLETED" then
        for itemID, delivery in pairs(SuppliesRestockerDB.mail) do
            if first and delivery.auctionID == first and SuppliesRestocker.Receipt(itemID, 1, false, first) then
                consumeListings(itemID, 1, first)
                local attempt = SuppliesRestockerDB.lastAttempt
                if attempt and attempt.auctionID == first then attempt.outcome = "Purchased" end
                if request and request.attempt and request.attempt.auctionID == first then
                    current = nil
                    SuppliesRestocker.ReturnFromNative(request)
                end
                SuppliesRestocker.Recalculate()
                break
            end
        end
        return
    end
    if event == "AUCTION_HOUSE_SHOW_COMMODITY_WON_NOTIFICATION" and request and not request.bottlePrice and request.phase == "submitted"
        and first == request.supply.name and second == request.quantity then
        event, first = "COMMODITY_PURCHASED", request.supply.itemID
    end
    if event == "COMMODITY_PURCHASED" then
        if not SuppliesRestocker.Receipt(first, second, false) then return end
        consumeListings(first, second)
        local attempt = SuppliesRestockerDB.lastAttempt
        if attempt and attempt.itemID == first and attempt.quantity == second then
            attempt.outcome = "Purchased"
            if not attempt.nativeQuantity and attempt.quotedTotal and attempt.displayedCost and attempt.quotedTotal > attempt.displayedCost then
                DEFAULT_CHAT_FRAME:AddMessage(string.format("|cffffcc66Supplies Restocker paid %s for %d × %s. Shown %s. Limit %s.|r",
                    coins(attempt.quotedTotal), second, attempt.name, coins(attempt.displayedCost), coins(attempt.maximum)))
            end
        end
        if request and request.phase == "submitted" and request.supply.itemID == first and request.quantity == second then
            completedOrders = completedOrders + 1
            current = nil
            SuppliesRestocker.Recalculate()
            if request.native then SuppliesRestocker.ReturnFromNative(request) end
        else
            SuppliesRestocker.Recalculate()
        end
        return
    end
    if not request then return end
    local phase = request.phase
    if phase == "submitted" then
        if request.bottlePrice then
            if event == "AUCTION_HOUSE_SHOW_ERROR" then stop("Check auction mail before clearing the held quantity.") end
        elseif event == "COMMODITY_PURCHASE_FAILED" then
            SuppliesRestocker.Receipt(request.supply.itemID, request.quantity, true)
            stop("Purchase failed. Check current listings again.")
        end
    elseif phase == "browsing" and event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then
        browsePage(request, auctionHouse.GetBrowseResults())
    elseif phase == "browsing" and event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
        browsePage(request, first)
    elseif phase == "browsing" and event == "AUCTION_HOUSE_BROWSE_FAILURE" then
        request.failed = true
        request.complete = true
        showMatches(request)
    elseif phase == "searching" and request.individual and (event == "ITEM_SEARCH_RESULTS_UPDATED" or event == "ITEM_SEARCH_RESULTS_ADDED")
        and first.itemID == request.key.itemID and first.itemLevel == request.key.itemLevel and first.itemSuffix == request.key.itemSuffix then
        readOffers(request)
    elseif phase == "searching" and not request.individual and first == request.supply.itemID
        and (event == "COMMODITY_SEARCH_RESULTS_UPDATED" or event == "COMMODITY_SEARCH_RESULTS_ADDED") then
        readOffers(request)
    elseif phase == "quoting" and event == "COMMODITY_PRICE_UPDATED" then
        request.attempt.quotedTotal = second
        request.attempt.readyAtQuote = auctionHouse.IsThrottledMessageSystemReady()
        if second and second > request.maximum then
            stop(SuppliesRestocker.PriceWarning(request, second))
        elseif second and second > GetMoney() then
            stop("Not enough gold for the live price. Nothing purchased.")
        elseif not first or first <= 0 or not validOrder(request, second) then
            stop("Invalid quote or order changed. Nothing purchased.")
        else
            request.total = second
            -- A live quote authorizes confirmation even if search traffic is
            -- throttled. Let the price event finish before reading its lifetime.
            C_Timer.After(0, function() confirm(request) end)
        end
    elseif phase == "quoting" and (event == "COMMODITY_PRICE_UNAVAILABLE" or event == "COMMODITY_PURCHASE_FAILED") then
        stop("Offer unavailable. Check current listings again.")
    elseif phase ~= "ready" and (event == "AUCTION_HOUSE_SHOW_ERROR" or event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED") then
        stop("Auction house request failed. Try again.")
    end
end
