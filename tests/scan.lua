-- Restart the mock client with only its saved database and clock.
local mock, T, market
local function login()
    local now = mock and mock.now
    LibStub, WoWTraderFrame = nil, nil
    mock, T = dofile("tests/wow.lua")
    mock.now = now or mock.now
    market = T.market
    AuctionHouseFrame:Show()
    mock.fire("AUCTION_HOUSE_SHOW")
    SlashCmdList.WOWTRADER()
end
WoWTraderDB = nil
login()

-- A busy market with opposing price and cap movements.
local function record(price, units)
    local snapshot = {}
    T.AddListing(snapshot, 1, units, price * units, "Sample Ore", 1)
    assert(T.Record(snapshot, mock.now, 234567))
    T.Refresh()
    mock.tick(900)
end
record(1000, 400000)
mock.find("FontString", "1 item")
record(1039, 252200)
local W = T.Widgets
local prices = mock.find("FontString", "Prices " .. W.Colored("+3.9%", W.green))
local cap = mock.find("FontString", "Market cap " .. W.Colored("-34.5%", W.red))
assert(prices.x + prices.w < cap.x and cap.x + cap.w <= cap.parent.w)
assert(not prices:IsTruncated() and not cap:IsTruncated())
local stamp = date("%d %b, %H:%M", market.last)
local summary = mock.find("FontString", "Last scan  " .. stamp .. "  •  234,567 auctions")
assert(summary.x + summary.w < prices.x)
summary.IsTruncated = function() return true end
cap.IsTruncated = function() return true end
T.Refresh()
assert(summary.text == stamp .. "  •  234,567 auctions")
assert(cap.text == "Cap " .. W.Colored("-34.5%", W.red))
summary.IsTruncated, cap.IsTruncated = nil, nil
T.Refresh()
print("PASS  scan summary, prices and market cap have separate space")

local history, scans, last = market.items[1].history, market.scans, market.last
local function unchanged()
    assert(not T.ScanProgress() and not T.scanCompletedAt)
    assert(market.last == last and market.scans == scans and market.known == 1)
    assert(market.items[1].history == history and market.items[1].count == 2)
    assert(market.items[1].name == "Sample Ore" and not market.items[2])
end
local function start()
    mock.tick(T.Cooldown())
    assert(mock.find("Button", "Scan market").enabled)
    T.Scan()
    assert(T.ScanProgress() == 0 and market.scanPending)
end
local function update()
    mock.fire("REPLICATE_ITEM_LIST_UPDATE")
end
local function fail() error("simulated failure") end

-- Errors before receiving a list must allow a retry.
for _, key in ipairs({ "IsThrottledMessageSystemReady", "ReplicateItems", "GetNumReplicateItems" }) do
    local original = C_AuctionHouse[key]
    C_AuctionHouse[key] = fail
    T.Scan()
    update()
    C_AuctionHouse[key] = original
    unchanged()
    assert(not market.scanPending and T.Cooldown() == 0 and mock.find("Button", "Scan market").enabled)
end

-- The old timeout must not cancel a new request after leaving the world.
start()
mock.tick(10)
mock.fire("PLAYER_LEAVING_WORLD")
assert(not T.atAuction and market.scanPending)
unchanged()
mock.fire("AUCTION_HOUSE_SHOW")
mock.find("FontString", "Scan interrupted. Previous prices kept.")
start()
mock.tick(51)
assert(T.ScanProgress() == 51)
mock.fire("AUCTION_HOUSE_DISABLED")
unchanged()
assert(not T.atAuction)
mock.fire("AUCTION_HOUSE_SHOW")

-- Interrupt the read after the first batch. No partial data may reach
-- SavedVariables, even if the client saves before it sends a close event.
local auctions = {}
for i = 1, 1001 do auctions[i] = { id = i % 2 + 1, count = 2, buyout = 500 } end
mock.auctions = auctions
start()
update()
assert(select(2, T.ScanProgress()) == 1000 and not market.items[2])
mock.fire("PLAYER_LOGOUT")
mock.tick()
update()
unchanged()
assert(market.scanPending and not T.atAuction)
login()
mock.auctions = auctions
update()
unchanged()
assert(T.Cooldown() == 900 and not market.scanPending)
mock.find("FontString", "Scan interrupted. Previous prices kept.")
assert(not mock.find("Button", "15:00").enabled)

-- A batch that stops making progress must time out, even with no close event.
start()
update()
mock.tick(61)
unchanged()
assert(T.Cooldown() == 839 and T.scanMessage:find("timed out"))

-- Check late errors and incomplete rows, including a list that disappears.
for _, read in ipairs({ fail, function() return nil end }) do
    start()
    update()
    local original = C_AuctionHouse.GetReplicateItemInfo
    C_AuctionHouse.GetReplicateItemInfo = read
    mock.tick()
    C_AuctionHouse.GetReplicateItemInfo = original
    unchanged()
    assert(not market.scanPending and T.Cooldown() == 900)
    mock.find("FontString", T.scanMessage)
end
start()
update()
mock.auctions = {}
mock.tick()
unchanged()
assert(T.scanMessage:find("changed"))

-- Fail the index calculation after all items have been priced.
mock.auctions = auctions
start()
update()
local exp = math.exp
math.exp = fail
mock.tick()
math.exp = exp
unchanged()
assert(T.scanMessage:find("failed"))

-- Progress resets the timeout. A slow but healthy scan can still finish
-- after the original request deadline, and late cache events are harmless.
start()
mock.tick(45)
update()
C_Item.RequestLoadItemDataByID = fail
mock.tick(45)
update()
assert(not T.ScanProgress() and not market.scanPending and T.scanCompletedAt)
assert(market.items[1].count == 3 and market.items[2].count == 1)
assert(#T.Scans(0, mock.now) == 3 and T.Cooldown() == 855)
print("PASS  scan failures, disconnect, restart, stalled reads, atomic history and retry")

-- A failed or unanswered name request can be retried without re-saving prices.
local requests = 0
C_Item.RequestLoadItemDataByID = function(id)
    assert(id == 2)
    requests = requests + 1
end
T.ResolveNames()
T.ResolveNames()
assert(requests == 1)
mock.tick(60)
T.ResolveNames()
assert(requests == 2)
mock.items[2] = "Sample Dust"
mock.fire("ITEM_DATA_LOAD_RESULT", 2, true)
assert(market.items[2].name == "Sample Dust" and market.items[2].count == 1)
print("PASS  missing item name requests recover without changing history")

-- A scan can replace the items table between two frames of history thinning.
local day = 86400
local old = math.floor(mock.now / day) * day - 40 * day
local other = T.OpenMarket({}, "Background", mock.now)
local function both(time, price)
    local snapshot = {}
    for id = 1, 2 do T.AddListing(snapshot, id, 1, price) end
    assert(T.Record(snapshot, time, 2))
end
both(old, 100)
both(old + 3600, 200)
T.Thin(other, mock.now)
both(mock.now, 400)
mock.tick()
mock.tick()
for id = 1, 2 do
    local points = T.Series(id, 0, mock.now)
    assert(#points == 2 and points[1].value == 150 and points[2].value == 400)
end
print("PASS  completing a scan during background history maintenance")
