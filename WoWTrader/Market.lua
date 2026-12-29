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

function T.OpenMarket(db, key, now)
    db.markets = db.markets or {}
    local market = db.markets[key] or {
        items = {}, favorites = {}, slots = {}, active = 1, days = 0,
    }
    db.markets[key] = market
    for _, item in pairs(market.items) do prune(item, now) end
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

    local first, most, unique = nil, 0, 0
    for id, quote in pairs(snapshot) do
        local item = T.Remember(id, quote.name, quote.icon)
        local price = marketPrice(quote)
        item.history = item.history .. string.format("%d,%.0f,%d;", now, price, quote.units)
        item.count = item.count + 1
        item.previous, item.price, item.seen = item.price, price, now
        unique = unique + 1
        if quote.units > most then first, most = id, quote.units end
    end
    for _, item in pairs(market.items) do prune(item, now) end
    market.last, market.listings, market.unique = now, listings, unique
    if not next(market.slots) then market.slots[1] = first end
    return true
end

function T.Series(id, days, now)
    local result = {}
    local cutoff = days == 0 and 0 or now - days * DAY
    for stamp, price, units in T.market.items[id].history:gmatch("(%d+),(%d+),(%d+);") do
        stamp = tonumber(stamp)
        if stamp >= cutoff then
            result[#result + 1] = { time = stamp, price = tonumber(price), units = tonumber(units) }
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
