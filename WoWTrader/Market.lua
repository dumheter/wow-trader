local _, T = ...
local DAY = 86400
-- A price counts once this share of all listed units is on offer at or below it.
local SIGNIFICANT = .1
local SEARCH_LOWER = strlower or string.lower

-- Each item has a chronological string of "timestamp,unit copper,listed units;".
-- A single string keeps large SavedVariables files from growing three table
-- entries (plus keys and comments) per item per scan.
local function prune(item, now)
    local start = 1
    while item.count > 10 do
        local _, last, timestamp = item.history:find("(%d+),%d+,%d+;", start)
        if tonumber(timestamp) >= now - 30 * DAY then break end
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
    if market.known > 0 then
        market.index = market.index * math.exp(total.change / market.known)
    end
    market.known = market.known + total.new
    market.scans = market.scans .. string.format("%d,%.0f,%.0f,%.6f,%d,%d;",
        now, total.cap, total.units, market.index, total.up, total.down)
end

-- Rebuild the totals of scans made before Trader recorded them. Only some items
-- keep points older than the retention period, so those scans are left out.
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

function T.OpenMarket(db, key, now)
    db.markets = db.markets or {}
    local market = db.markets[key] or {
        items = {}, favorites = {}, slots = {}, active = 1, days = 0,
    }
    db.markets[key] = market
    for _, item in pairs(market.items) do prune(item, now) end
    if not market.scans then backfill(market, now) end
    T.db, T.market = db, market
    return market
end

function T.Remember(id, name, icon)
    local items = T.market.items
    local item = items[id]
    if not item then
        item = { history = "", count = 0 }
        items[id] = item
    end
    if name and name ~= "" then item.name = name end
    if icon and icon > 0 then item.icon = icon end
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

-- Publish a finished snapshot in one pass so a cancelled scan has no effect.
function T.Record(snapshot, now, listings)
    local market = T.market
    if not next(snapshot) or (market.last and market.last >= now) then return false end

    local first, most, unique, total = nil, 0, 0, newTotal()
    for id, quote in pairs(snapshot) do
        local item = T.Remember(id, quote.name, quote.icon)
        local price = marketPrice(quote)
        tally(total, price, quote.units, item.price)
        item.history = item.history .. string.format("%d,%.0f,%d;", now, price, quote.units)
        item.count = item.count + 1
        item.previous, item.price, item.seen = item.price, price, now
        unique = unique + 1
        if quote.units > most then first, most = id, quote.units end
    end
    for _, item in pairs(market.items) do prune(item, now) end
    addScan(market, now, total)
    market.last, market.listings, market.unique = now, listings, unique
    if not next(market.slots) then market.slots[1] = first end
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
