local _, T = ...
local DAY = 86400
local WEEK = 7 * DAY
local FRAME_BUDGET = 4 -- Milliseconds.
-- A price counts once this share of all listed units is on offer at or below it.
local SIGNIFICANT = .1
local SEARCH_LOWER = strlower or string.lower

-- Each item has a chronological string of "timestamp,unit copper,listed units;".
-- A single string keeps large SavedVariables files from growing three table
-- entries (plus keys and comments) per item per scan.

-- Position of the first point at or after a time, and of the point before it.
-- A binary search, because reading every point of every item would take longer
-- as the history grows.
local function seek(history, time)
    local low, high = 1, #history + 1
    while low < high do
        local after = history:find(";", math.floor((low + high) / 2), true) + 1
        if after >= high then break end
        if tonumber(history:match("^%d+", after)) < time then low = after else high = after end
    end
    local before
    while low < high and tonumber(history:match("^%d+", low)) < time do
        before, low = low, history:find(";", low, true) + 1
    end
    return low, before
end

local function median(values)
    table.sort(values)
    local n = #values
    return math.floor((values[math.floor((n + 1) / 2)] + values[math.floor(n / 2) + 1]) / 2 + .5)
end

-- Replace the points from one time up to another with a median point per period.
-- The point keeps the time of a real scan near the middle of its period.
local function merge(item, from, to, period)
    local history = item.history
    local first = seek(history, from)
    local last = seek(history, to)
    if first == last then return end
    local merged, count = {}, 0
    local bucket, times, prices, units
    local function flush()
        if not bucket then return end
        count = count + #times
        merged[#merged + 1] = ("%d,%.0f,%d;"):format(times[math.floor((#times + 1) / 2)], median(prices), median(units))
    end
    for time, price, listed in history:sub(first, last - 1):gmatch("(%d+),(%d+),(%d+);") do
        time = tonumber(time)
        if math.floor(time / period) ~= bucket then
            flush()
            bucket, times, prices, units = math.floor(time / period), {}, {}, {}
        end
        times[#times + 1], prices[#prices + 1], units[#units + 1] = time, tonumber(price), tonumber(listed)
    end
    flush()
    if #merged == count then return end
    item.history = history:sub(1, first - 1) .. table.concat(merged) .. history:sub(last)
    item.count = item.count - count + #merged
end

local function expire(item, cutoff)
    local start = 1
    while item.count > 10 do
        local _, last, time = item.history:find("^(%d+),%d+,%d+;", start)
        if tonumber(time) >= cutoff then break end
        start = last + 1
        item.count = item.count - 1
    end
    if start > 1 then item.history = item.history:sub(start) end
end

-- Add one item to the totals of a scan. An item that was missing for a while is
-- compared with its last known price.
local function tally(total, price, units, lastPrice)
    total.cap = total.cap + price * units
    total.units = total.units + units
    if not lastPrice then
        total.new = total.new + 1
        return
    end
    total.change = total.change + math.log(price / lastPrice)
    if price > lastPrice then total.up = total.up + 1 end
    if price < lastPrice then total.down = total.down + 1 end
end

local function newTotal()
    return { cap = 0, units = 0, change = 0, new = 0, up = 0, down = 0 }
end

-- The price index is a geometric mean over every known item, each counting the
-- same, with unlisted items unchanged. Prices that move and return then bring the
-- index back too. Weighting by listed value looks tempting, but supply changes with
-- the time of day and makes such an index drift down several percent per day.
--
-- Scans are one string of "timestamp,market cap,units,price index,up,down;".
-- They are small enough to keep forever.
local function addScan(market, now, total)
    local index = market.index
    if market.known > 0 then
        index = index * math.exp(total.change / market.known)
    end
    local scans = market.scans .. string.format("%d,%.0f,%.0f,%.6f,%d,%d;",
        now, total.cap, total.units, index, total.up, total.down)
    market.scans, market.index, market.known = scans, index, market.known + total.new
end

-- Rebuild the totals of scans made before Trader recorded them. Older
-- points are no longer whole scans, so they are left out.
local function backfill(market, now)
    market.scans, market.index, market.known = "", 100, 0
    local totals, stamps = {}, {}
    for _, item in pairs(market.items) do
        local lastPrice
        for stamp, price, units in item.history:gmatch("(%d+),(%d+),(%d+);") do
            stamp, price = tonumber(stamp), tonumber(price)
            if stamp >= now - 30 * DAY then
                if not totals[stamp] then
                    totals[stamp] = newTotal()
                    stamps[#stamps + 1] = stamp
                end
                tally(totals[stamp], price, tonumber(units), lastPrice)
            elseif not lastPrice then
                market.known = market.known + 1
            end
            lastPrice = price
        end
    end
    table.sort(stamps)
    for _, stamp in ipairs(stamps) do addScan(market, stamp, totals[stamp]) end
end

-- Keep every scan for 30 days, then a point per day up to 90 days, then a point per
-- week up to a year. Only whole days and weeks are merged. Starts at login and works
-- for a few milliseconds per frame, so even months of scans never freeze the game.
-- Merged points stay as they are when merged again, so a logout halfway is harmless.
function T.Thin(market, now)
    local function cutoffs(time)
        return math.floor((time - 30 * DAY) / DAY) * DAY, math.floor((time - 90 * DAY) / WEEK) * WEEK
    end
    local daily, weekly = cutoffs(now)
    local oldDaily, oldWeekly = 0, 0
    if market.thinned then oldDaily, oldWeekly = cutoffs(market.thinned) end
    if daily <= oldDaily then return end
    -- A scan may add or replace items between frames. Keep only the IDs.
    local ids, index = {}, 0
    for id in pairs(market.items) do ids[#ids + 1] = id end
    local function batch()
        local stop = debugprofilestop() + FRAME_BUDGET
        while index < #ids do
            index = index + 1
            local item = market.items[ids[index]]
            -- Days first, so that a week always weighs its days equally.
            merge(item, oldDaily, daily, DAY)
            if weekly > oldWeekly then merge(item, oldWeekly, weekly, WEEK) end
            expire(item, now - 365 * DAY)
            if debugprofilestop() >= stop then
                C_Timer.After(0, batch)
                return
            end
        end
        market.thinned = now
    end
    batch()
end

function T.OpenMarket(db, key, now)
    db.markets = db.markets or {}
    local market = db.markets[key] or {
        items = {}, favorites = {}, slots = {}, active = 1, days = 0,
    }
    db.markets[key] = market
    if not market.scans then backfill(market, now) end
    T.db, T.market = db, market
    return market
end

local function setDetails(item, name, icon)
    if name and name ~= "" then item.name = name end
    if icon and icon > 0 then item.icon = icon end
end

function T.Remember(id, name, icon)
    local items = T.market.items
    local item = items[id]
    if not item then
        item = { history = "", count = 0 }
        items[id] = item
    end
    setDetails(item, name, icon)
    return item
end

function T.Name(id)
    return T.market.items[id].name or ("Item #" .. id)
end

function T.AddListing(snapshot, id, count, buyout, name, icon)
    if not id or id <= 0 or not buyout or buyout <= 0 or not count or count <= 0 then return end
    local unit = math.max(1, math.floor(buyout / count + 0.5))
    local quote = snapshot[id]
    if not quote then
        quote = { units = 0, asks = {} }
        snapshot[id] = quote
    end
    quote.asks[unit] = (quote.asks[unit] or 0) + count
    quote.units = quote.units + count
    quote.name = quote.name or name
    quote.icon = quote.icon or icon
end

-- Walk up from the cheapest ask, past stacks too small to set the market.
local function marketPrice(quote)
    local prices, offered = {}, 0
    for price in pairs(quote.asks) do prices[#prices + 1] = price end
    table.sort(prices)
    for _, price in ipairs(prices) do
        offered = offered + quote.asks[price]
        if offered / quote.units >= SIGNIFICANT then return price end
    end
end

-- Prepare all prices, history strings and totals before touching saved data.
-- A failure even on the last item must leave the previous scan intact.
function T.Record(snapshot, now, listings)
    local market = T.market
    if not next(snapshot) or (market.last and market.last >= now) then return false end

    local items, first, most, unique, total = {}, nil, 0, 0, newTotal()
    for id, quote in pairs(snapshot) do
        local old = market.items[id] or { history = "", count = 0 }
        local price = marketPrice(quote)
        tally(total, price, quote.units, old.price)
        local item = {
            name = old.name, icon = old.icon, previous = old.price, price = price, seen = now,
            history = old.history .. string.format("%d,%.0f,%d;", now, price, quote.units),
            count = old.count + 1,
        }
        setDetails(item, quote.name, quote.icon)
        items[id] = item
        unique = unique + 1
        if quote.units > most then first, most = id, quote.units end
    end
    -- Reuse unlisted items and swap the complete table in one step.
    for id, item in pairs(market.items) do
        if not items[id] then items[id] = item end
    end
    local assignFirst = not next(market.slots)
    addScan(market, now, total)
    market.items, market.last, market.listings, market.unique = items, now, listings, unique
    if assignFirst then market.slots[1] = first end
    return true
end

local function cutoffFor(days, now)
    return days == 0 and 0 or now - days * DAY
end

-- The scans in range, and the latest scan regardless of range. Each scan knows
-- the one before it.
function T.Scans(days, now)
    local result, previous = {}, nil
    local cutoff = cutoffFor(days, now)
    for stamp, cap, units, index, up, down in
        T.market.scans:gmatch("(%d+),(%d+),(%d+),([%d.]+),(%d+),(%d+);") do
        local scan = {
            time = tonumber(stamp), cap = tonumber(cap), units = tonumber(units),
            index = tonumber(index), up = tonumber(up), down = tonumber(down), previous = previous,
        }
        if scan.time >= cutoff then result[#result + 1] = scan end
        previous = scan
    end
    return result, previous
end

function T.Series(id, days, now)
    local result = {}
    local cutoff = cutoffFor(days, now)
    for stamp, price, units in T.market.items[id].history:gmatch("(%d+),(%d+),(%d+);") do
        stamp = tonumber(stamp)
        if stamp >= cutoff then
            result[#result + 1] = { time = stamp, value = tonumber(price), units = tonumber(units) }
        end
    end
    return result
end

-- The mean price over the last days, with each price counting for the time until
-- the next scan. A day with many scans then weighs no more than a day with one,
-- and a patch is left behind within days. The scan before the window sets the
-- price until the first one in it. Needs a scan inside the window.
function T.Average(id, days, now)
    local history = T.market.items[id].history
    local cutoff = now - days * DAY
    local first, before = seek(history, cutoff)
    if first > #history then return nil end
    local sum, span, time, price = 0, 0
    for stamp, copper in history:sub(before or first):gmatch("(%d+),(%d+),%d+;") do
        stamp, copper = tonumber(stamp), tonumber(copper)
        if time then
            sum, span = sum + price * (stamp - time), span + stamp - time
        end
        time, price = math.max(stamp, cutoff), copper
    end
    sum, span = sum + price * (now - time), span + now - time
    -- A scan made right now is the whole window.
    return span > 0 and math.floor(sum / span + .5) or price
end

function T.ToggleFavorite(id)
    local favorites = T.market.favorites
    favorites[id] = not favorites[id] or nil
end

function T.Search(query, favoritesOnly)
    local matches, rank, names = {}, {}, {}
    local term = SEARCH_LOWER(query:match("^%s*(.-)%s*$"))
    local numeric = tonumber(term)
    for id in pairs(favoritesOnly and T.market.favorites or T.market.items) do
        local name = SEARCH_LOWER(T.Name(id))
        local start = name:find(term, 1, true)
        if start or id == numeric then
            matches[#matches + 1] = id
            names[id] = name
            rank[id] = (name == term or id == numeric) and 1 or (start == 1 and 2 or 3)
        end
    end
    table.sort(matches, function(a, b)
        if rank[a] ~= rank[b] then return rank[a] < rank[b] end
        if names[a] ~= names[b] then return names[a] < names[b] end
        return a < b
    end)
    return matches
end
