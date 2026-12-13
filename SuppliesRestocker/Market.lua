local addonName, SuppliesRestocker = ...
local auctionHouse = C_AuctionHouse
local cheapestFirst = {{sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false}}
local current, unavailable = nil, {}
local completedOrders = 0
local priceTolerance = 20
SuppliesRestocker.results = {}
SuppliesRestocker.status = ""
SuppliesRestocker.orders = {}
SuppliesRestocker.estimate = ""

local function clearOrders()
    SuppliesRestocker.orders = {}
    SuppliesRestocker.estimate = ""
    unavailable = {}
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
    return unavailable[itemID]
end

-- Price discovery visits every item. Only point at the order the player can
-- act on, and keep it selected until the purchase has a matching receipt.
function SuppliesRestocker.ActiveSupply()
    if current and (SuppliesRestocker.Ready() or SuppliesRestocker.Busy() or current.phase == "waiting" or current.refreshingNext) then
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
        elseif info.isCommodity then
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

local nextSupply

local function markUnavailable(request)
    SuppliesRestocker.orders[request.supply.itemID] = nil
    unavailable[request.supply.itemID] = true
    nextSupply(request.refreshingNext)
end

local function search(request)
    whenAvailable(request, function()
        local info = auctionHouse.GetItemKeyInfo(request.key)
        if not info then
            C_Timer.After(0.25, function()
                if current == request and request.phase == "loading" then search(request) end
            end)
        elseif not info.isCommodity then
            markUnavailable(request)
        else
            changePhase(request, "searching", "Checking " .. request.supply.name .. "…")
            auctionHouse.SendSearchQuery(request.key, cheapestFirst, false)
        end
    end)
end

-- The final search results can arrive before the auction house accepts a
-- purchase. Only enable the button here. A fresh click starts each order.
local function prepareClick(order)
    if auctionHouse.IsThrottledMessageSystemReady() then
        changePhase(order, "ready", "")
    else
        changePhase(order, "waiting", "")
        whenAvailable(order, function() changePhase(order, "ready", "") end)
    end
end

nextSupply = function(refreshNext)
    current = nil
    SuppliesRestocker.estimate = ""
    if not SuppliesRestocker.Visible() then
        SuppliesRestocker.Render()
        return
    end
    local short = 0
    local uncertain = false
    local firstOrder
    local cost, remainingOrders = 0, 0
    for _, supply in ipairs(SuppliesRestockerDB.supplies) do
        local delivery = SuppliesRestockerDB.mail[supply.itemID]
        local missing = SuppliesRestocker.Missing(supply)
        if delivery and delivery.unconfirmed then
            uncertain = true
        elseif missing > 0 then
            short = short + 1
            local order = SuppliesRestocker.orders[supply.itemID]
            if order and order.missing == missing then
                firstOrder = firstOrder or order
                cost = cost + order.displayedCost
                remainingOrders = remainingOrders + 1
            elseif not unavailable[supply.itemID] then
                local request = {supply = supply, key = auctionHouse.MakeItemKey(supply.itemID)}
                changePhase(request, "loading", "Checking " .. supply.name .. "…")
                search(request)
                return
            end
        end
    end
    if firstOrder then
        -- The opening scan already priced this row. Only refresh the next
        -- order after a purchase receipt. Each click still gets a live quote.
        if refreshNext then
            SuppliesRestocker.orders[firstOrder.supply.itemID] = nil
            local request = {supply = firstOrder.supply, key = firstOrder.key, refreshingNext = true}
            changePhase(request, "loading", "Refreshing " .. firstOrder.supply.name .. "…")
            search(request)
            return
        end
        SuppliesRestocker.estimate = "Total " .. C_CurrencyInfo.GetCoinTextureString(cost)
        firstOrder.remainingOrders = remainingOrders
        prepareClick(firstOrder)
    elseif #SuppliesRestockerDB.supplies == 0 then
        status("Find an item to start your supply list.")
    elseif uncertain then
        status("Check auction mail for orders marked ?. Right-click an incorrect Ordered count to reset it.")
    elseif short > 0 then
        status(string.format("%d %s unavailable. Click Stock Up to check again.", short, short == 1 and "item" or "items"))
    else
        status("")
    end
end

function SuppliesRestocker.Prepare()
    if SuppliesRestocker.Busy() then return end
    clearOrders()
    nextSupply()
end

-- Reuse the eligible price tiers from this visit, including tiers beyond the
-- original target. A partial page can only price quantities it actually covers.
local function priceOrder(order, missing)
    local quantity, total = 0, 0
    for _, level in ipairs(order.levels) do
        local amount = math.min(missing - quantity, level.quantity)
        quantity = quantity + amount
        total = total + level.unitPrice * amount
        if quantity == missing then break end
    end
    if quantity < missing and not order.complete then return false end
    order.quantity, order.displayedCost, order.missing = quantity, total, missing
    -- Apply the allowance once to the entire row and round down to whole copper.
    order.maximum = total + math.floor(total * priceTolerance / 100)
    order.partial = quantity < missing
    return true
end

local function scheduleUpdate()
    local request = {phase = "editing"}
    current = request
    SuppliesRestocker.estimate = ""
    status("Updating targets…")
    C_Timer.After(0.45, function()
        if current == request then nextSupply() end
    end)
end

function SuppliesRestocker.Changed()
    if SuppliesRestocker.Busy() then return end
    clearOrders()
    scheduleUpdate()
end

function SuppliesRestocker.TargetChanged(supply)
    if SuppliesRestocker.Busy() then return end
    local itemID = supply.itemID
    local order = SuppliesRestocker.orders[itemID]
    local missing = SuppliesRestocker.Missing(supply)
    local priced = order and priceOrder(order, missing)
    if not priced then unavailable[itemID] = nil end

    -- A search in progress reads the latest target when its results arrive.
    if current and (current.phase == "loading" or current.phase == "searching" or current.phase == "more") then
        SuppliesRestocker.Render()
        return
    end

    -- Wait for the drag to settle if we need deeper listings or the
    -- player is changing the next purchase.
    local active = SuppliesRestocker.ActiveSupply()
    if active and priced and (missing > 0 or active ~= supply) then
        nextSupply()
    else
        scheduleUpdate()
    end
end

function SuppliesRestocker.BagsChanged()
    if SuppliesRestocker.Ready() then
        for _, supply in ipairs(SuppliesRestockerDB.supplies) do
            local order = SuppliesRestocker.orders[supply.itemID]
            local delivery = SuppliesRestockerDB.mail[supply.itemID]
            if not (delivery and delivery.unconfirmed) and not unavailable[supply.itemID] and SuppliesRestocker.Missing(supply) ~= (order and order.missing or 0) then
                SuppliesRestocker.Changed()
                return
            end
        end
    end
    SuppliesRestocker.Render()
end

local function readOffers(request)
    local supply = request.supply
    local itemID = supply.itemID
    local missing = SuppliesRestocker.Missing(supply)
    if missing == 0 then nextSupply(request.refreshingNext) return end
    request.levels = {}
    -- The native buy search groups sellers at each price, including our own units.
    for index = 1, auctionHouse.GetNumCommoditySearchResults(itemID) do
        local offer = auctionHouse.GetCommoditySearchResultInfo(itemID, index)
        if not offer or offer.itemID ~= itemID then
            stop("Incomplete listing data. Check again.")
            return
        end
        local owned = offer.numOwnerItems or 0
        if not offer.containsAccountItem and (not offer.containsOwnerItem or owned > 0) and offer.unitPrice > 0 then
            local available = offer.quantity - owned
            if available > 0 then
                table.insert(request.levels, {quantity = available, unitPrice = offer.unitPrice})
            end
        end
    end
    request.complete = auctionHouse.HasFullCommoditySearchResults(itemID)
    if not priceOrder(request, missing) then
        changePhase(request, "more", "Reading more listings for " .. supply.name .. "…")
        whenAvailable(request, function()
            changePhase(request, "searching", SuppliesRestocker.status)
            auctionHouse.RequestMoreCommoditySearchResults(itemID)
        end)
    elseif request.quantity == 0 then
        markUnavailable(request)
    else
        SuppliesRestocker.orders[itemID] = request
        nextSupply()
    end
end

local coins = C_CurrencyInfo.GetCoinTextureString

function SuppliesRestocker.PriceWarning(order, total)
    return string.format("|cffff8066%s exceeds the %d%% price limit. Nothing purchased.|r\nShown %s    Quoted %s    Limit %s",
        order.supply.name, priceTolerance, coins(order.displayedCost), coins(total), coins(order.maximum))
end

function SuppliesRestocker.PriceLimitHint()
    if not SuppliesRestocker.Ready() then return end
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
    if not SuppliesRestocker.Ready() then SuppliesRestocker.Prepare() return end
    local order = current
    if not validOrder(order, order.displayedCost) then
        stop("Check your gold, bag quantities and combat status. Nothing purchased.")
        return
    end
    if not auctionHouse.IsThrottledMessageSystemReady() then
        changePhase(order, "waiting", "Auction house busy. Click again when ready.")
        whenAvailable(order, function() changePhase(order, "ready", "") end)
        return
    end
    -- Request the displayed unit price. Check the live order total against the limit.
    local unitPrice = AuctionHouseUtil.SanitizeAuctionHousePrice(order.displayedCost / order.quantity)
    order.attempt = {
        itemID = order.supply.itemID, name = order.supply.name, quantity = order.quantity,
        displayedCost = order.displayedCost, maximum = order.maximum,
        unitPrice = unitPrice, outcome = "Requesting price", events = {},
    }
    SuppliesRestockerDB.lastAttempt = order.attempt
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
    SuppliesRestocker.estimate = ""
    order.attempt.outcome = "Submitted"
    changePhase(order, "submitted", "Waiting for a receipt for " .. order.supply.name .. "…")
end

function SuppliesRestocker.NativeSubmitted(order, quantity)
    if current or SuppliesRestocker.Visible() or not quantity or quantity < 1 then return end
    order.native = true
    order.quantity = quantity
    order.attempt.nativeQuantity = quantity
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
    if event == "AUCTION_HOUSE_SHOW_COMMODITY_WON_NOTIFICATION" and request and request.phase == "submitted"
        and first == request.supply.name and second == request.quantity then
        event, first = "COMMODITY_PURCHASED", request.supply.itemID
    end
    if event == "COMMODITY_PURCHASED" then
        if not SuppliesRestocker.Receipt(first, second, false) then return end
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
            if request.partial then unavailable[first] = true end
            nextSupply(true)
            if request.native then SuppliesRestocker.ReturnFromNative(request) end
        else
            SuppliesRestocker.Render()
        end
        return
    end
    if not request then return end
    local phase = request.phase
    if phase == "submitted" then
        if event == "COMMODITY_PURCHASE_FAILED" then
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
    elseif phase == "searching" and first == request.supply.itemID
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
