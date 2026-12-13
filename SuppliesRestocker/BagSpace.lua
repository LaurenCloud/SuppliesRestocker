local _, SuppliesRestocker = ...
local inventory
local pendingItems = {}

function SuppliesRestocker.StackLimit(itemID)
    local limit = C_Item.GetItemMaxStackSizeByID(itemID)
    if limit and limit > 0 then return limit end
    if pendingItems[itemID] == nil then
        pendingItems[itemID] = true
        C_Item.RequestLoadItemDataByID(itemID)
    end
end

function SuppliesRestocker.ItemLoaded(itemID)
    if not pendingItems[itemID] then return end
    pendingItems[itemID] = false
    if SuppliesRestocker.Visible() then SuppliesRestocker.Render() end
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
            if item and item.itemID and not item.isBound then
                local stacks = bags.stacks[item.itemID] or {count = 0, units = 0}
                stacks.count = stacks.count + 1
                stacks.units = stacks.units + item.stackCount
                bags.stacks[item.itemID] = stacks
            end
        end
    end
    return bags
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
