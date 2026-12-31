# WoW Trader

An auction house price tracker for World of Warcraft Forever 1.60.1 (interface 16001). It works alongside Auctionator and runs independently.

## In game

1. Visit an auctioneer, open **Trader** and click **Scan market**. The moving gold bar and timer show how long you've waited for the auction list. Once it arrives, the bar shows the count and percentage of auctions read. Keep the auction house open until **Scan complete** appears in green. A first observation draws a point. Later scans connect the points.
2. Open **Market** and type part of a name or an item ID. Press Enter for the first result or click a row. You can also Shift-click an item while Trader is visible, even before its first listing. The normal chat input keeps priority over item links. Stars toggle items in **Watchlist**. Hover a row for the full item tooltip with the latest market price.
3. Choose a chart number, then an item to put on that chart. **Grid** shows all four charts. Click a chart to select it or double-click to expand it. The mouse wheel pages through the item list.
4. Click **Overview** to see the whole market. **Average prices** shows how much prices have moved since the start of the selected range. **Market cap** shows the value of everything listed. Hover a scan to compare it with the scan before it and with the latest one. The bottom line of the window sums up the latest scan on every page. Choose an item, a chart number or **Grid** to return to the item charts.
5. Click the **coin button** on the lower-right rim of the minimap, or type `/trader` or `/wowtrader`. With the auction house open, this selects the Trader tab. Elsewhere it toggles a movable window with saved prices. Drag the coin around the rim to reposition it. Trader remembers its position across characters and reloads.

The Alliance, Horde and neutral auction houses are separate markets with their own history, watchlist and charts. Trader recognizes the auctioneer's faction and saves each scan to the right market. The neutral auction houses in the goblin towns share one market, called **Shared**. Use the tabs at the bottom left to look at another market from anywhere. The other faction's tab appears once a character of that faction has used Trader. Item tooltips show the prices of the market you are looking at. When Trader is closed, they show the auction house you are visiting, or otherwise your own faction's. A new Shared market starts with a copy of your watchlist and charts.

Older versions saved scans of the neutral auction house in your faction's history. At the first login, Trader finds these scans in the last 30 days and moves them to **Shared**. It looks for scans with less than two thirds of the usual number of different items, followed by a normal one.

Hover over any item, in your bags or anywhere else, to add two lines to its tooltip. **Trader** shows the latest market price per unit, and **Unlisted** when the item was missing from the last scan. **7-day avg** shows the mean price of the last seven days, followed by how far the current price is above or below it. Hold Shift over a stack to show both for the whole stack. This works in bags, the bank, the guild bank, mail, loot, trades, quest rewards and merchant windows. Some windows, such as the bank, fill the tooltip only once, so hold Shift before you point at the item. An item without a scan in the last seven days shows only the market price.

The line shows the market price per unit in each scan. This is the first price, counting up from the cheapest, where at least 10% of all listed units are on offer at or below it. A few units dumped far below everyone else don't move it. With ten or fewer units listed, it is simply the cheapest buyout.

The price axis starts at zero, so the height of a move matches its share of the price. Bars count listed units with a buyout. Green and red bars indicate the direction of the price change. Hover for the exact price, quantity and time. The header compares the latest two observations. **Unlisted** means the latest scan has no buyout for that item. Its previous price stays visible.

Average prices is the average percentage change across all items Trader knows, with each item counting the same. An item missing from a scan counts as unchanged until it returns. Market cap is each item's market price times its listed units, added up. It follows how much people have listed, which varies with the time of day, so it can rise while prices fall. Compare scans from the same time of day to see a trend.

The 7-day average covers the last seven days only, so a patch that reprices an item is behind it within a week. Each scan's price counts for the time until the next scan, so a day with many scans weighs no more than a day with one.

Use **1D**, **7D**, **30D**, **90D** or **1Y** to filter by time. **All** includes every retained point.

Trader keeps every scan for 30 days, then one point per day up to 90 days, then one point per week up to a year. A merged point has the median price and quantity of the scans it replaces. Points older than a year are dropped, except that each item keeps its last ten. This starts at login and runs in the background, a few milliseconds per frame. It cannot be undone. The overview totals are small, so they stay forever with every scan. After an update from a version without the overview, Trader rebuilds them from the saved item prices.

## Data and limits

- Trader uses [Blizzard's full auction snapshot](https://warcraft.wiki.gg/wiki/API%3AC_AuctionHouse.ReplicateItems). Full scans share a 15-minute account cooldown. Trader can use a scan requested by another add-on during the same auction house visit. A scan already on cooldown before login may time out. Try again later.
- If you disconnect or close the auction house mid-scan, Trader discards the unfinished scan and keeps the last complete prices and market totals. Check the Trader tab on your next visit. If the auction list had already arrived, the button shows the remaining cooldown. Click **Scan market** when it becomes available to start a fresh scan.
- Trader stops a scan if the auction list changes size, a listing cannot be read, or 60 seconds pass without progress. A large scan can take longer than a minute as long as it keeps reading auctions.
- Asking prices can differ from completed sale prices. Trader ignores bid-only listings and groups variants by base item ID. The local search covers items seen in scans or added by item link.
- The account-wide `WoWTraderDB` SavedVariable keeps each realm and auction house separate. History, favorites, chart assignments and the selected time range persist through logout or `/reload`. Trader does not post, buy or cancel auctions.

## Deploy

Use Python 3.11 or newer. From the repository root in PowerShell, create the personal settings file once.

```powershell
Copy-Item deploy.example.toml deploy.toml
```

Set `addons_dir` in `deploy.toml` to the absolute path of your existing `Interface\AddOns` directory. Single-quoted TOML strings preserve backslashes. Git ignores the local file. Run the following after changes.

```powershell
python deploy.py
```

This copies the contents of `WoWTrader/` to `AddOns\WoWTrader`. It leaves other add-ons and SavedVariables untouched. Start WoW and enable **WoW Trader** in the AddOns list. For Lua-only updates to an already loaded installation use `/reload`.

## Verify

Run `lua tests/run.lua` from the project root using Lua 5.1. The tests load the TOC in order against a mock client and cover the minimap button, UI navigation, item links, item tooltips, scanning, cache updates, interruption, cooldowns, the market overview, separate auction houses and retention. For an in-game check, scan twice at least 15 minutes apart and compare a listed commodity against Blizzard's Buy tab. Close the auction house, drag the coin to a new position, then `/reload` and click it to check the saved graph.

## Libraries

The add-on bundles [LibAHTab and LibStub](https://github.com/TheMouseNest/LibAHTab/tree/2ddbec58c8be37b2cd911bee7512d597e7dfdfe1) to share the auction tab row with other add-ons. LibAHTab uses the [MIT license](WoWTrader/Libs/LICENSE). LibStub is public domain.
