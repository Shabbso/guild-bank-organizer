-- Runs against the actual Forever TOC with WoW APIs supplied by smoke.lua.
assert(addon.isForever)
assert(addon.client.interfaceVersion == 16001)
assert(addon.defaults.sortMinimumCadence == 1.10 and addon.db.settings.sortCadence == 1.10)
addon.db.settings.foreverSortCadenceMigrated = nil
addon.db.settings.sortCadence = 1.25
addon:InitializeDatabase()
assert(addon.db.settings.sortCadence == 1.10, "legacy Forever default should migrate")
addon.db.settings.sortCadence = 1.00
addon:InitializeDatabase()
assert(addon.db.settings.sortCadence == 1.10, "beta 3 settings below the new minimum should upgrade")
addon.db.settings.sortCadence = 1.25
addon:InitializeDatabase()
assert(addon.db.settings.sortCadence == 1.25, "selecting the previous pace remains possible")
addon.db.settings.foreverSortCadenceMigrated = nil
addon.db.settings.sortCadence = 1.50
addon:InitializeDatabase()
assert(addon.db.settings.sortCadence == 1.50, "migration preserves slower custom settings")
addon.db.settings.sortCadence = 1.10
assert(#addon:GetDepositExpansionCatalog() == 0)
assert(addon:ResolveDepositExpansion(274490, 0) == nil)
assert(not addon:GetDepositCategory("archaeology"))
assert(not addon:GetDepositCategory("inscription"))
assert(addon.GetProfessionReferenceItem == nil)

local function setItem(itemID, name, classID, subclassID, maxStack)
    itemDatabase[itemID] = {
        name = name, classID = classID, subclassID = subclassID, maxStack = maxStack,
        quality = 1, itemLevel = 1, sellPrice = 1, expansionID = 0,
    }
end
setItem(2589, "Linen Cloth", 7, 5, 20)
setItem(274490, "Centaur Hoofwarmers", 4, 2, 1)
setItem(3371, "Empty Vial", 7, 11, 20)
setItem(6370, "Blackmouth Oil", 7, 11, 20)
setItem(4359, "Handful of Copper Bolts", 7, 1, 20)
setItem(260784, "SAF-T Tabs", 7, 1, 20)
setItem(260826, "Gnomish Weather Machine NYI", 7, 1, 20)
setItem(9061, "Goblin Rocket Fuel", 7, 1, 20)
setItem(2770, "Copper Ore", 7, 7, 20)
assert(addon:ClassifyDepositItem(readTestItem(3371)) == "alchemy")
assert(addon:ClassifyDepositItem(readTestItem(6370)) == "alchemy")
assert(addon:ClassifyDepositItem(readTestItem(4359)) == "engineering")
assert(addon:ClassifyDepositItem(readTestItem(260784)) == "engineering")
assert(addon:ClassifyDepositItem(readTestItem(4408)) == "engineering")
assert(addon:ClassifyDepositItem(readTestItem(2447)) == "herbs")
assert(addon:ClassifyDepositItem(readTestItem(2770)) == "ore")
assert(not addon:ClassifyDepositItem(readTestItem(260826)))
assert(not addon:ClassifyDepositItem(readTestItem(9061)))
assert(addon:FormatCategoryReferenceResult(260784).categoryKey == "engineering")
assert(addon:ClassifyDepositItem(readTestItem(2589)) == "cloth")
assert(addon:ClassifyDepositItem(readTestItem(274490)) == "armor")
assert(not addon:ClassifyDepositItem(readTestItem(72988)))
assert(not addon:IsAuditedForeverItem(77)) -- Deprecated Outfitter Cloth Armor.
assert(not addon:IsAuditedForeverItem(746)) -- Test tabard with a named ItemSparse row.
assert(not addon:IsAuditedForeverItem(143)) -- NPC equipment row.
assert(addon:IsAuditedForeverItem(4366)) -- Target Dummy is a crafted item.
assert(not addon:IsAuditedForeverItem(19022)) -- Bind on pickup.
assert(not addon:IsAuditedForeverItem(273643)) -- Item row without matching ItemSparse.
assert(not addon:IsAuditedForeverItem(2589.5))
assert(addon:FormatCategoryReferenceResult(274490).expansionName == nil)
assert(addon:FormatCategoryReferenceResult(72988).status == "unsupported")

local draft = {
    enabled = true, label = "Beta", categories = {cloth = true},
    allExpansions = true, expansions = {}, exactItemIDs = {[72988] = true},
}
local valid, reason = addon:ValidateDepositProfile(1, draft)
assert(not valid and reason:find("72988", 1, true))
draft.exactItemIDs = {[2589] = true}
draft.allExpansions = false
assert(addon:SaveDepositProfileDraft(1, draft))
assert(addon:GetDepositProfile(1).allExpansions)
assert(not addon:ResolveDepositRoute({exactItemIDs = {[72988] = {1}}}, readTestItem(72988)))

addon:ShowOrganizerUI()
assert(not GuildBankOrganizerFrame.DepositAllButton:IsShown())
addon:ShowDepositSettingsUI(1)
assert(not GuildBankOrganizerDepositSettingsFrame.AllExpansionsCheck)
assert(not next(GuildBankOrganizerDepositSettingsFrame.ExpansionChecks))
addon:HideOrganizerUI()

slots[1] = {
    [1] = makeItem(2589, 18),
    [2] = makeItem(2770, 6),
    [5] = makeItem(2589, 7),
    [9] = makeItem(274490, 1),
}
assert(addon:StartScan())
runTimers()
assert(addon.lastScan.tabs[1].occupied == 4)
local pickup, split = PickupGuildBankItem, SplitGuildBankItem
local issueTimes = {}
local splitCount, swapCount = 0, 0
PickupGuildBankItem = function(tab, slot)
    local target = slots[tab][slot]
    if not cursor then
        issueTimes[#issueTimes + 1] = GetTime()
    elseif target and target.link ~= cursor.link then
        swapCount = swapCount + 1
    end
    return pickup(tab, slot)
end
SplitGuildBankItem = function(tab, slot, amount)
    issueTimes[#issueTimes + 1] = GetTime()
    splitCount = splitCount + 1
    return split(tab, slot, amount)
end
assert(addon:StartSortCurrentTab() ~= false)
runTimers()
PickupGuildBankItem, SplitGuildBankItem = pickup, split
local sortRun = addon.db.runs[1]
assert(sortRun.ok and sortRun.type == "sort" and sortRun.cadence == 1.10)
assert(splitCount == 1 and swapCount >= 1 and #issueTimes == sortRun.confirmedMoves)
for index = 2, #issueTimes do
    local gap = issueTimes[index] - issueTimes[index - 1]
    assert(math.abs(gap - 1.10) < 0.00001)
end
assert(slots[1][1].itemID == 274490 and slots[1][1].count == 1)
assert(slots[1][2].itemID == 2589 and slots[1][2].count == 5)
assert(slots[1][3].itemID == 2589 and slots[1][3].count == 20)
assert(slots[1][4].itemID == 2770 and slots[1][4].count == 6)
assert(not slots[1][5] and not slots[1][9] and not cursor)

slots[1] = { [1] = makeItem(2589, 18) }
bags[5] = { [1] = makeItem(2589, 5) }
bags[0] = { [1] = makeItem(72988, 8), [2] = makeItem(2589, 10) }
bags[0][2].bound = true
local inspection = addon:InspectDepositProfile(1)
assert(inspection.matchingItems == 5 and inspection.boundItems == 10)
assert(addon:StartDeposit())
runTimers()
assert(addon.db.runs[1].ok and addon.db.runs[1].type == "deposit")
assert(slots[1][1].count == 20 and slots[1][2].count == 3)
assert(not bags[5][1] and bags[0][1].count == 8 and bags[0][2].count == 10 and not cursor)
assert(addon:ReportWithCurrentConfiguration():find("catalogBuild=1.60.1.71542", 1, true))

local previousQuery = QueryGuildBankTab
QueryGuildBankTab = function() end
assert(addon:StartSort(1))
runTimers()
assert(not addon.db.runs[1].ok and addon.db.runs[1].reason:find("timed out", 1, true))
assert(slots[1][1].count == 20 and slots[1][2].count == 3 and not cursor)
QueryGuildBankTab = previousQuery

draft.categories = { alchemy = true, engineering = true }
draft.exactItemIDs = {}
assert(addon:SaveDepositProfileDraft(1, draft))
bags[0] = {
    makeItem(3371, 5), makeItem(6370, 3), makeItem(4359, 9), makeItem(260784, 2),
    makeItem(2447, 5), makeItem(2770, 3), makeItem(9061, 2),
    makeItem(260826, 4), makeItem(72988, 10),
}
assert(addon:StartDeposit(1))
runTimers()
assert(addon.db.runs[1].ok and addon.db.runs[1].depositedItems == 19)
for slot = 1, 4 do assert(not bags[0][slot]) end
for slot = 5, 9 do assert(bags[0][slot]) end

slots[1] = { [1] = makeItem(2589, 4) }
assert(not addon:StartSort(1, 1.09), "ordinary sorting keeps the 1.10-second minimum")
assert(addon:StartDiagnostic(1, 1, 2, 0.75, 4))
runTimers()
assert(addon.db.runs[1].ok and addon.db.runs[1].issuedMoves == 4)
assert(addon.lastReport:find("observedUnlocked=4/4", 1, true))
assert(addon.lastReport:find("actualGapMin=0.750s actualGapMax=0.750s", 1, true))
assert(slots[1][1].itemID == 2589 and slots[1][1].count == 4 and not slots[1][2] and not cursor)

numGuildBankTabs = 2
slots[2] = {}
assert(not addon:StartDeposit(2), "off-tab writes must stay disabled")
C_GuildBank = { IsGuildBankEnabled = function() return false end }
assert(not addon:IsBankOpen() and not addon:StartSort(1))
