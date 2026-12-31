-- The Alliance, Horde and neutral auction houses are separate markets.
local mock, T
local function equal(actual, expected) assert(actual == expected, tostring(actual) .. " ~= " .. tostring(expected)) end
local function login(faction)
    local now = mock and mock.now
    LibStub, WoWTraderFrame = nil, nil
    mock, T = dofile("tests/wow.lua")
    mock.now = now or mock.now
    if faction then
        -- Log in again as the other faction.
        mock.player = faction
        mock.fire("PLAYER_LOGIN")
    end
end
local function visit(auctioneer)
    mock.auctioneer = auctioneer
    AuctionHouseFrame:Show()
    mock.fire("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 1)
    mock.fire("AUCTION_HOUSE_SHOW")
    mock.tick()
    LibStub("LibAHTab-1-0"):GetButton("WoWTrader").scripts.OnClick()
end
local function leave()
    mock.fire("AUCTION_HOUSE_CLOSED")
    AuctionHouseFrame:Hide()
end
local function scan(price)
    mock.tick(T.Cooldown())
    mock.auctions = { { id = 5, count = 10, buyout = price * 10 } }
    mock.find("Button", "Scan market").scripts.OnClick()
    mock.fire("REPLICATE_ITEM_LIST_UPDATE")
    assert(T.scanCompletedAt)
end
local function market(faction) return WoWTraderDB.markets["7:" .. faction] end

WoWTraderDB = nil
login()
mock.items[5] = "Iron Bar"
visit("Alliance")
scan(100)
T.ToggleFavorite(5)
leave()
assert(not market("Neutral"))

-- A goblin auctioneer switches to the shared market, with the same watchlist.
visit("Goblin")
equal(T.market, market("Neutral"))
mock.find("FontString", "No scans yet")
assert(T.market.favorites[5] and T.market.slots[1] == 5 and not T.market.items[5].price)
scan(700)
equal(T.market.items[5].price, 700)
equal(market("Alliance").items[5].price, 100)
equal(market("Alliance").items[5].count, 1)

-- Look at the Alliance prices from there. A scan still goes to the shared market.
mock.click("Alliance")
equal(T.market, market("Alliance"))
scan(800)
equal(T.market, market("Neutral"))
equal(T.market.items[5].count, 2)
mock.click("Alliance")
mock.tick(T.Cooldown())
C_AuctionHouse.ReplicateItems() -- Another add-on scans, so the view stays.
mock.auctions[1].buyout = 9000
mock.fire("REPLICATE_ITEM_LIST_UPDATE")
equal(T.market, market("Alliance"))
equal(market("Neutral").items[5].price, 900)
equal(market("Alliance").items[5].count, 1)

-- Away from the auctioneer, the player's own prices apply until another market is
-- chosen, and again once the window closes.
leave()
equal(T.market, market("Alliance"))
SlashCmdList.WOWTRADER()
mock.click("Shared")
equal(T.market, market("Neutral"))
SlashCmdList.WOWTRADER()
equal(T.market, market("Alliance"))

-- An auctioneer the client knows nothing about counts as the player's own.
visit(nil)
equal(T.market, market("Alliance"))
leave()

-- An interrupted scan is reported at the auction house where it happened.
visit("Goblin")
mock.tick(T.Cooldown())
T.Scan()
leave()
visit("Alliance")
equal(T.scanMessage, nil)
leave()
visit("Goblin")
assert(T.scanMessage:find("interrupted"))
leave()

-- A name that arrives late fills in every market that lists the item.
for _, faction in ipairs({ "Alliance", "Neutral" }) do market(faction).items[5].name = nil end
mock.items[5] = nil
T.ResolveNames()
mock.items[5] = "Iron Bar"
mock.fire("ITEM_DATA_LOAD_RESULT", 5, true)
for _, faction in ipairs({ "Alliance", "Neutral" }) do equal(market(faction).items[5].name, "Iron Bar") end

-- A Horde alt has its own market, shares the neutral one and can look at both.
login("Horde")
equal(T.market, market("Horde"))
assert(not next(T.market.items))
SlashCmdList.WOWTRADER()
for _, label in ipairs({ "Horde", "Alliance", "Shared" }) do mock.click(label) end
equal(T.market, market("Neutral"))
SlashCmdList.WOWTRADER()
print("PASS  separate Alliance, Horde and shared auction houses")

-- Data saved before the split. Each scan is a price and a number of items.
local HOUR = 3600
local start = mock.now
local function old(scans)
    WoWTraderDB = nil
    login()
    for i, scan in ipairs(scans) do
        local snapshot = {}
        for id = 1, scan[2] do T.AddListing(snapshot, id, 2, scan[1] * 2, "Item " .. id) end
        if scan[3] then T.AddListing(snapshot, scan[3], 1, 5, "Goblin Item") end
        assert(T.Record(snapshot, start + i * HOUR, 100 * i))
    end
    local result = market("Alliance")
    result.separated = nil
    mock.now = start + 100 * HOUR
    return result
end
local clean = old({ { 10, 30 }, { 12, 29 }, { 11, 31 } })
local scans, index, known = clean.scans, clean.index, clean.known
local history = clean.items[1].history
-- The same scans with two of the neutral auction house in between.
local mixed = old({ { 10, 30 }, { 12, 29 }, { 90, 15, 99 }, { 80, 14 }, { 11, 31 } })
T.ToggleFavorite(1)
login()
mixed = market("Alliance")
local neutral = market("Neutral")
equal(mixed.items[1].history, (history:gsub(start + 3 * HOUR, start + 5 * HOUR)))
equal(mixed.items[1].count, 3)
equal(mixed.items[1].price, 11)
equal(mixed.items[1].previous, 12)
equal(mixed.items[1].seen, start + 5 * HOUR)
equal(mixed.items[99], nil) -- Only ever seen at the neutral auction house.
equal(mixed.scans, (scans:gsub(start + 3 * HOUR, start + 5 * HOUR)))
assert(math.abs(mixed.index - index) < .001 and mixed.known == known)
equal(mixed.listings, 500)
equal(neutral.items[99].price, 5)
equal(neutral.items[1].history, ("%d,90,2;%d,80,2;"):format(start + 3 * HOUR, start + 4 * HOUR))
equal(neutral.items[1].previous, 90)
equal(neutral.items[15].previous, nil)
equal(neutral.items[15].price, 90)
equal(neutral.items[16], nil)
equal(neutral.last, start + 4 * HOUR)
equal(neutral.unique, 14)
assert(neutral.favorites[1])
equal(#T.Scans(0, mock.now), 3)
SlashCmdList.WOWTRADER()
mock.click("Shared")
equal(#T.Scans(0, mock.now), 2)
mock.find("FontString", "Last scan  " .. date("%d %b, %H:%M", neutral.last)) -- Without the unknown auction count.
SlashCmdList.WOWTRADER()
local saved = mixed.items[1].history
login()
equal(market("Alliance").items[1].history, saved)

-- A growing market and one that shrinks for good are left alone.
for _, scans in ipairs({
    { { 10, 5 }, { 10, 12 }, { 10, 30 } },
    { { 10, 30 }, { 10, 12 }, { 10, 13 } },
}) do
    old(scans)
    login()
    equal(#T.Scans(0, mock.now), 3)
    assert(market("Alliance").separated and not market("Neutral"))
end

-- Overview totals from before the last 30 days survive the repair.
old({ { 10, 30 }, { 90, 12 }, { 11, 30 } })
market("Alliance").scans = "1000,5,5,80.000000,0,0;" .. market("Alliance").scans
login()
local first = T.Scans(0, mock.now)
equal(#first, 3)
equal(first[1].index, 80)
print("PASS  old scans of the neutral auction house move out of the faction's history")
