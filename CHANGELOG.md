# Changelog

## 1.3.0 (2026-12-28)

- **Gear is compared by level and stats** (WoW Forever). Every weapon and armor piece, and every random variant ("of the
  Bear", "of the Eagle"...), is compared with the pieces of its level that suit the same players. If an equal or better one
  costs less, it is no longer a deal. Before, all variants of a piece shared one price, so the one nobody wants always looked
  like a bargain. Buying a variant only buys that variant.
- **Deal filter** (new section in Settings): minimum level (15) and quality (green) for gear, and no gray items, quest items,
  keys or low-level consumables unless real sales have been measured. Items a vendor sells for less are left out too.
- **Removed by the filter**: a button in Deals lists what was left out and why. Deals also has a level column.
- **Profit of gear** now counts the chance that it doesn't sell and the deposits lost meanwhile. In WoW Forever, item data is
  loaded before looking for deals, so the deposit is always counted. This can add up to 20 seconds to a full scan.
- **Sell**, **My auctions**, the tooltip and the item card value each random variant by its level and stats.
- The quick scan can't see stats, so it checks random variants against the last full scan of the session.
- **Invest** and craft deals follow the same filter: no more materials for things nobody buys.
- Your saved price history does not change.

## 1.2.2 (2026-12-28)

- **/dealscout watch** with an item number: the number was also read as your maximum price in gold, so almost any auction
  of that item looked like a deal. Now `/ds watch 2589 12s` watches item 2589 up to 12 silver. If you added items by
  number before, check their maximum price in Watchlist.
- **Fixed cap per purchase**: a cap below 50 silver is now respected when looking for deals.
- **Lowest price**: with a full and a quick scan on the same day, the latest one counts. Before, the lower of the two was
  shown even if that auction was already gone; it also affected crafting costs.

## 1.2.1 (2026-12-26)

- **My auctions** are now checked by themselves after every full scan, so you see which ones were undercut without pressing
  "Check my auctions". If there are any, you get a notice in the chat. Cancelling is still one click of yours.
- **Market** now shows every auction of the full scan. Bid-only auctions (shown as "bid") and your own were left out until
  now. They are listed apart and don't change market values, deals or sales per day. Your own bid-only auctions also appear in
  **My auctions**.
- Those checks give way to your own searches and purchases. Checking twice in a row no longer repeats the searches.

## 1.2.0 (2026-12-26)

- **Market** (new page): search the latest scan like in the Auction House, from anywhere in the world. Type part of a name
  (accents and capitals don't matter), or browse by category and subcategory. For each item: cheapest price, units, market
  value, sales per day, when it was seen and by whom. Click an item for its 30-day history.
- **Your history, the shared one, or both**: a switch on that page chooses where prices come from. Prices over 2.5 times
  the normal one are marked in purple and don't count.
- **Automatic scan**: opening the Auction House starts a full scan by itself if Blizzard's 15 minutes have passed. You can
  turn it off in Settings.
- **Shared scan at login**: it is now requested as soon as the realm channel works (it used to wait 75 seconds), asked again
  later if nobody answers or the download was cut short, and players can answer with a scan up to 23 hours old (it was 6).
- Away from the Auction House, DealScout opens on the Market page. New command: `/dealscout market [name]`.

## 1.1.2 (2026-12-26)

- **Quick scan**: starting or stopping it no longer cancels what was already running. The watchlist check could stay stuck
  until you closed the Auction House, and a price analysis was left half done. Now they wait and carry on.
- **Quick scan**: items it checks and that are no longer a deal are removed from the list. Waiting for Blizzard's search
  limit is no longer mistaken for a stuck scan.
- **Deals**: after visiting a neutral Auction House, its deals no longer show up in your faction's one. Deals you bought
  or discarded no longer come back after a /reload.
- **Buying**: if the Auction House doesn't answer, DealScout says so instead of "no auctions left". If you close it during
  a search, the search is repeated when you come back.

## 1.1.1 (2026-12-24)

- **Shared prices**: if the realm channel starts working some time after you log in, DealScout now asks for the prices
  you are missing. Before, it asked only once at login, so without a guild you could get nothing until the next scan.
- **Shared prices**: when a player is ignored for sending absurd prices, the notice is shown once and the rest of that
  message is dropped. Also avoids an error while the game locks addon messages (bosses, Mythic+, PvP).
- **Item card**: "Watch" now watches that exact battle pet or suffixed item, and keeps the maximum price you had set.
- **Bait drops**: the count of drops not followed when selling was too high; each item now counts once per analysis.
- A few texts that were still in Spanish are now translated.

## 1.1.0 (2026-12-23)

- **Right-click search** (Sell and every other list): it now clears the category and filters left in Blizzard's window,
  which could hide the item; waits its turn instead of colliding with DealScout's own searches; goes ahead of a running
  price analysis; and if the exact name finds nothing, tries the base name (items with a random suffix).
- **What you paid**: purchases made from Blizzard's window or another addon are recorded right away, not only when
  the mail is read. A confirmation that arrives late is no longer lost.
- **What you paid**: gear with a suffix or item level, and items whose name wasn't loaded yet, are now recorded as the
  exact item, so their cost shows up in Sell. Purchases already saved without it are repaired when the item is in your
  bags or its mail is still in the mailbox.
- Several purchases of the same item: each invoice now confirms its own purchase.
- **Sell**: if the ledger counts your units as already sold, "Cost you" shows your last purchase price with a "~".
- If the Auction House doesn't answer, the search is repeated once. "No answer" is no longer taken as "no competition".

## 1.0.1 (2026-12-22)

- **Profits**: fixed an error when reading purchase invoices from the mailbox. It could leave the sales behind them
  unrecorded, and purchases made from Blizzard's window didn't update your costs.
- **Profits**: selling the same item at the same price several times within a few hours now counts every sale once
  the earlier mail has been collected.
- **Collect auctions** button: it no longer stops after 3 identical mails, counts the items it really collected, and
  with full bags it still collects the gold.
- Fixed the errors in "exclude purchases", in the "Sold!" alert and in the clean-up of old ledger data.

## 1.0.0 (2026-12-22)

**First public release.** DealScout was developed privately as Choyos; if you used it, copy
`SavedVariables/Choyos.lua` to `DealScout.lua` to keep your data.

- **Full market scan** in one pass (once every 15 minutes, a Blizzard limit) plus an unlimited quick scan.
- **Deals** based on real prices: 14 days of scans, sales measured between scans, the price wall left after you
  buy, and prices over 2.5x normal ignored (gold-buying bots).
- **One click per purchase**, with commodity price confirmation and automatic cancel if the price goes up.
- **Sell** at the optimal price, **My auctions** finds the ones that were undercut, **trap undercut** detection.
- **Invest** a budget across the best lots, **Watchlist**, **Craft** (recipes of all your characters sorted by
  profit), **Profits** from mailbox invoices, **Wealth** chart and an **item card** for any item.
- **Price sharing** with your guild and your realm (on by default, can be turned off in Settings).
- **WoW Forever** (faction and neutral Auction Houses, random suffixes, classic professions) and **Retail 12.1.7**.
- English and Spanish. Commands: `/dealscout` or `/ds` (`/dealscout help`).
- Licensed under the GNU GPL v3 or later.
