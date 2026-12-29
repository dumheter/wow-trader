local _, T = ...
local AH = C_AuctionHouse
local COOLDOWN = 15 * 60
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

local function finish(message, saved)
    job = nil
    T.scanMessage = message
    T.scanCompletedAt = saved and GetTime()
    refreshScan(saved)
end

function T.LeaveAuctionHouse()
    T.atAuction = false
    finish(nil)
end

-- Replication gives prices immediately, but the client may still be fetching
-- names. Resolve each missing name once per item, independent of price history.
local pending = {}
local refreshQueued
function T.ItemLoaded(id, success)
    if not pending[id] then return end
    pending[id] = nil
    if not success then return end
    T.Remember(id, C_Item.GetItemNameByID(id), C_Item.GetItemIconByID(id))
    if not refreshQueued then
        refreshQueued = true
        C_Timer.After(0.5, function()
            refreshQueued = false
            T.Refresh()
        end)
    end
end

function T.ResolveNames()
    local missing = {}
    for id, item in pairs(T.market.items) do
        if not item.name then missing[#missing + 1] = id end
    end
    if #missing == 0 then return end
    local function loadBatch()
        for i = 1, math.min(40, #missing) do
            local id = table.remove(missing)
            local name = C_Item.GetItemNameByID(id)
            if name then
                T.Remember(id, name, C_Item.GetItemIconByID(id))
            elseif not pending[id] then
                pending[id] = true
                C_Item.RequestLoadItemDataByID(id)
            end
        end
        if #missing > 0 then C_Timer.After(0.1, loadBatch) else T.Refresh() end
    end
    loadBatch()
end

local function readBatch(scan)
    if job ~= scan then return end
    if AH.GetNumReplicateItems() ~= scan.total then
        finish("Auction list changed. No prices saved.")
        return
    end
    local stop = math.min(scan.index + 1000, scan.total)
    for i = scan.index, stop - 1 do
        local name, icon, count, _, _, _, _, _, _, buyout, _, _, _, _, _, _, id = AH.GetReplicateItemInfo(i)
        T.AddListing(scan.snapshot, id, count, buyout, name, icon)
    end
    scan.index = stop
    if stop < scan.total then
        T.UpdateStatus()
        C_Timer.After(0, function() readBatch(scan) end)
    elseif T.Record(scan.snapshot, scan.time, scan.total) then
        finish(nil, true)
        T.ResolveNames()
    else
        finish("No new buyouts found.")
    end
end

-- REPLICATE_ITEM_LIST_UPDATE also fires for individual cache updates. Only
-- accept the first nonempty response to an observed full-scan request.
function T.ReplicateUpdate()
    if not job or job.total or not T.atAuction then return end
    local total = AH.GetNumReplicateItems()
    if not total or total <= 0 then return end
    job.time = GetServerTime()
    T.db.lastResponse = job.time
    job.index, job.total, job.snapshot = 0, total, {}
    readBatch(job)
end

-- Share the response if another add-on already used the account's scan.
function T.RequestObserved()
    if not T.atAuction or job or T.Cooldown() > 0 then return end
    local request = { started = GetTime() }
    job = request
    T.scanMessage, T.scanCompletedAt = nil, nil
    refreshScan()
    C_Timer.After(60, function()
        if job == request and not request.total then
            finish("No response. Another scan may be on cooldown.")
        end
    end)
end

function T.Scan()
    if not T.atAuction or job or T.Cooldown() > 0 then return end
    if not AH.IsThrottledMessageSystemReady() then
        finish("Auction house busy. Try again shortly.")
        return
    end
    T.RequestObserved()
    local ok = pcall(AH.ReplicateItems)
    if not ok then finish("Scan unavailable. Try again later.") end
end
