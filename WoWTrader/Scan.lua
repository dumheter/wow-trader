local _, T = ...
local AH = C_AuctionHouse
local COOLDOWN = 15 * 60
local TIMEOUT = 60 -- Seconds without a response or progress reading the list.
local job

function T.Cooldown()
    return math.max(0, (T.db.lastResponse or 0) + COOLDOWN - GetServerTime())
end

function T.ScanProgress()
    if job then return GetTime() - job.started, job.index, job.total end
end

local function refreshScan(saved)
    -- The empty list and chart also change their instructions on the first scan.
    if saved or not T.market.last then T.Refresh() else T.UpdateStatus() end
end

local function reset()
    -- The timeout callback may still hold the request until its timer fires.
    if job then job.snapshot = nil end
    job, T.scanMessage, T.scanCompletedAt = nil, nil, nil
end

local function finish(message, saved)
    reset()
    T.house.scanPending = nil
    T.scanMessage = message
    T.scanCompletedAt = saved and GetTime()
    refreshScan(saved)
end

-- Auctioneers belong to the faction whose market they run. The goblins of the
-- neutral auction house have none.
local function houseFaction()
    if not UnitExists("npc") then return end
    local faction = UnitFactionGroup("npc")
    return (faction == "Alliance" or faction == "Horde") and faction or "Neutral"
end

function T.EnterAuctionHouse()
    T.atAuction = true
    if not job then T.SetHouse(houseFaction()) end
    -- Store only an interruption flag, never a partial auction list.
    if not job and T.house.scanPending then
        T.house.scanPending = nil
        T.scanMessage = T.house.last and "Scan interrupted. Previous prices kept."
            or "Scan interrupted. No prices saved."
    end
    T.Refresh()
end

function T.LeaveAuctionHouse()
    if not T.atAuction then return end
    T.atAuction = false
    reset()
    T.SetHouse()
    T.Refresh()
end

-- Names arrive independently of prices. A dropped cache response must not
-- prevent the next scan from requesting that item again.
local pending = {}
local refreshQueued
function T.ItemLoaded(id, success)
    if not pending[id] then return end
    pending[id] = nil
    if not success then return end
    T.Describe(id, C_Item.GetItemNameByID(id), C_Item.GetItemIconByID(id))
    if not refreshQueued then
        refreshQueued = true
        C_Timer.After(0.5, function()
            refreshQueued = false
            T.Refresh()
        end)
    end
end

function T.ResolveNames()
    local missing, listed = {}, {}
    for _, market in pairs(T.db.markets) do
        for id, item in pairs(market.items) do
            if not item.name and not listed[id] then
                listed[id] = true
                missing[#missing + 1] = id
            end
        end
    end
    if #missing == 0 then return end
    local function loadBatch()
        for i = 1, math.min(40, #missing) do
            local id = table.remove(missing)
            local name = C_Item.GetItemNameByID(id)
            if name then
                T.Describe(id, name, C_Item.GetItemIconByID(id))
            elseif not pending[id] or GetTime() >= pending[id] then
                pending[id] = GetTime() + TIMEOUT
                if not pcall(C_Item.RequestLoadItemDataByID, id) then pending[id] = nil end
            end
        end
        if #missing > 0 then C_Timer.After(0.1, loadBatch) else T.Refresh() end
    end
    loadBatch()
end

local function expired(scan)
    if GetTime() < scan.deadline then return false end
    if scan.total then
        finish("Scan timed out. No prices saved.")
    else
        finish("No response. Another scan may be on cooldown.")
    end
    return true
end

local function watch(scan)
    if job ~= scan or expired(scan) then return end
    C_Timer.After(scan.deadline - GetTime(), function() watch(scan) end)
end

local function readBatch(scan)
    local total = AH.GetNumReplicateItems()
    if not scan.total then
        if not total or total <= 0 then return end
        scan.time = GetServerTime()
        -- A response uses the cooldown even if reading it later fails.
        T.db.lastResponse = scan.time
        scan.index, scan.total, scan.snapshot = 0, total, {}
    elseif total ~= scan.total then
        return "Auction list changed. No prices saved."
    end

    local stop = math.min(scan.index + 1000, scan.total)
    for i = scan.index, stop - 1 do
        local name, icon, count, _, _, _, _, _, _, buyout, _, _, _, _, _, _, id = AH.GetReplicateItemInfo(i)
        -- Uncached names/icons and bid-only auctions are normal. A missing
        -- row would silently lower market cap and mark items unlisted.
        if not id or id <= 0 or not count or count < 0 or not buyout or buyout < 0 then
            return "Incomplete auction list. No prices saved."
        end
        T.AddListing(scan.snapshot, id, count, buyout, name, icon)
    end
    scan.index = stop
    if stop < scan.total then return end
    if AH.GetNumReplicateItems() ~= scan.total then
        return "Auction list changed. No prices saved."
    end
    if not T.Record(scan.snapshot, scan.time, scan.total) then
        return "No new buyouts found."
    end
    return nil, true
end

local function advance(scan)
    if job ~= scan or expired(scan) then return end
    local ok, message, saved = pcall(readBatch, scan)
    if not ok then
        finish("Scan failed. No prices saved.")
    elseif saved or message then
        finish(message, saved)
        if saved then T.ResolveNames() end
    elseif scan.total then
        scan.deadline = GetTime() + TIMEOUT
        C_Timer.After(0, function() advance(scan) end)
        T.UpdateStatus()
    end
end

-- REPLICATE_ITEM_LIST_UPDATE also fires for individual cache updates. Only
-- accept the first nonempty response to an observed full-scan request.
function T.ReplicateUpdate()
    if not job or job.total or not T.atAuction then return end
    advance(job)
end

-- Share the response if another add-on already used the account's scan.
function T.RequestObserved()
    if not T.atAuction or job or T.Cooldown() > 0 then return end
    local now = GetTime()
    job = { started = now, deadline = now + TIMEOUT }
    T.house.scanPending = true
    T.scanMessage, T.scanCompletedAt = nil, nil
    watch(job)
    refreshScan()
end

function T.Scan()
    if not T.atAuction or job or T.Cooldown() > 0 then return end
    local ok, ready = pcall(AH.IsThrottledMessageSystemReady)
    if not ok then
        finish("Scan unavailable. Try again later.")
        return
    elseif not ready then
        finish("Auction house busy. Try again shortly.")
        return
    end
    T.market = T.house -- Show the prices that the scan is about to update.
    T.RequestObserved()
    if not pcall(AH.ReplicateItems) then finish("Scan unavailable. Try again later.") end
end
