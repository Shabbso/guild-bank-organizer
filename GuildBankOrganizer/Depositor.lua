local _, GBO = ...

local depositor = {
    running = false,
    scanning = false,
    generation = 0,
    idleRefreshGeneration = 0,
}

local getContainerNumSlots = C_Container and C_Container.GetContainerNumSlots
local getContainerItemInfo = C_Container and C_Container.GetContainerItemInfo
local pickupContainerItem = C_Container and C_Container.PickupContainerItem
local splitContainerItem = C_Container and C_Container.SplitContainerItem
local getItemInfoInstant = C_Item and C_Item.GetItemInfoInstant
local getItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local getItemFamily = C_Item and C_Item.GetItemFamily
local maximumBag = (GBO.isForever and Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag)
    or NUM_BAG_SLOTS or 4

local function now()
    return GetTime()
end

local function schedule(delay, callback)
    GBO:ScheduleOperation(depositor, delay, callback)
end

local function addTimeline(message)
    GBO:AppendTimeline(depositor, message)
end

local function sourceKey(bag, slot)
    return tostring(bag) .. ":" .. tostring(slot)
end

local function outstandingItems()
    local total = 0
    for _, budget in pairs(depositor.budgets or {}) do
        total = total + budget.remaining
    end
    return total
end

function GBO:HasEnabledDepositProfiles()
    local profiles = self:GetDepositProfiles(false)
    if not profiles then
        return false
    end
    for _, profile in pairs(profiles) do
        if type(profile) == "table"
            and profile.enabled
            and type(profile.categories) == "table"
            and (
                next(profile.categories)
                or type(profile.exactItemIDs) == "table"
                    and next(profile.exactItemIDs)
            )
        then
            return true
        end
    end
    return false
end

local function readBagSlot(bag, slot)
    if not getContainerItemInfo then
        return nil
    end
    local info = getContainerItemInfo(bag, slot)
    if not info or not info.itemID then
        return nil
    end

    local itemID, _, _, equipLoc, _, classID, subclassID =
        getItemInfoInstant(info.itemID)
    if not itemID then
        return nil
    end

    local name, _, _, _, _, _, _, maxStack, infoEquipLoc, _, _, _, _, _, expansionID =
        getItemInfo(info.hyperlink or itemID)
    local resolvedExpansionID, expansionEvidence =
        GBO:ResolveDepositExpansion(itemID, expansionID, classID)
    local item = {
        bag = bag,
        slot = slot,
        itemID = itemID,
        link = info.hyperlink,
        count = info.stackCount or 1,
        locked = info.isLocked and true or false,
        bound = info.isBound and true or false,
        classID = classID,
        subclassID = subclassID,
        bagFamily = getItemFamily
            and getItemFamily(info.hyperlink or itemID)
            or 0,
        equipLoc = equipLoc ~= "" and equipLoc or infoEquipLoc,
        expansionID = resolvedExpansionID,
        expansionEvidence = expansionEvidence,
        name = name,
        maxStack = maxStack or 1,
    }
    item.categoryKey, item.categoryEvidence = GBO:ClassifyDepositItem(item)
    return item
end

function GBO:ReadDepositBagSlot(bag, slot)
    return readBagSlot(bag, slot)
end

local function profileCategoryMatches(profile, item)
    if not GBO:IsDepositItemSupported(item.itemID) then return false end
    if profile.exactItemIDs and profile.exactItemIDs[item.itemID] then
        return true, "exact item ID"
    end
    if not item.categoryKey
        or not profile.categories
        or not profile.categories[item.categoryKey]
    then
        return false
    end
    return true, item.categoryEvidence
end

local function profileExpansionMatches(profile, item)
    if profile.allExpansions then
        return true
    end
    return item.expansionID ~= nil
        and profile.expansions
        and profile.expansions[item.expansionID]
        and true
        or false
end

function GBO:InspectDepositProfile(tab)
    local profile = self:GetDepositProfile(tab, false)
    local result = {
        tab = tonumber(tab),
        enabled = profile and profile.enabled or false,
        matchingItems = 0,
        matchingStacks = 0,
        categoryItems = 0,
        expansionMismatches = 0,
        unknownExpansions = 0,
        blockedItems = 0,
        boundItems = 0,
        lockedItems = 0,
        unavailableItems = 0,
        unclassifiedItems = 0,
    }
    if not profile then
        return result
    end

    for bag = 0, maximumBag do
        local numSlots = getContainerNumSlots and getContainerNumSlots(bag) or 0
        for slot = 1, numSlots do
            local item = readBagSlot(bag, slot)
            if item then
                local categoryMatches, matchEvidence =
                    profileCategoryMatches(profile, item)
                if categoryMatches then
                    result.categoryItems = result.categoryItems + item.count
                    if not result.firstCategoryMatch then
                        result.firstCategoryMatch = item
                    end
                    if matchEvidence ~= "exact item ID"
                        and not profileExpansionMatches(profile, item)
                    then
                        result.expansionMismatches =
                            result.expansionMismatches + item.count
                        if item.expansionID == nil then
                            result.unknownExpansions =
                                result.unknownExpansions + item.count
                        end
                        if not result.firstExpansionMismatch then
                            result.firstExpansionMismatch = item
                        end
                    elseif item.bound then
                        result.blockedItems = result.blockedItems + item.count
                        result.boundItems = result.boundItems + item.count
                        if not result.firstBound then
                            result.firstBound = item
                        end
                    elseif item.locked then
                        result.blockedItems = result.blockedItems + item.count
                        result.lockedItems = result.lockedItems + item.count
                        if not result.firstLocked then
                            result.firstLocked = item
                        end
                    elseif not item.link then
                        result.blockedItems = result.blockedItems + item.count
                        result.unavailableItems =
                            result.unavailableItems + item.count
                    else
                        result.matchingItems = result.matchingItems + item.count
                        result.matchingStacks = result.matchingStacks + 1
                        if not result.firstMatch then
                            result.firstMatch = item
                        end
                    end
                elseif not item.bound
                    and not item.locked
                    and self:IsUnclassifiedDepositMaterial(item)
                then
                    result.unclassifiedItems =
                        result.unclassifiedItems + item.count
                    if not result.firstUnclassified then
                        result.firstUnclassified = item
                    end
                end
            end
        end
    end
    return result
end

local function sameBagItem(slot, expectedItemID, expectedCount)
    if expectedCount <= 0 then
        return slot == nil
    end
    return slot
        and slot.itemID == expectedItemID
        and slot.count == expectedCount
end

local ROUTE_ALL = 1
local ROUTE_EXPANSION = 2
local ROUTE_EXACT = 3

local function enabledProfileRouting()
    local profiles = GBO:GetDepositProfiles(false) or {}
    local routing = {
        categories = {},
        exactItemIDs = {},
    }
    local tabs = {}
    for tab = 1, GetNumGuildBankTabs() do
        local profile = GBO:GetDepositProfile(tab, false)
        if profile
            and profile.enabled
            and (
                next(profile.categories)
                or next(profile.exactItemIDs)
            )
        then
            tabs[tab] = profile
            for categoryKey, enabled in pairs(profile.categories) do
                if enabled then
                    routing.categories[categoryKey] =
                        routing.categories[categoryKey] or {}
                    table.insert(routing.categories[categoryKey], {
                        tab = tab,
                        allExpansions = profile.allExpansions,
                        expansions = profile.expansions,
                    })
                end
            end
            for itemID, enabled in pairs(profile.exactItemIDs) do
                if enabled then
                    itemID = tonumber(itemID)
                    routing.exactItemIDs[itemID] =
                        routing.exactItemIDs[itemID] or {}
                    table.insert(routing.exactItemIDs[itemID], {
                        tab = tab,
                    })
                end
            end
        end
    end
    return routing, tabs
end

function GBO:ResolveDepositRoute(routing, item)
    if type(routing) ~= "table" or type(item) ~= "table"
        or not self:IsDepositItemSupported(item.itemID)
    then
        return nil
    end

    local candidates = {}
    local function addCandidate(tab, priority, evidence)
        tab = tonumber(tab)
        if tab then
            table.insert(candidates, {
                tab = tab,
                priority = priority,
                evidence = evidence,
            })
        end
    end

    local exactRoutes = routing.exactItemIDs
        and routing.exactItemIDs[item.itemID]
        or {}
    for _, route in ipairs(exactRoutes) do
        addCandidate(
            type(route) == "table" and route.tab or route,
            ROUTE_EXACT,
            "exact item ID"
        )
    end

    local categoryRoutes = item.categoryKey
        and routing.categories
        and routing.categories[item.categoryKey]
        or {}
    for _, route in ipairs(categoryRoutes) do
        if route.allExpansions then
            addCandidate(route.tab, ROUTE_ALL, self.isForever and "Forever profile" or "All Expansions profile")
        elseif item.expansionID ~= nil
            and type(route.expansions) == "table"
            and route.expansions[item.expansionID]
        then
            addCandidate(route.tab, ROUTE_EXPANSION, item.categoryEvidence)
        end
    end

    local highestPriority = 0
    for _, candidate in ipairs(candidates) do
        highestPriority = math.max(highestPriority, candidate.priority)
    end
    if highestPriority == 0 then
        return nil
    end

    local tabs = {}
    local seenTabs = {}
    local evidence
    for _, candidate in ipairs(candidates) do
        if candidate.priority == highestPriority then
            evidence = evidence or candidate.evidence
            if not seenTabs[candidate.tab] then
                seenTabs[candidate.tab] = true
                table.insert(tabs, candidate.tab)
            end
        end
    end
    table.sort(tabs)
    if #tabs > 1 then
        return nil, nil, {
            itemID = item.itemID,
            name = item.name or ("Item " .. tostring(item.itemID)),
            categoryKey = item.categoryKey,
            expansionID = item.expansionID,
            priority = highestPriority,
            tabs = tabs,
        }
    end
    return tabs[1], evidence, nil
end

local function readEligibleBagItems(routing)
    local items = {}
    local conflicts = {}
    local conflictedItemIDs = {}
    for bag = 0, maximumBag do
        local numSlots = getContainerNumSlots and getContainerNumSlots(bag) or 0
        for slot = 1, numSlots do
            local item = readBagSlot(bag, slot)
            local budget = depositor.running and depositor.budgets[sourceKey(bag, slot)]
            local intended = not depositor.running or (budget and budget.remaining > 0
                and item and item.link == budget.link
                and item.count == budget.originalCount - budget.completed)
            if item and intended and not item.locked and not item.bound and item.link then
                item.depositLimit = budget and budget.remaining or item.count
                local tab, routeEvidence, conflict =
                    GBO:ResolveDepositRoute(routing, item)
                if conflict then
                    if not conflictedItemIDs[conflict.itemID] then
                        conflictedItemIDs[conflict.itemID] = true
                        table.insert(conflicts, conflict)
                    end
                elseif tab then
                    item.targetTab = tab
                    item.routeEvidence = routeEvidence
                    item.planCategoryKey =
                        item.categoryKey or ("item:" .. tostring(item.itemID))
                    table.insert(items, item)
                end
            end
        end
    end
    table.sort(items, function(left, right)
        if left.targetTab ~= right.targetTab then
            return left.targetTab < right.targetTab
        end
        if left.bag ~= right.bag then
            return left.bag < right.bag
        end
        return left.slot < right.slot
    end)
    return items, conflicts
end

local function requiredDepositTabs(scopeTab)
    local routing = enabledProfileRouting()
    local sources = readEligibleBagItems(routing)
    local seen, tabs = {}, {}
    for _, source in ipairs(sources) do
        local tab = source.targetTab
        local _, _, view, deposit = GetGuildBankTabInfo(tab)
        if (not scopeTab or tab == scopeTab) and view and deposit and not seen[tab] then
            seen[tab] = true
            tabs[#tabs + 1] = tab
        end
    end
    table.sort(tabs)
    return tabs
end

-- Reuse only a recently verified tab in this bank session. Any subsequent bank
-- event invalidates the certificate; live signatures and move guards still apply.
local function canReuseDepositPreview(scopeTab)
    local certificate = depositor.previewVerification
    if GBO:IsBankReadPending() or not certificate
        or certificate.revision ~= GBO:GetBankActivityRevision() then return false end
    for _, tab in ipairs(requiredDepositTabs(scopeTab)) do
        local checked = certificate.tabs[tab]
        if not checked or not checked.signature
            or now() - checked.at > GBO.defaults.depositPreviewMaxAge
            or checked.signature ~= GBO:GetBankTabSignature(tab)
        then return false end
    end
    return true
end

local function cloneBankSlots(tab)
    local slots = {}
    local empty = {}
    for slot = 1, GBO.MAX_SLOTS do
        local item = GBO:ReadSlot(tab, slot)
        if item.link and not item.locked then
            local _, _, _, _, _, _, _, maxStack = getItemInfo(item.link)
            slots[slot] = {
                itemID = item.itemID,
                link = item.link,
                count = item.count,
                maxStack = maxStack or 1,
            }
        elseif not item.link and not item.locked then
            table.insert(empty, slot)
        end
    end
    return slots, empty
end

local function addPlannedMove(tabPlan, source, sourceCount, amount, targetSlot, target)
    table.insert(tabPlan.operations, {
        sourceBag = source.bag,
        sourceSlot = source.slot,
        sourceItemID = source.itemID,
        sourceLink = source.link,
        sourceCountBefore = sourceCount,
        amount = amount,
        targetTab = source.targetTab,
        targetSlot = targetSlot,
        targetItemID = target and target.itemID or nil,
        targetCountBefore = target and target.count or 0,
    })
    tabPlan.moves = tabPlan.moves + 1
    tabPlan.itemCount = tabPlan.itemCount + amount
    tabPlan.categoryCounts[source.planCategoryKey] =
        (tabPlan.categoryCounts[source.planCategoryKey] or 0) + amount
end

local function planTab(profile, tab, sources)
    local name, _, isViewable, canDeposit = GetGuildBankTabInfo(tab)
    local tabPlan = {
        tab = tab,
        name = name,
        label = profile.label ~= "" and profile.label or name or ("Tab " .. tab),
        viewable = isViewable and true or false,
        canDeposit = canDeposit and true or false,
        moves = 0,
        itemCount = 0,
        sourceStacks = 0,
        skippedItems = 0,
        operations = {},
        categoryCounts = {},
    }

    if not tabPlan.viewable or not tabPlan.canDeposit then
        for _, source in ipairs(sources) do
            tabPlan.skippedItems = tabPlan.skippedItems + source.count
        end
        return tabPlan
    end

    local bankSlots, emptySlots = cloneBankSlots(tab)
    local emptyPosition = 1
    for _, source in ipairs(sources) do
        local remaining = math.min(source.count, source.depositLimit or source.count)
        local sourceCount = source.count
        local plannedForSource = false

        for targetSlot = 1, GBO.MAX_SLOTS do
            local target = bankSlots[targetSlot]
            if remaining > 0
                and target
                and target.itemID == source.itemID
                and target.link == source.link
                and target.count < target.maxStack
            then
                local amount = math.min(remaining, target.maxStack - target.count)
                addPlannedMove(
                    tabPlan,
                    source,
                    sourceCount,
                    amount,
                    targetSlot,
                    target
                )
                target.count = target.count + amount
                remaining = remaining - amount
                sourceCount = sourceCount - amount
                plannedForSource = true
            end
        end

        if remaining > 0 then
            local targetSlot = emptySlots[emptyPosition]
            if targetSlot then
                emptyPosition = emptyPosition + 1
                addPlannedMove(
                    tabPlan,
                    source,
                    sourceCount,
                    remaining,
                    targetSlot,
                    nil
                )
                bankSlots[targetSlot] = {
                    itemID = source.itemID,
                    link = source.link,
                    count = remaining,
                    maxStack = source.maxStack,
                }
                sourceCount = sourceCount - remaining
                remaining = 0
                plannedForSource = true
            end
        end

        if plannedForSource then
            tabPlan.sourceStacks = tabPlan.sourceStacks + 1
        end
        tabPlan.skippedItems = tabPlan.skippedItems + remaining
    end
    return tabPlan
end

local function buildDepositPlan()
    local routing, profiles = enabledProfileRouting()
    local sources, routingConflicts = readEligibleBagItems(routing)
    local byTab = {}
    for tab in pairs(profiles) do
        byTab[tab] = {}
    end
    for _, source in ipairs(sources) do
        table.insert(byTab[source.targetTab], source)
    end

    local plan = {
        builtAt = now(),
        tabs = {},
        order = {},
        totalMoves = 0,
        totalItems = 0,
        totalStacks = 0,
        skippedItems = 0,
        routingConflicts = routingConflicts,
    }
    for tab = 1, GetNumGuildBankTabs() do
        local profile = profiles[tab]
        if profile then
            local tabPlan = planTab(profile, tab, byTab[tab] or {})
            plan.tabs[tab] = tabPlan
            table.insert(plan.order, tab)
            plan.totalMoves = plan.totalMoves + tabPlan.moves
            plan.totalItems = plan.totalItems + tabPlan.itemCount
            plan.totalStacks = plan.totalStacks + tabPlan.sourceStacks
            plan.skippedItems = plan.skippedItems + tabPlan.skippedItems
        end
    end
    return plan
end

local function filterDepositPlan(plan, selectedTabs)
    local filtered = {
        builtAt = plan and plan.builtAt,
        tabs = {},
        order = {},
        totalMoves = 0,
        totalItems = 0,
        totalStacks = 0,
        skippedItems = 0,
        routingConflicts = {},
    }
    if not plan then
        return filtered
    end

    for _, plannedTab in ipairs(plan.order) do
        if not selectedTabs or selectedTabs[plannedTab] then
            local tabPlan = plan.tabs[plannedTab]
            filtered.tabs[plannedTab] = tabPlan
            table.insert(filtered.order, plannedTab)
            filtered.totalMoves = filtered.totalMoves + tabPlan.moves
            filtered.totalItems = filtered.totalItems + tabPlan.itemCount
            filtered.totalStacks = filtered.totalStacks + tabPlan.sourceStacks
            filtered.skippedItems = filtered.skippedItems + tabPlan.skippedItems
        end
    end
    for _, conflict in ipairs(plan.routingConflicts or {}) do
        local included = not selectedTabs
        if selectedTabs then
            for _, conflictTab in ipairs(conflict.tabs) do
                if selectedTabs[conflictTab] then
                    included = true
                    break
                end
            end
        end
        if included then
            table.insert(filtered.routingConflicts, conflict)
        end
    end
    return filtered
end

function GBO:GetDepositNotice() return depositor.notice end

function GBO:GetDepositScanProgress()
    if depositor.scanning then
        local total = #depositor.scanTabs
        local completed = math.min(total, depositor.scanPosition - 1)
        return {total = total, completed = completed, tab = depositor.scanTabs[depositor.scanPosition],
            message = depositor.preview and "Scanning bags and destinations..." or "Preparing deposits...",
            detail = string.format("Checking destination %d of %d (bank tab %s)",
                math.min(completed + 1, total), total, tostring(depositor.scanTabs[depositor.scanPosition] or "?"))}
    elseif depositor.previewQueued then
        return {total = 0, completed = 0, message = "Scanning bags...", detail = "Finding items to deposit..."}
    end
end

function GBO:IsDepositPreviewPending()
    return depositor.previewQueued or (depositor.scanning and depositor.preview)
end

function GBO:CancelDepositPreview(owner)
    if owner == depositor then return end
    depositor.notice = nil
    depositor.idleRefreshGeneration = depositor.idleRefreshGeneration + 1
    depositor.previewQueued = false
    if depositor.scanning and depositor.preview then
        self:CancelBankRead(depositor)
        depositor.scanning = false
        depositor.generation = depositor.generation + 1
    end
end

function GBO:GetDepositPlan()
    return depositor.plan
end

function GBO:GetFirstDepositRoutingConflict()
    local plan = depositor.plan
    return plan
        and plan.routingConflicts
        and plan.routingConflicts[1]
        or nil
end

function GBO:GetDepositPlanScope(tab)
    local plan = depositor.plan
    if not plan then
        return nil
    end

    local selectedTabs
    if tab ~= nil then
        selectedTabs = {}
        local selectedTab = tonumber(tab)
        if selectedTab then
            selectedTabs[selectedTab] = true
        end
    end
    local scoped = filterDepositPlan(plan, selectedTabs)
    local destinationCount = 0
    for _, plannedTab in ipairs(scoped.order) do
        if scoped.tabs[plannedTab].moves > 0 then
            destinationCount = destinationCount + 1
        end
    end
    return {
        totalMoves = scoped.totalMoves,
        totalItems = scoped.totalItems,
        destinationCount = destinationCount,
        routingConflictCount = #scoped.routingConflicts,
    }
end

function GBO:GetDepositPlanSummary()
    if depositor.scanning then
        return "Scanning bags and assigned tabs..."
    end
    local plan = depositor.plan
    if not plan or plan.totalMoves == 0 then
        return nil
    end
    local destinationCount = 0
    for _, tab in ipairs(plan.order) do
        if plan.tabs[tab].moves > 0 then
            destinationCount = destinationCount + 1
        end
    end
    return string.format(
        "%d items in %d deposits across %d tab%s",
        plan.totalItems,
        plan.totalMoves,
        destinationCount,
        destinationCount == 1 and "" or "s"
    )
end

local queryNextPlanTab

local function finishPlanRefresh(generation)
    if depositor.generation ~= generation or not depositor.scanning then
        return
    end
    -- A bag change during preflight may introduce another destination. Include
    -- it before handing a ready plan to the execution callback.
    for _, tab in ipairs(requiredDepositTabs(depositor.scanScope)) do
        if not depositor.scanChecked[tab] then
            depositor.scanTabs[#depositor.scanTabs + 1] = tab
        end
    end
    if depositor.scanTabs[depositor.scanPosition] then
        queryNextPlanTab(generation)
        return
    end
    depositor.scanning = false
    depositor.previewVerification = {revision = GBO:GetBankActivityRevision(), tabs = depositor.scanChecked}
    depositor.plan = buildDepositPlan()
    if GBO.RequestUIRefresh then GBO:RequestUIRefresh() end
    local callback = depositor.scanCallback
    depositor.scanCallback = nil
    if callback then
        callback(depositor.plan)
    end
end

queryNextPlanTab = function(generation)
    if depositor.generation ~= generation or not depositor.scanning then
        return
    end
    if not GBO:IsBankOpen() then
        depositor.scanning = false
        return
    end

    local tab = depositor.scanTabs[depositor.scanPosition]
    if not tab then
        finishPlanRefresh(generation)
        return
    end

    if GBO.RequestUIRefresh then GBO:RequestUIRefresh() end
    local started, reason = GBO:ReadBankTab(depositor, tab, function(ok, errorMessage)
        if depositor.generation ~= generation or not depositor.scanning then return end
        if not ok then
            depositor.scanning = false
            depositor.scanCallback = nil
            depositor.notice = errorMessage
            GBO.lastOutcome = { ok = false, type = "deposit", reason = errorMessage }
            GBO:Print(errorMessage)
            if GBO.RequestUIRefresh then GBO:RequestUIRefresh() end
            return
        end
        depositor.scanChecked[tab] = {at = now(), signature = GBO:GetBankTabSignature(tab)}
        depositor.scanPosition = depositor.scanPosition + 1
        queryNextPlanTab(generation)
    end)
    if not started then
        depositor.scanning = false
        depositor.scanCallback = nil
        depositor.notice = reason
        if GBO.RequestUIRefresh then GBO:RequestUIRefresh() end
        GBO:Print(reason)
    end
end

function GBO:RefreshDepositPlan(callback, editablePreview, scopeTab)
    if depositor.running or not self:IsBankOpen() then
        return false
    end
    if self:IsVerificationRunning() or self:IsDiagnosticRunning()
        or self:IsScanRunning()
        or (self.IsSortRunning and self:IsSortRunning())
    then
        return false
    end

    self:CancelBankRead(depositor)
    depositor.previewVerification = nil
    depositor.previewQueued = false
    if not editablePreview then depositor.notice = nil end
    depositor.preview = editablePreview and true or false
    depositor.generation = depositor.generation + 1
    local generation = depositor.generation
    depositor.plan = nil
    depositor.scanCallback = callback
    depositor.scanScope = tonumber(scopeTab)
    depositor.scanTabs = requiredDepositTabs(depositor.scanScope)
    depositor.scanPosition = 1
    depositor.scanChecked = {}

    depositor.scanning = true
    if GBO.RequestUIRefresh then GBO:RequestUIRefresh() end
    queryNextPlanTab(generation)
    return true
end

local function buildReport(ok, reason)
    local client = GBO.client or {}
    local routingConflicts = depositor.routingConflicts or {}
    local firstRoutingConflict = routingConflicts[1]
    local firstRoutingConflictTabs = {}
    for _, tab in ipairs(firstRoutingConflict and firstRoutingConflict.tabs or {}) do
        table.insert(firstRoutingConflictTabs, tostring(tab))
    end
    local lines = {
        "Guild Bank Organizer smart deposit report",
        string.format("addon=%s", GBO.version),
        string.format(
            "client=%s build=%s interface=%s",
            tostring(client.version or "?"),
            tostring(client.build or "?"),
            tostring(client.interfaceVersion or "?")
        ),
        string.format("realm=%s player=%s", tostring(GetRealmName()), tostring(UnitName("player"))),
        string.format(
            "result=%s stage=%s reason=%s",
            ok and "PASS" or "FAIL",
            tostring(depositor.stage or "?"),
            tostring(reason)
        ),
        string.format(
            "planned=%d issued=%d confirmed=%d retries=%d items=%d average=%.3fs skipped=%d",
            depositor.estimatedTotal or 0,
            depositor.issued,
            depositor.confirmed,
            depositor.retries or 0,
            depositor.depositedItems,
            depositor.averageSeconds or 0,
            depositor.skippedItems or 0
        ),
        string.format("preflightSeconds=%.3f preflightTabs=%d reusedPreview=%s",
            depositor.preflightSeconds or 0, depositor.preflightTabCount or 0, tostring(depositor.reusedPreview or false)),
        string.format("intendedItems=%d unresolvedItems=%d",
            depositor.intendedItems or 0, outstandingItems()),
        string.format(
            "routingConflicts=%d firstRoutingConflictItemID=%s firstRoutingConflictTabs=%s",
            #routingConflicts,
            tostring(firstRoutingConflict and firstRoutingConflict.itemID or "none"),
            #firstRoutingConflictTabs > 0
                and table.concat(firstRoutingConflictTabs, ",")
                or "none"
        ),
        string.format("bagEvents=%d slotEvents=%d uiErrors=%d %s",
            depositor.bagEvents,
            depositor.slotEvents,
            #depositor.uiErrors,
            GBO:GetLatencySummary()
        ),
        "timeline:",
    }
    for _, entry in ipairs(depositor.timeline) do
        table.insert(lines, entry)
    end
    local report = table.concat(lines, "\n")
    return report, {
        type = "deposit",
        savedAt = GetServerTime(),
        ok = ok,
        reason = reason,
        issuedMoves = depositor.issued,
        confirmedMoves = depositor.confirmed,
        retries = depositor.retries or 0,
        depositedItems = depositor.depositedItems,
        intendedItems = depositor.intendedItems,
        unresolvedItems = outstandingItems(),
        averageMoveSeconds = depositor.averageSeconds,
        skippedItems = depositor.skippedItems,
        routingConflictCount = #routingConflicts,
        firstRoutingConflict = firstRoutingConflict,
        report = report,
    }
end

local function checkDepositResult()
    for _, target in pairs(depositor.targets or {}) do
        local actual = GBO:ReadSlot(target.tab, target.slot)
        if actual.link ~= target.link or actual.count ~= target.count or actual.locked then
            return false, "verification incomplete: deposited contents changed during final refresh"
        end
    end
    for _, budget in pairs(depositor.budgets or {}) do
        if budget.remaining == 0 then
            local actual = readBagSlot(budget.bag, budget.slot)
            local count = budget.originalCount - budget.completed
            if (count == 0 and actual) or (count > 0 and (not actual
                or actual.link ~= budget.link or actual.count ~= count or actual.locked)) then
                return false, "verification incomplete: bag contents changed during final refresh"
            end
        end
    end
    return true
end

local function finishDeposit(ok, reason)
    if not depositor.running then
        return
    end
    addTimeline(string.format("FINISH %s: %s", ok and "PASS" or "FAIL", reason))
    local report, savedRun = buildReport(ok, reason)
    GBO:CancelBankRead(depositor)
    depositor.running = false
    if GBO.RequestUIRefresh then GBO:RequestUIRefresh() end
    depositor.generation = depositor.generation + 1
    depositor.plan = nil
    depositor.previewVerification = nil
    depositor.notice = not ok and reason or nil
    local tabs = {}
    for tab in pairs(depositor.selectedTabs or {}) do tabs[#tabs + 1] = tab end
    table.sort(tabs)
    GBO.verificationRequest = {tabs = tabs, report = report, check = function()
        local valid, why = checkDepositResult()
        if not valid then return false, why end
        if outstandingItems() > 0 or (depositor.skippedItems or 0) > 0 then
            return false, "intended items remain unresolved; start a new deposit to continue"
        end
        return true, "refreshed bank and bag contents match the confirmed deposits"
    end}
    GBO.lastReport = report
    GBO.lastOutcome = {
        ok = ok,
        reason = reason,
        type = "deposit",
    }
    GBO:SaveRun(savedRun)
    GBO:Print(string.format(
        "%s: %s. %d items in %d confirmed deposits.",
        ok and "Deposit complete" or "Deposit stopped",
        reason,
        depositor.depositedItems,
        depositor.confirmed
    ))
    GBO:QueueDepositPreview()
end

local function expectedBankTarget(move)
    local target = GBO:ReadSlot(move.targetTab, move.targetSlot)
    return target
        and not target.locked
        and target.link == move.sourceLink
        and target.itemID == move.sourceItemID
        and target.count == move.targetCountBefore + move.amount
end

local function unchangedBankTarget(move)
    local target = GBO:ReadSlot(move.targetTab, move.targetSlot)
    if not target or target.locked then
        return false
    end
    if move.targetItemID then
        return target.itemID == move.targetItemID
            and target.count == move.targetCountBefore
            and target.link == move.sourceLink
    end
    return target.link == nil
end

function GBO:RetryUnchangedDeposit()
    if not depositor.running
        or depositor.stage ~= "waiting"
        or not depositor.retryPending
    then
        return
    end

    local move = depositor.move
    local source = readBagSlot(move.sourceBag, move.sourceSlot)
    local expectedSourceCount = move.sourceCountBefore - move.amount
    if sameBagItem(source, move.sourceItemID, expectedSourceCount)
        and (not source or (not source.locked and source.link == move.sourceLink))
        and expectedBankTarget(move)
    then
        depositor.retryPending = nil
        self:CheckDepositMove()
        return
    end

    if not sameBagItem(source, move.sourceItemID, move.sourceCountBefore)
        or source.locked
        or not unchangedBankTarget(move)
        or self:GetCursorType()
    then
        finishDeposit(
            false,
            "deposit timed out and state changed while preparing a safe retry"
        )
        return
    end

    if depositor.stopRequested then
        finishDeposit(false, "stopped by user; unconfirmed deposit was not retried")
        return
    end
    move.retryCount = (move.retryCount or 0) + 1
    depositor.retries = depositor.retries + 1
    depositor.retryPending = nil
    addTimeline(string.format(
        "safe retry %d: source and destination remained unchanged after refresh",
        move.retryCount
    ))
    self:IssueDepositMove(move, true)
end

local function changedPlannedSource(activeMove)
    local activeKey = activeMove and sourceKey(activeMove.sourceBag, activeMove.sourceSlot)
    for key, budget in pairs(depositor.budgets or {}) do
        if budget.remaining > 0 and key ~= activeKey then
            local source = readBagSlot(budget.bag, budget.slot)
            if not source or (not source.locked and (source.link ~= budget.link
                or source.count ~= budget.originalCount - budget.completed or source.bound)) then
                return true
            end
        end
    end
    return false
end

local function changedBagsReason()
    return "bag contents changed; scan again to continue"
end

function GBO:CheckDepositMove()
    if not depositor.running or depositor.stage ~= "waiting" then
        return
    end
    if not self:IsBankOpen() then
        finishDeposit(false, "guild bank closed during deposit")
        return
    end
    if self:GetCursorType() then
        ClearCursor()
        finishDeposit(false, "deposit left an item on the cursor")
        return
    end

    local move = depositor.move
    if changedPlannedSource(move) then
        depositor.stopRequested = true
        depositor.stopReason = changedBagsReason()
        if self.RequestUIRefresh then self:RequestUIRefresh() end
    end
    local source = readBagSlot(move.sourceBag, move.sourceSlot)
    local expectedSourceCount = move.sourceCountBefore - move.amount
    if sameBagItem(source, move.sourceItemID, expectedSourceCount)
        and (not source or (not source.locked and source.link == move.sourceLink))
        and expectedBankTarget(move)
    then
        local elapsed = math.max(0, now() - depositor.moveIssuedAt)
        depositor.confirmed = depositor.confirmed + 1
        depositor.depositedItems = depositor.depositedItems + move.amount
        local budget = depositor.budgets[sourceKey(move.sourceBag, move.sourceSlot)]
        depositor.blockedSince = nil
        budget.completed = budget.completed + move.amount
        budget.remaining = budget.remaining - move.amount
        depositor.targets[tostring(move.targetTab) .. ":" .. tostring(move.targetSlot)] = {
            tab = move.targetTab, slot = move.targetSlot, link = move.sourceLink,
            count = move.targetCountBefore + move.amount,
        }
        depositor.totalSeconds = depositor.totalSeconds + elapsed
        depositor.averageSeconds = depositor.totalSeconds / depositor.confirmed
        addTimeline(string.format(
            "confirmed deposit %d: bag %d/%d -> T%d/S%d amount=%d in %.3fs",
            depositor.confirmed,
            move.sourceBag,
            move.sourceSlot,
            move.targetTab,
            move.targetSlot,
            move.amount,
            elapsed
        ))
        depositor.move = nil
        depositor.moveIssuedAt = nil
        depositor.retryPending = nil
        if depositor.stopRequested then
            finishDeposit(false, depositor.stopReason or "stopped by user after the active deposit settled")
        else
            depositor.stage = "planning"
            schedule(self.defaults.depositQuietPeriod, function()
                GBO:PlanNextDeposit()
            end)
        end
        return
    end

    if depositor.retryPending then
        return
    end

    if now() - depositor.moveIssuedAt >= self.defaults.operationTimeout then
        if depositor.stopRequested then
            finishDeposit(false, (depositor.stopReason or "stopped by user") .. "; active deposit remains unconfirmed")
            return
        end
        if (move.retryCount or 0) < self.defaults.depositMaxRetries then
            depositor.retryPending = true
            addTimeline(string.format(
                "deposit timed out; refreshing T%d before one unchanged-state retry",
                move.targetTab
            ))
            local started, reason = self:ReadBankTab(depositor, move.targetTab, function(ok, errorMessage)
                if not depositor.running then return end
                if ok then GBO:RetryUnchangedDeposit()
                else finishDeposit(false, errorMessage) end
            end)
            if not started then finishDeposit(false, reason) end
            return
        end
        finishDeposit(false, "deposit did not reach its expected bag and bank state")
        return
    end
    schedule(self.defaults.depositPollInterval, function()
        GBO:CheckDepositMove()
    end)
end

function GBO:IssueDepositMove(move, isRetry)
    if not depositor.running then
        return
    end
    if depositor.stopRequested then
        finishDeposit(false, "stopped by user")
        return
    end
    local allowed, reason = self:CheckBankAction(move.targetTab, false, self.isForever)
    if not allowed then finishDeposit(false, reason); return end
    if depositor.issued >= self.defaults.depositMaxMoves then
        finishDeposit(false, "deposit safety limit reached")
        return
    end
    if InCombatLockdown and InCombatLockdown() then
        finishDeposit(false, "combat started during deposit")
        return
    end

    local source = readBagSlot(move.sourceBag, move.sourceSlot)
    local target = self:ReadSlot(move.targetTab, move.targetSlot)
    if not sameBagItem(source, move.sourceItemID, move.sourceCountBefore)
        or source.link ~= move.sourceLink or source.bound
    then
        finishDeposit(false, "bag contents changed before a planned deposit")
        return
    end
    if source.locked or target.locked then
        finishDeposit(false, "source or destination became locked")
        return
    end
    if move.targetItemID then
        if target.itemID ~= move.targetItemID
            or target.count ~= move.targetCountBefore
            or target.link ~= move.sourceLink
        then
            finishDeposit(false, "destination stack changed before deposit")
            return
        end
    elseif target.link then
        finishDeposit(false, "empty destination changed before deposit")
        return
    end
    if self:GetCursorType() then
        finishDeposit(false, "cursor must be empty before depositing")
        return
    end

    addTimeline(string.format(
        "%s deposit %d: bag %d/%d -> T%d/S%d amount=%d",
        isRetry and "retry" or "issue",
        depositor.issued + 1,
        move.sourceBag,
        move.sourceSlot,
        move.targetTab,
        move.targetSlot,
        move.amount
    ))
    if move.amount < source.count then
        splitContainerItem(move.sourceBag, move.sourceSlot, move.amount)
    else
        pickupContainerItem(move.sourceBag, move.sourceSlot)
    end
    if not self:GetCursorType() then
        finishDeposit(false, "bag pickup did not place an item on the cursor")
        return
    end

    PickupGuildBankItem(move.targetTab, move.targetSlot)
    depositor.issued = depositor.issued + 1
    if self:GetCursorType() then
        ClearCursor()
        finishDeposit(false, "guild-bank deposit left an item on the cursor")
        return
    end

    depositor.move = move
    depositor.moveIssuedAt = now()
    depositor.retryPending = nil
    depositor.stage = "waiting"
    schedule(self.defaults.depositPollInterval, function()
        GBO:CheckDepositMove()
    end)
end

local function selectedPlan()
    return filterDepositPlan(buildDepositPlan(), depositor.selectedTabs)
end

local function finishVerification()
    if not depositor.running or depositor.stage ~= "verifying" then
        return
    end
    local valid, reason = checkDepositResult()
    if not valid then finishDeposit(false, reason); return end
    local remaining = selectedPlan()
    if remaining.totalMoves > 0 then
        addTimeline("final refresh found additional deposit work; resuming")
        depositor.stage = "planning"
        GBO:PlanNextDeposit()
        return
    end
    depositor.skippedItems = math.max(depositor.initialSkipped or 0, remaining.skippedItems)
    local unresolved = outstandingItems()
    if unresolved > 0 then
        finishDeposit(false, string.format(
            "partial completion: %d intended items remain blocked, changed, or unavailable", unresolved))
    elseif depositor.skippedItems > 0 then
        finishDeposit(false, string.format(
            "partial completion: %d items had no space or deposit access", depositor.skippedItems))
    else
        finishDeposit(true, "all planned items were deposited; refreshed bank state checked")
    end
end

local function queryVerificationTab()
    if not depositor.running or depositor.stage ~= "verifying" then
        return
    end
    local tab = depositor.verifyTabs[depositor.verifyPosition]
    if not tab then
        finishVerification()
        return
    end
    local started, reason = GBO:ReadBankTab(depositor, tab, function(ok, errorMessage)
        if not depositor.running then return end
        if not ok then finishDeposit(false, errorMessage); return end
        depositor.verifyPosition = depositor.verifyPosition + 1
        queryVerificationTab()
    end)
    if not started then finishDeposit(false, reason) end
end

local function settleAndVerify()
    depositor.stage = "settling"
    depositor.finalizeStartedAt = now()
    addTimeline(string.format(
        "settling %.2fs before final server refresh",
        GBO.defaults.depositFinalDelay
    ))
    schedule(GBO.defaults.depositFinalDelay, function()
        depositor.stage = "verifying"
        depositor.verifyTabs = {}
        depositor.verifyPosition = 1
        for tab in pairs(depositor.selectedTabs or {}) do
            table.insert(depositor.verifyTabs, tab)
        end
        table.sort(depositor.verifyTabs)
        queryVerificationTab()
    end)
end

function GBO:PlanNextDeposit()
    if not depositor.running then
        return
    end
    if depositor.stopRequested then
        finishDeposit(false, "stopped by user")
        return
    end
    if not self:IsBankOpen() then
        finishDeposit(false, "guild bank closed during deposit")
        return
    end
    if InCombatLockdown and InCombatLockdown() then
        finishDeposit(false, "combat started during deposit")
        return
    end

    if changedPlannedSource() then
        finishDeposit(false, changedBagsReason())
        return
    end
    depositor.stage = "planning"
    local plan = selectedPlan()
    depositor.estimatedTotal = math.max(depositor.estimatedTotal or 0, depositor.confirmed + plan.totalMoves)
    depositor.estimatedRemaining = plan.totalMoves
    depositor.skippedItems = math.max(depositor.initialSkipped or 0, plan.skippedItems)
    for _, tab in ipairs(plan.order) do
        local tabPlan = plan.tabs[tab]
        if tabPlan.operations[1] then
            self:IssueDepositMove(tabPlan.operations[1])
            return
        end
    end
    if outstandingItems() > 0 then
        depositor.blockedSince = depositor.blockedSince or now()
        if now() - depositor.blockedSince < self.defaults.operationTimeout then
            depositor.stage = "blocked"
            if self.RequestUIRefresh then self:RequestUIRefresh() end
            schedule(0.10, function() GBO:PlanNextDeposit() end)
            return
        end
    end
    settleAndVerify()
end

function GBO:StartDeposit(tab, refreshed)
    if self:IsVerificationRunning() then
        self:Print("Finish or stop Check Again first.")
        return false
    end
    self:CancelDepositPreview()
    self.verificationRequest = nil
    if depositor.running then
        self:Print("A smart-deposit operation is already running.")
        return false
    end
    if depositor.scanning and depositor.preview then
        self:CancelBankRead(depositor)
        depositor.generation = depositor.generation + 1
        depositor.scanning = false
    end
    if depositor.scanning then
        self:Print("Wait for the current Smart Deposit scan to finish.")
        return false
    end
    if self:IsVerificationRunning() or self:IsDiagnosticRunning()
        or self:IsScanRunning()
        or (self.IsSortRunning and self:IsSortRunning())
    then
        self:Print("Stop or finish the current guild-bank operation first.")
        return false
    end
    if not self:IsBankOpen() then
        self:Print("Open the guild bank first.")
        return false
    end
    if InCombatLockdown and InCombatLockdown() then
        self:Print("Smart Deposit cannot start during combat.")
        return false
    end
    if self.isForever then
        local selected = GetCurrentGuildBankTab()
        tab = tab == nil and selected or tonumber(tab)
        if not tab or tab ~= selected then
            self:Print("Select the destination tab before depositing.")
            return false
        end
    end
    if tab ~= nil then
        tab = tonumber(tab)
        if not tab or tab ~= math.floor(tab) or tab < 1 or tab > GetNumGuildBankTabs() then
            self:Print("Select a purchased guild-bank tab first.")
            return false
        end
    end
    if not refreshed then
        depositor.notice = nil
        depositor.preflightStartedAt = now()
        depositor.preflightTabCount = 0
        depositor.reusedPreview = canReuseDepositPreview(tab)
        refreshed = depositor.reusedPreview
    end
    if not refreshed then
        self:Print("Checking deposit destinations...")
        return self:RefreshDepositPlan(function()
            depositor.preflightTabCount = #depositor.scanTabs
            if GBO:IsBankOpen() then
                GBO:StartDeposit(tab, true)
            end
        end, false, tab)
    end

    local plan = buildDepositPlan()
    local selectedTabs = {}
    if tab then
        tab = tonumber(tab)
        if not tab or not plan.tabs[tab] or plan.tabs[tab].moves == 0 then
            self:Print("No planned deposits are available for that tab.")
            return false
        end
        selectedTabs[tab] = true
    else
        for _, plannedTab in ipairs(plan.order) do
            if plan.tabs[plannedTab].moves > 0 then
                selectedTabs[plannedTab] = true
            end
        end
    end
    if not next(selectedTabs) then
        self:Print("No assigned bag items currently have guild-bank space.")
        return false
    end
    local scopedPlan = filterDepositPlan(plan, selectedTabs)
    local routingConflicts = tab
        and scopedPlan.routingConflicts
        or plan.routingConflicts

    depositor.generation = depositor.generation + 1
    depositor.running = true
    if GBO.RequestUIRefresh then GBO:RequestUIRefresh() end
    depositor.preview = false
    depositor.budgets = {}
    depositor.targets = {}
    for _, selectedTab in ipairs(scopedPlan.order) do
        for _, move in ipairs(scopedPlan.tabs[selectedTab].operations) do
            local key = sourceKey(move.sourceBag, move.sourceSlot)
            local budget = depositor.budgets[key]
            if not budget then
                budget = { bag = move.sourceBag, slot = move.sourceSlot,
                    link = move.sourceLink, originalCount = move.sourceCountBefore,
                    remaining = 0, completed = 0 }
                depositor.budgets[key] = budget
            end
            budget.remaining = budget.remaining + move.amount
        end
    end
    depositor.intendedItems = scopedPlan.totalItems
    depositor.initialSkipped = scopedPlan.skippedItems
    depositor.blockedSince = nil
    depositor.scanning = false
    depositor.stage = "planning"
    depositor.startedAt = now()
    depositor.preflightSeconds = now() - (depositor.preflightStartedAt or now())
    depositor.notice = nil
    depositor.selectedTabs = selectedTabs
    depositor.estimatedTotal = scopedPlan.totalMoves
    depositor.estimatedRemaining = scopedPlan.totalMoves
    depositor.issued = 0
    depositor.confirmed = 0
    depositor.depositedItems = 0
    depositor.totalSeconds = 0
    depositor.averageSeconds = nil
    depositor.retries = 0
    depositor.skippedItems = scopedPlan.skippedItems
    depositor.routingConflicts = routingConflicts
    depositor.bagEvents = 0
    depositor.slotEvents = 0
    depositor.uiErrors = {}
    depositor.timeline = {}
    depositor.move = nil
    depositor.retryPending = nil
    depositor.stopRequested = nil
    depositor.stopReason = nil
    self.lastOutcome = nil

    addTimeline(string.format(
        "smart deposit started: %d planned moves for %d items; %.2fs quiet period",
        scopedPlan.totalMoves,
        scopedPlan.totalItems,
        self.defaults.depositQuietPeriod
    ))
    if routingConflicts[1] then
        local conflictTabs = {}
        for _, conflictTab in ipairs(routingConflicts[1].tabs) do
            table.insert(conflictTabs, tostring(conflictTab))
        end
        addTimeline(string.format(
            "routing conflicts=%d; first item=%s tabs=%s",
            #routingConflicts,
            tostring(routingConflicts[1].itemID),
            table.concat(conflictTabs, ",")
        ))
    end
    self:Print(string.format(
        "Smart Deposit: %d items in %d planned deposits.",
        scopedPlan.totalItems,
        scopedPlan.totalMoves
    ))
    self:PlanNextDeposit()
    return true
end

function GBO:AbortDeposit(reason)
    if depositor.scanning and not depositor.running then
        self:CancelBankRead(depositor)
        depositor.generation = depositor.generation + 1
        depositor.scanning = false
        depositor.scanCallback = nil
        if self.RequestUIRefresh then self:RequestUIRefresh() end
        return
    end
    if not depositor.running then
        return
    end
    depositor.stopRequested = true
    if self.RequestUIRefresh then self:RequestUIRefresh() end
    addTimeline("stop requested: " .. tostring(reason or "cancelled"))
    if depositor.stage ~= "waiting" then
        finishDeposit(false, reason or "stopped by user")
    end
end

function GBO:IsDepositRunning()
    return depositor.running
end

function GBO:IsDepositScanning()
    return depositor.scanning and not depositor.preview
end

function GBO:GetDepositProgress()
    if not depositor.running then
        return nil
    end
    local total = depositor.estimatedTotal or 0
    local remaining = math.max(0, total - depositor.confirmed)
    local secondsPerMove = math.max(
        depositor.averageSeconds or 0.15,
        self.defaults.depositPollInterval
    ) + self.defaults.depositQuietPeriod
    local eta = remaining * secondsPerMove + self.defaults.depositFinalDelay
    return {
        stage = depositor.stage,
        stopping = depositor.stopRequested and true or false,
        total = total,
        completed = depositor.confirmed,
        remaining = remaining,
        percent = total > 0 and depositor.confirmed / total or 0,
        etaSeconds = eta,
        etaText = self:FormatSortDuration(eta),
        depositedItems = depositor.depositedItems,
        secondsPerMove = secondsPerMove,
    }
end

function GBO:GetDepositStatus()
    local scanProgress = self:GetDepositScanProgress()
    if scanProgress then return scanProgress.message end
    if depositor.running and depositor.stopRequested then
        return depositor.stopReason and "Stopping: bag contents changed..." or "Stopping after the active deposit..."
    end
    if not depositor.running then
        return self:GetDepositPlanSummary() or "No smart deposits are currently planned."
    end
    local progress = self:GetDepositProgress()
    local stageNames = {
        planning = "Planning deposits",
        blocked = "Waiting for items or space",
        waiting = "Depositing",
        settling = "Finalizing deposits",
        verifying = "Verifying deposits",
    }
    return string.format(
        "%s • %d of %d confirmed",
        stageNames[depositor.stage] or tostring(depositor.stage),
        progress.completed,
        progress.total
    )
end

function GBO:QueueDepositPreview()
    depositor.idleRefreshGeneration = depositor.idleRefreshGeneration + 1
    local token = depositor.idleRefreshGeneration
    depositor.previewQueued = true
    if depositor.scanning and depositor.preview then
        self:CancelBankRead(depositor)
        depositor.scanning = false
        depositor.generation = depositor.generation + 1
    end
    depositor.plan = nil
    if self.RequestUIRefresh then self:RequestUIRefresh() end
    C_Timer.After(0.30, function()
        if token ~= depositor.idleRefreshGeneration then return end
        depositor.previewQueued = false
        if GBO:IsBankOpen()
            and not depositor.running and not depositor.scanning
        then GBO:RefreshDepositPlan(nil, true) end
    end)
end

local function refreshForGuildBank()
    depositor.notice = nil
    depositor.previewVerification = nil
    GBO:QueueDepositPreview()
end

local function clearForGuildBank()
    depositor.notice = nil
    depositor.previewVerification = nil
    GBO:CancelDepositPreview()
    if depositor.running or depositor.scanning then
        GBO:AbortDeposit("bank closed")
    end
    depositor.plan = nil
end

GBO:On("GUILDBANKFRAME_OPENED", refreshForGuildBank)
GBO:On("GUILDBANKFRAME_CLOSED", clearForGuildBank)

GBO:On("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(_, interactionType)
    if GBO:IsGuildBankInteraction(interactionType) then
        refreshForGuildBank()
    end
end)

GBO:On("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", function(_, interactionType)
    if GBO:IsGuildBankInteraction(interactionType) then
        clearForGuildBank()
    end
end)

GBO:On("BAG_UPDATE_DELAYED", function()
    if depositor.running then
        depositor.bagEvents = depositor.bagEvents + 1
        if depositor.stage == "waiting" then
            schedule(0.01, function()
                GBO:CheckDepositMove()
            end)
        end
    elseif GBO:IsBankOpen() and GBO:HasEnabledDepositProfiles()
        and not (depositor.scanning and not depositor.preview) then
        GBO:QueueDepositPreview()
    end
end)

GBO:On("ITEM_UNLOCKED", function()
    if not depositor.running and not (depositor.scanning and not depositor.preview)
        and GBO:IsBankOpen() then GBO:QueueDepositPreview() end
end)

GBO:On("GUILDBANKBAGSLOTS_CHANGED", function()
    if depositor.running then
        depositor.slotEvents = depositor.slotEvents + 1
        if depositor.stage == "waiting" then
            schedule(0.01, function()
                GBO:CheckDepositMove()
            end)
        end
    end
end)

GBO:On("UI_ERROR_MESSAGE", function(_, errorType, message)
    if depositor.running then
        table.insert(depositor.uiErrors, string.format(
            "%s: %s",
            tostring(errorType),
            tostring(message)
        ))
    end
end)
