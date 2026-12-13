local _, SuppliesRestocker = ...

-- A fresh list gets the same six staples on first use. An emptied list stays empty.
function SuppliesRestocker.Initialize()
    if not SuppliesRestockerDB then
        SuppliesRestockerDB = {
            supplies = {
                {itemID = 3928, name = "Superior Healing Potion", target = 20},
                {itemID = 6149, name = "Greater Mana Potion", target = 20},
                {itemID = 13932, name = "Poached Sunscale Salmon", target = 20},
                {itemID = 1645, name = "Moonberry Juice", target = 20},
                {itemID = 3391, name = "Elixir of Ogre Strength", target = 20},
                {itemID = 8951, name = "Elixir of Defense", target = 20},
            },
            mail = {},
        }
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

function SuppliesRestocker.Counts(supply)
    local carried = SuppliesRestocker.InBags(supply.itemID)
    local delivery = SuppliesRestockerDB.mail[supply.itemID]
    local pending = delivery and delivery.quantity or 0
    return carried, pending, math.max(0, supply.target - carried - pending)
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
        carried = SuppliesRestocker.InBags(itemID),
    }
end

function SuppliesRestocker.Receipt(itemID, quantity, failed)
    local delivery = SuppliesRestockerDB.mail[itemID]
    if not delivery or delivery.unconfirmed ~= quantity then return false end
    delivery.unconfirmed = nil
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
