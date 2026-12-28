local _, SuppliesRestocker = ...
SuppliesRestocker.maximumStacks = 6

function SuppliesRestocker.Initialize()
    if not SuppliesRestockerDB then
        SuppliesRestockerDB = {supplies = {}, mail = {}}
    end
end

function SuppliesRestocker.Find(itemID)
    for index, supply in ipairs(SuppliesRestockerDB.supplies) do
        if supply.itemID == itemID then return index end
    end
end

function SuppliesRestocker.InBags(itemID)
    return C_Item.GetItemCount(itemID, false, false, false, false)
end

-- Convert old unit targets once the item's actual stack size is available.
-- Keep a paused item paused even if the item cache is still cold.
local function stackCount(supply, size)
    if supply.stacks == nil then
        if supply.target == 0 then
            supply.stacks = 0
        elseif size then
            supply.stacks = math.min(SuppliesRestocker.maximumStacks, math.ceil(supply.target / size))
        else
            return
        end
        supply.target = nil
    end
    return supply.stacks
end

-- Save either whole stacks or an exact item count, never both.
function SuppliesRestocker.SetTarget(supply, target, size)
    if target % size == 0 then
        supply.stacks, supply.customQuantity = target / size, nil
    else
        supply.stacks, supply.customQuantity = nil, target
    end
end

function SuppliesRestocker.Target(supply, size)
    if supply.customQuantity then return supply.customQuantity end
    local stacks = stackCount(supply, size)
    if stacks == 0 then return 0 end
    return size and stacks * size
end

function SuppliesRestocker.Counts(supply, previewTarget)
    local carried = SuppliesRestocker.InBags(supply.itemID)
    local delivery = SuppliesRestockerDB.mail[supply.itemID]
    local pending = delivery and delivery.quantity or 0
    local size = SuppliesRestocker.StackLimit(supply.itemID)
    local target = previewTarget or SuppliesRestocker.Target(supply, size)
    return carried, pending, size and math.max(0, target - carried - pending) or 0
end

function SuppliesRestocker.Missing(supply)
    local _, _, missing = SuppliesRestocker.Counts(supply)
    return missing
end

-- Save a hold before submission. An interrupted session must not repeat a possible purchase.
function SuppliesRestocker.Hold(order)
    local itemID = order.supply.itemID
    local previous = SuppliesRestockerDB.mail[itemID]
    SuppliesRestockerDB.mail[itemID] = {
        quantity = (previous and previous.quantity or 0) + order.quantity,
        unconfirmed = order.quantity,
        auctionID = order.attempt.auctionID,
        carried = SuppliesRestocker.InBags(itemID),
    }
end

function SuppliesRestocker.Receipt(itemID, quantity, failed, auctionID)
    local delivery = SuppliesRestockerDB.mail[itemID]
    if not delivery or delivery.unconfirmed ~= quantity or delivery.auctionID ~= auctionID then return false end
    delivery.unconfirmed, delivery.auctionID = nil, nil
    if failed then delivery.quantity = delivery.quantity - quantity end
    if delivery.quantity <= 0 then SuppliesRestockerDB.mail[itemID] = nil end
    return true
end

-- Only bag gains at the mailbox count as deliveries. Loot elsewhere must not consume a hold.
function SuppliesRestocker.UpdateMail(collecting)
    for itemID, delivery in pairs(SuppliesRestockerDB.mail) do
        local carried = SuppliesRestocker.InBags(itemID)
        if collecting then
            delivery.quantity = delivery.quantity - math.max(0, carried - delivery.carried)
            if delivery.quantity <= 0 then SuppliesRestockerDB.mail[itemID] = nil end
        end
        delivery.carried = carried
    end
end
