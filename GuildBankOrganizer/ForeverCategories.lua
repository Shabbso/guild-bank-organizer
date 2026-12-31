local _, GBO = ...

local definitions = {
    { "armor", "Armor", "Wearable items in the Armor class." },
    { "weapons", "Weapons", "Items in the Weapon class." },
    { "bags", "Bags", "Equippable bags and profession containers." },
    { "cloth", "Cloth", "Raw cloth and bolts in the Cloth subclass." },
    { "enchanting", "Enchanting", "Enchanting materials and formulas identified by the client." },
    { "food", "Food", "Finished food and drink consumables." },
    { "fish", "Fish & Cooking", "Raw cooking ingredients and cooking or fishing recipes identified by the client." },
    { "herbs", "Herbs", "Herbs in the Herb subclass." },
    { "alchemy", "Alchemy", "Potions, elixirs, flasks, recipes, vials, oils, and verified alchemy reagents. Herbs have their own category." },
    { "ore", "Ore, Bars & Stone", "Ore, bars, and stone in the Metal & Stone subclass." },
    { "leather", "Leather", "Leather, hides, and raw materials in the Leather subclass." },
    { "engineering", "Engineering", "Schematics, verified components, and crafted Engineering consumables and devices. Ore and equipment keep their own categories." },
    { "first_aid", "First Aid", "Bandages and First Aid manuals identified by the client." },
}

-- Class and subclass IDs from the pinned Forever ItemClass and ItemSubClass.
local classCategories = { [1] = "bags", [2] = "weapons", [4] = "armor" }
local subclassCategories = {
    [0] = { [1] = "alchemy", [2] = "alchemy", [3] = "alchemy", [5] = "food", [7] = "first_aid" },
    [7] = { [5] = "cloth", [6] = "leather", [7] = "ore", [8] = "fish", [9] = "herbs", [12] = "enchanting" },
    [9] = { [3] = "engineering", [5] = "fish", [6] = "alchemy", [7] = "first_aid", [8] = "enchanting", [9] = "fish" },
}

local professionEvidence = {
    reviewed_alchemy_supply = "Reviewed Forever Alchemy supply",
    alchemy_only_reagent = "Forever recipe data: Alchemy reagent",
    alchemy_product = "Forever recipe data: crafted by Alchemy",
    engineering_product = "Forever recipe data: crafted by Engineering",
    engineering_only_reagent = "Forever recipe data: Engineering component",
}
local categories, categoryByKey = {}, {}
local exampleNames = {}
for _, definition in ipairs(definitions) do
    local key, name, description = unpack(definition)
    local category = {
        key = key, name = name, description = description, examples = {},
        evidence = "Forever item class and subclass",
    }
    for itemID, name in pairs(GBO.foreverExamples[key]) do
        exampleNames[itemID] = name
        category.examples[#category.examples + 1] = name
    end
    table.sort(category.examples)
    categoryByKey[key] = category
    categories[#categories + 1] = category
end

function GBO:GetDepositCategoryCatalog() return categories end
function GBO:GetDepositCategory(key) return categoryByKey[key] end
function GBO:GetDepositCategoryName(key)
    local category = categoryByKey[key]
    return category and category.name or tostring(key)
end

function GBO:GetDepositExpansionCatalog() return {} end
function GBO:ResolveDepositExpansion() return nil end
function GBO:GetDepositExpansionName() return nil end

function GBO:IsAuditedForeverItem(itemID)
    if type(itemID) ~= "number" or itemID ~= math.floor(itemID) then return false end
    local ranges = self.foreverItemRanges
    local left, right = 1, #ranges / 2
    while left <= right do
        local middle = math.floor((left + right) / 2)
        local first, last = ranges[2 * middle - 1], ranges[2 * middle]
        if itemID < first then
            right = middle - 1
        elseif itemID > last then
            left = middle + 1
        else
            return true
        end
    end
    return false
end

function GBO:ClassifyDepositItem(item)
    if not item or not self:IsAuditedForeverItem(item.itemID) then return nil end
    local subclasses = subclassCategories[item.classID]
    local key = classCategories[item.classID] or (subclasses and subclasses[item.subclassID])
    if key then
        return key, categoryByKey[key].evidence
    end
    local route = self.foreverProfessionRoutes[item.itemID]
    if route then return route[1], professionEvidence[route[2]] end
    return nil
end

function GBO:IsUnclassifiedDepositMaterial(item)
    return item and item.categoryKey == nil
end

function GBO:GetProfessionCoverageSummary()
    return { sourceBuild = self.foreverItemBuild }
end

function GBO:DescribeProfessionReference(itemID)
    if not self:IsAuditedForeverItem(itemID) then return nil end
    local _, _, _, equipLoc, _, classID, subclassID = C_Item.GetItemInfoInstant(itemID)
    local categoryKey, evidence = self:ClassifyDepositItem({
        itemID = itemID, equipLoc = equipLoc, classID = classID, subclassID = subclassID,
    })
    local name = (C_Item.GetItemInfo(itemID)) or exampleNames[itemID]
    return {
        itemID = itemID,
        name = name or ("Item " .. itemID),
        categoryKey = categoryKey,
        categoryName = categoryKey and self:GetDepositCategoryName(categoryKey) or nil,
        status = "public",
        evidence = evidence,
        exactTabs = self:GetExactDepositProfileTabs(itemID),
    }
end

function GBO:SearchProfessionReference(query)
    local itemID = type(query) == "string" and query:match("^%d+$") and tonumber(query)
    return self:IsAuditedForeverItem(itemID) and { itemID } or {}
end
