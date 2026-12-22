local _, SuppliesRestocker = ...
local inventory
local pendingItems = {}
local stackLimits = {}
-- Known Forever stack sizes keep common supplies editable while item data loads.
-- A size reported by the client always takes precedence.
local fallbackStackLimits = {[3928] = 5, [6149] = 5, [13932] = 20, [1645] = 20, [3391] = 20, [8951] = 20}

local function readStackLimit(itemID)
    local limit = C_Item.GetItemMaxStackSizeByID(itemID)
    if not limit or limit <= 0 then
        local _, _, _, _, _, _, _, itemLimit = C_Item.GetItemInfo(itemID)
        limit = itemLimit
    end
    if not limit or limit <= 0 then return end
    stackLimits[itemID] = limit
    pendingItems[itemID] = nil
    return limit
end

-- A load event can arrive before the stack size is readable, or never arrive.
-- Recheck only unresolved items, without starting another auction search.
local function requestStackLimit(itemID, request, delay)
    C_Item.RequestLoadItemDataByID(itemID)
    C_Timer.After(delay, function()
        if pendingItems[itemID] ~= request then return end
        if readStackLimit(itemID) then
            SuppliesRestocker.Recalculate()
        elseif delay < 2 then
            requestStackLimit(itemID, request, delay * 2)
        else
            request.finished = true
        end
    end)
end

function SuppliesRestocker.StackLimit(itemID)
    if stackLimits[itemID] then return stackLimits[itemID] end
    local request = pendingItems[itemID]
    if not request or request.finished then
        local limit = readStackLimit(itemID)
        if limit then return limit end
    end
    if not request then
        pendingItems[itemID] = {}
        requestStackLimit(itemID, pendingItems[itemID], 0.25)
    end
    return fallbackStackLimits[itemID]
end

function SuppliesRestocker.ItemLoaded(itemID, success)
    if pendingItems[itemID] and success ~= false and readStackLimit(itemID) then SuppliesRestocker.Recalculate() end
end

function SuppliesRestocker.CancelStackRequests()
    pendingItems = {}
end

-- A slider drag can redraw the list many times between bag changes.
function SuppliesRestocker.InvalidateBags()
    inventory = nil
end

local function scanBags()
    local bags = {general = 0, specialty = {}, stacks = {}}
    for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS do
        local free, family = C_Container.GetContainerNumFreeSlots(bag)
        if free and free > 0 then
            if not family or family == 0 then
                bags.general = bags.general + free
            else
                table.insert(bags.specialty, {family = family, free = free})
            end
        end
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local item = C_Container.GetContainerItemInfo(bag, slot)
            if item and item.itemID then
                -- Any carried copy can supply a tooltip. Only unbound copies
                -- can share a stack with an incoming auction purchase.
                local stacks = bags.stacks[item.itemID] or {count = 0, units = 0, bag = bag, slot = slot}
                if not item.isBound then
                    stacks.count = stacks.count + 1
                    stacks.units = stacks.units + item.stackCount
                end
                bags.stacks[item.itemID] = stacks
            end
        end
    end
    return bags
end

function SuppliesRestocker.BagLocation(itemID)
    inventory = inventory or scanBags()
    local stacks = inventory.stacks[itemID]
    if stacks then return stacks.bag, stacks.slot end
end

-- Check each subset of specialty bags. Stacks that cannot go into any
-- outside bag must fit in this subset plus the general slots. Taking the
-- largest deficit avoids double-counting slots shared by multiple families.
local function missingSlots(demand, index, slots, outsideFamilies)
    local bag = inventory.specialty[index]
    if bag then
        return math.max(missingSlots(demand, index + 1, slots + bag.free, outsideFamilies),
            missingSlots(demand, index + 1, slots, bit.bor(outsideFamilies, bag.family)))
    end
    local required = 0
    for family, count in pairs(demand) do
        if bit.band(family, outsideFamilies) == 0 then required = required + count end
    end
    return required - slots
end

function SuppliesRestocker.BagWarning()
    local incoming = {}
    for itemID, delivery in pairs(SuppliesRestockerDB.mail) do
        incoming[itemID] = delivery.quantity
    end
    for itemID, order in pairs(SuppliesRestocker.orders) do
        if order.quantity > 0 and order.missing == SuppliesRestocker.Missing(order.supply) then
            incoming[itemID] = (incoming[itemID] or 0) + order.quantity
        end
    end
    if not next(incoming) then return "" end
    inventory = inventory or scanBags()
    local demand = {}
    for itemID, quantity in pairs(incoming) do
        local limit = SuppliesRestocker.StackLimit(itemID)
        if not limit then return "|cffffcc66Bag space unknown|r" end
        local stacks = inventory.stacks[itemID]
        local room = stacks and math.max(0, stacks.count * limit - stacks.units) or 0
        if quantity > room then
            local family = C_Item.GetItemFamily(itemID) or 0
            demand[family] = (demand[family] or 0) + math.ceil((quantity - room) / limit)
        end
    end
    local shortage = missingSlots(demand, 1, inventory.general, 0)
    if shortage <= 0 then return "" end
    local slots = shortage == 1 and "slot" or "slots"
    return string.format("|cffff8066Need %d more bag %s for pickup|r", shortage, slots)
end
