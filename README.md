# DealScout — Auction House deals (WoW Forever and Retail)

*Español: [LEEME.md](LEEME.md)*

DealScout reads **the whole Auction House in one pass** (Blizzard's full scan), works out what each item
really sells for and gives you a list of deals sorted by profit. It also prices what you sell, watches your
auctions and keeps a ledger of what you earned. Every purchase, posting and cancellation is **one click of
yours**: DealScout never buys or sells on its own.

## Installation
Copy the `DealScout` folder into `World of Warcraft/_retail_/Interface/AddOns/` (or the AddOns folder of
your WoW Forever client) and restart the game. If it shows as "out of date", tick **"Load out of date AddOns"**.

## Supported game versions (checked on 22 Dec 2026)

| Game | Version | File | Interface |
|---|---|---|---|
| WoW Forever | 1.60.1 | `DealScout_Forever.toc` / `DealScout_Camelot.toc` | 16001 |
| WoW Retail (Midnight) | 12.1.7 | `DealScout.toc` | 120107 |

The game picks the right file by itself. Classic Era, Mists of Pandaria Classic and TBC Anniversary use the
old Auction House API and are **not supported**.

## Language
DealScout is in English, and in Spanish if your game client is Spanish (esES or esMX).

## Quick start
1. Open the Auction House: DealScout opens next to it (or use the **DealScout** button, or `/dealscout`).
2. **Scan market** reads every auction at once. Blizzard allows one full scan every 15 minutes per account;
   the **Quick scan** has no limit and also saves prices.
3. **Buy > Deals**: click a deal, DealScout finds the real auctions, then press **BUY**. Commodities need a
   second click on **CONFIRM** with the server's final price; if the price went up, it cancels by itself.
4. **Sell > My bags**: *Read bags*, *Analyze prices*, then **POST NEXT** (one click per posting).
5. **Sell > My auctions**: *Check my auctions* marks the ones that were undercut, then **CANCEL NEXT UNDERCUT**.
6. **Summary > Profits**: what you spent, what you earned (read from your mailbox invoices) and the profit per item.

## How it decides what is a deal
- **Market value** is a weighted average of the cheapest part of each scan over 14 days (recent days weigh more),
  without outliers. Prices more than **2.5 times** the normal price are ignored: they are usually sales to
  gold-buying bots, not a real market.
- **Real sale price and sales per day** are measured from what disappears between scans, not from asking prices.
- **Price wall**: resale is calculated below the cheapest listing that is left after you buy, not at market value.
- **Only what sells**: it never buys more than the market absorbs in the days you choose in Settings.
- **Gear by level and stats** (WoW Forever): each piece, and each random variant ("of the Bear"), is compared with the pieces
  of its level that suit the same players. If an equal or better one costs less, it is not a deal. Its profit counts the chance
  that it doesn't sell and the deposits lost meanwhile.
- **Deal filter**: no gear below level 15 or below green quality, no gray or quest items and no low-level consumables without
  measured sales. Change it in Settings > Deal filter; the button in Deals lists what was removed and why.
- **Learns from you**: items you lost gold on, or that didn't sell in 10 days, are no longer recommended. It also
  tracks how its past deals did and asks for a bigger discount on deal types that fail.
- **Trap undercuts**: it spots a few very cheap units placed so that Auctionator users match them before the
  trapper buys everything. DealScout doesn't follow them when you sell and can suggest buying the bait.

## Other features
- **Market**: search the latest scan by name or category from anywhere, without going to the Auction House. Choose your own
  history, the one shared by other players, or both. The latest shared scan is requested when you log in (another player
  who has it must be online), and opening the Auction House starts a full scan by itself (you can turn it off).
- **Invest**: enter a budget and a strategy (Safe, Balanced, Max profit, Fast, Craft) and DealScout spreads your
  gold over the best lots, then lets you buy the plan one click at a time.
- **Watchlist**: shift+click any item, set your max price, and it shows up in Deals whenever it is cheaper.
- **Crafting**: all your recipes across your characters, sorted by profit, with cheap materials flagged as deals.
- **Item card**: right-click any item in DealScout's lists (or Alt+click a link) for price history, sales per day,
  trend, current competition and the optimal sale price.
- **Wealth**: gold, bags and auctions of all your characters, with a 30-day chart.
- **Shared full scans**: after a full scan, DealScout sends what it found for each item (normal price, lowest price,
  quantity, number of listings, measured sales per day, real sale price, bait-and-switch traps) to other DealScout
  users on the realm through a hidden channel, and to your guild if someone there doesn't get the channel. Log in with
  old data and it asks for the latest scan and 14 days of history: at most 2 players answer, by addon whisper.
  Your own data always wins, anything over 2.5 times your normal price is discarded, a single player's data carries
  little weight, and other players' sales only count when 2 of them agree. Turn it off in Settings > Price sharing
  or with `/dealscout share off`.
- **WoW Forever**: separate prices for each faction Auction House and the neutral one (15% cut), random-suffix
  variants valued by their own level and stats, and classic profession windows (including Smelting).
- **Export**: JSON export in game, and `tools/dealscout_export.py` turns the SavedVariables file into JSON or SQLite.

## Commands
`/dealscout` (or `/ds`) opens the window. `/dealscout help` lists every command:

| Command | What it does |
|---|---|
| `scan [force]` / `scan stop` | full scan (`force` ignores the 15-min timer) / unstick a scan |
| `watch [link] 12g` | add an item to the watchlist |
| `value [link]` | market value of an item |
| `market [name]` | search the market without going to the Auction House |
| `wealth` | your wealth and how it changes |
| `recipes` | recipe diagnostics |
| `traps [on\|off\|buy on\|off\|forget]` | trap undercuts and known trappers |
| `share [on\|off\|realm on\|off\|guild on\|off\|request\|block\|unblock Name]` | shared scans (`request`: ask for data now) |
| `stats [on\|off\|show\|clear]` | anonymous statistics (off by default) |
| `report [clear]` | diagnostic report to copy |
| `neutral on\|off\|auto`, `skin`, `minimap`, `center`, `diag` | neutral AH, window style, minimap button, center the window, scan status |

## Privacy
DealScout can't connect to the internet (WoW doesn't allow it). Anonymous statistics are **off by default**;
if you turn them on they are only written to your SavedVariables file on your PC, without character, account
or item names.

## Limits (Blizzard rules)
Every purchase, posting and cancellation needs **one click of yours**: the game requires it and automating it
would be botting. In WoW Forever the saved price history of a piece of gear mixes all its random variants; deals and
selling value each one apart (you can exclude gear in Settings). For recipes with quality ranks the base product is valued; multicraft and resourcefulness are not counted.

## Formerly Choyos
Before its first public release this addon was called **Choyos** (up to version 1.18). To keep your data, copy
`WTF/Account/<ACCOUNT>/SavedVariables/Choyos.lua` to `DealScout.lua` in the same folder and remove the old
`Choyos` addon folder. The old Spanish command names still work.

## Changes
See [CHANGELOG.md](CHANGELOG.md).

## License
Copyright (C) 2026 Passorete.

DealScout is free software: you can redistribute it and/or modify it under the terms of the GNU General
Public License as published by the Free Software Foundation, either version 3 of the License, or (at your
option) any later version. It is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY.
See [LICENSE](LICENSE) for the full text.
