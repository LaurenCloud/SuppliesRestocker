local _, SuppliesRestocker = ...

-- ProfessionKit RecipeCatalog outputs for Alchemy, Cooking and First Aid
-- observed as unit-price commodities on the Alliance auction house, plus Moonberry Juice and weapon oils.
-- Only item identities are stored. The client supplies localized names and live listings.
local catalog = {
    -- Alchemy
    2454, 2455, 2456, 2457, 2458, 2459, 3382, 3383, 3384, 3385, 3387, 3388, 3389, 3390,
    3391, 3577, 3823, 3825, 3826, 3827, 3828, 4596, 4623, 5631, 5633, 5634,
    5996, 5997, 6037, 6048, 6049, 6050, 6051, 6052, 6149, 6370, 6371, 6372, 6373, 6662,
    7068, 7076, 7078, 7080, 7082, 8949, 8951, 8956, 9036, 9061, 9088, 9144, 9154, 9155,
    9172, 9179, 9187, 9197, 9206, 9210, 9224, 9233, 9264, 10592, 12190, 12360, 12803, 12808,
    13423, 13442, 13443, 13444, 13445, 13447, 13452, 13453, 13454, 13455, 13456, 13457, 13458, 13459,
    13461, 13510, 13511, 13512, 13513, 18253, 18294, 21546, 241650, 246948, 247239, 247240, 247241, 247242,
    247754, 247755, 249409, 249410, 249430, 249431, 250327, 250328, 250329, 250330, 250331, 250332, 250333, 250334,
    250335, 250336, 250337, 250338, 250339, 250340, 250341, 250342, 250343, 250344, 250345, 250346, 250348, 250349,
    250350, 250351, 250353, 250354, 250932, 250933, 250934, 250935, 250936, 250937, 250938, 250939, 250940, 250941,
    250942, 250943, 250944, 250945, 250947, 250948, 250949, 250950, 250951, 250953, 250954, 250955, 251290, 274273,
    279956, 279970, 279990,
    -- Cooking
    724, 733, 787, 1017, 1082, 2679, 2680, 2681, 2682, 2683, 2684, 2685, 2687, 2888,
    3220, 3662, 3663, 3664, 3665, 3666, 3726, 3728, 3729, 4457, 4592, 4593, 4594, 5095,
    5472, 5477, 5479, 5480, 5525, 5526, 5527, 6038, 6290, 6316, 6657, 6887, 6888, 6890,
    7676, 8364, 10841, 12209, 12210, 12214, 12215, 12216, 12217, 12218, 13851, 13927, 13928, 13930,
    13931, 13932, 13933, 13934, 13935, 16766, 17222, 18045, 18254, 20074, 20452, 21072, 21217, 249865,
    249867, 249868, 249869, 249870, 249871, 249872, 249873, 249874, 249875, 249876, 250065, 250067, 250068, 250069,
    250070, 250071, 250072, 250073, 250074, 250075, 250079, 250080, 250081, 251525, 263509, 263512, 267341, 274971,
    279957, 279961, 279974, 279981, 279982, 286152,
    -- First Aid
    118, 858, 929, 1251, 1710, 2581, 3530, 3531, 3928, 6450, 6451, 6452, 6453, 8544,
    8545, 13446, 14529, 14530, 19440, 255715, 255716, 255717, 255718, 255719, 255720, 255721, 255722, 279940,
    279951, 279968,
    -- Moonberry Juice
    1645,
}

-- Shadow and Frost Oil sell as commodities. Enchanting oils sell by the bottle.
SuppliesRestocker.weaponOils = {}
for _, itemID in ipairs({3824, 3829, 20744, 20745, 20746, 20747, 20748, 20749, 20750}) do
    SuppliesRestocker.weaponOils[itemID] = true
    table.insert(catalog, itemID)
end

local names, requested = {}, {}

-- Warm uncached names gradually on the first search. These are item-data
-- requests, independent of auction searches and the current character's bags.
function SuppliesRestocker.CatalogNames()
    local budget = 12
    local loading = false
    for _, itemID in ipairs(catalog) do
        if not names[itemID] then
            local name = C_Item.GetItemNameByID(itemID)
            if name and name ~= "" then
                names[itemID] = name
            else
                loading = true
                if not requested[itemID] then
                    requested[itemID] = true
                    C_Item.RequestLoadItemDataByID(itemID)
                    budget = budget - 1
                    if budget == 0 then break end
                end
            end
        end
    end
    return names, loading
end
