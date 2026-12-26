# Textos para la ficha de CurseForge

- **Nombre del proyecto:** DealScout
- **Resumen (una línea):** Scans the whole Auction House in one pass, finds real deals and prices what you sell. WoW Forever and Retail.
- **Categoría principal:** Auction & Economy
- **Categorías extra:** Professions, Data Export
- **Licencia:** GNU General Public License version 3 (GPLv3)
- **Logo:** Media/logo.tga convertido a PNG cuadrado (400x400)
- **Capturas:** hechas en el juego, en inglés (las del simulador llevan cuadros de color en vez de los iconos de los objetos)

Lo que sigue es la descripción, en Markdown (CurseForge permite elegir Markdown al editarla).

---

# DealScout

**Find real deals on the Auction House, buy them in one click and sell at the best price.**
Works on **WoW Forever** and **Retail (Midnight)**. English and Spanish.

DealScout reads **every auction at once** with Blizzard's full scan, works out what each item *really* sells
for and shows you a list of deals sorted by profit. Then it helps you resell: it picks the optimal price,
watches your auctions and keeps a ledger of what you earned.

Every purchase, posting and cancellation is **one click of yours**. DealScout never buys or sells on its own.

## Why DealScout

- **Real prices, not asking prices.** Market value comes from 14 days of scans, and sales per day are measured
  from what actually disappears between scans. Prices more than **2.5 times** the normal price are ignored:
  they are usually sales to gold-buying bots.
- **No "deals" that lose gold.** Resale is calculated below the price wall that is left after you buy, it never
  buys more than the market absorbs, and items that lost you gold before are no longer recommended.
- **Gear compared by level and stats** (WoW Forever). A green "of the Boar" that nobody wants is not a bargain just because
  the "of the Monkey" one is expensive. Low-level gear and junk are filtered out, and you can see what was removed and why.
- **Trap undercut detection.** Spots the few very cheap units placed so that undercutting addons follow them
  before the trapper buys everything. DealScout won't follow them when you sell, and can suggest buying the bait.
- **Learns from its own results.** It checks how past deals turned out and asks for a bigger discount on the
  kinds of deals that fail.

## Features

- **Market:** search the latest scan by name or category from anywhere, no trip to the Auction House needed. Use your own
  history, the one shared by other players, or both.
- **Deals:** full scan (once every 15 minutes, a Blizzard limit) and an unlimited quick scan.
- **Watchlist:** shift+click any item, set your max price, and it shows up whenever it is cheaper.
- **Invest:** enter a budget, pick a strategy (Safe, Balanced, Max profit, Fast, Craft) and DealScout spreads
  your gold over the best lots.
- **Sell:** optimal price for each item in your bags, counting competition, demand and the deposit.
- **My auctions:** finds which of your auctions were undercut, so you can cancel and repost them.
- **Craft:** every recipe of every character, sorted by profit, with cheap materials flagged as deals.
- **Profits and wealth:** what you spent and earned (read from mailbox invoices) and a 30-day wealth chart.
- **Item card:** price history, sales per day, trend, current competition and optimal price for any item.
- **Price sharing (optional):** share scans with your guild and other DealScout users on your realm, so your
  prices stay fresh even when you don't scan. Your own data always wins and fake prices are filtered out.
  It is on by default and you can turn it off in Settings.
- **WoW Forever:** separate prices for each faction Auction House and the neutral one (15% cut), random-suffix
  items valued by their own stats, and classic profession windows.
- **Export** your data to JSON in game, or to JSON/SQLite with the included script ([on GitHub](https://github.com/Passorete/DealScout/tree/main/tools)).

## Getting started

1. Open the Auction House: DealScout opens next to it (or type `/dealscout`).
2. Press **Scan market**.
3. Pick a deal and press **BUY**.

`/dealscout help` lists every command. `/ds` works too.

## Privacy

DealScout can't connect to the internet (WoW doesn't allow it). Optional anonymous statistics are **off by
default** and only stay in your SavedVariables file.

## Formerly Choyos

DealScout was called Choyos up to version 1.18. Copy `SavedVariables/Choyos.lua` to `DealScout.lua` to keep your data.

## License

DealScout is free software under the GNU GPL v3 (or later). The source code is on [GitHub](https://github.com/Passorete/DealScout).

## Feedback

Bugs and ideas: [GitHub issues](https://github.com/Passorete/DealScout/issues). If something fails, `/dealscout report` gives you a
text to copy and paste into the issue.

---

## Español

DealScout lee **toda la casa de subastas de una pasada**, calcula lo que vale de verdad cada objeto y te
enseña los chollos ordenados por beneficio. Te ayuda a revender al mejor precio, vigila tus subastas y apunta
lo que ganas. Funciona en WoW Forever y en retail, y sale en español si tu juego está en español.
