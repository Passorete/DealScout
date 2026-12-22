# Changelog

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
