#!/usr/bin/env python3
"""Convierte la base de datos de DealScout (SavedVariables) a JSON y/o SQLite.

Uso:
  python dealscout_export.py "C:/.../WTF/Account/MICUENTA/SavedVariables/DealScout.lua"
  python dealscout_export.py DealScout.lua --json dealscout.json --sqlite dealscout.db

El juego escribe ese archivo al salir o al hacer /reload.
"""
import argparse, json, re, sqlite3, sys, datetime


class LuaParser:
    """Lector mínimo del formato de SavedVariables de WoW."""
    TOKEN = re.compile(r"""
        (?P<ws>\s+|--[^\n]*)
      | (?P<str>"(?:\\.|[^"\\])*")
      | (?P<num>-?(?:\d+\.?\d*(?:[eE][-+]?\d+)?|\.\d+)|-?inf|-?nan(?:\(ind\))?)
      | (?P<name>[A-Za-z_][A-Za-z0-9_]*)
      | (?P<sym>[{}\[\]=,;])
    """, re.X)

    def __init__(self, text):
        self.toks = []
        pos = 0
        while pos < len(text):
            m = self.TOKEN.match(text, pos)
            if not m:
                raise ValueError(f"carácter inesperado en {pos}: {text[pos:pos+20]!r}")
            pos = m.end()
            if m.lastgroup != "ws":
                self.toks.append((m.lastgroup, m.group()))
        self.i = 0

    def peek(self):
        return self.toks[self.i] if self.i < len(self.toks) else (None, None)

    def next(self):
        t = self.peek(); self.i += 1; return t

    def expect(self, v):
        t = self.next()
        if t[1] != v:
            raise ValueError(f"se esperaba {v!r} y llegó {t[1]!r}")

    @staticmethod
    def unescape(s):
        s = s[1:-1]
        out, i = [], 0
        simple = {"n": "\n", "t": "\t", "r": "\r", "\\": "\\", '"': '"', "'": "'", "\n": "\n"}
        while i < len(s):
            c = s[i]
            if c == "\\" and i + 1 < len(s):
                n = s[i + 1]
                if n.isdigit():
                    j = i + 1
                    while j < len(s) and j < i + 4 and s[j].isdigit():
                        j += 1
                    out.append(chr(int(s[i + 1:j]))); i = j; continue
                out.append(simple.get(n, n)); i += 2; continue
            out.append(c); i += 1
        # WoW guarda UTF-8 como bytes
        raw = "".join(out)
        try:
            return raw.encode("latin-1").decode("utf-8")
        except (UnicodeEncodeError, UnicodeDecodeError):
            return raw

    def value(self):
        kind, v = self.next()
        if kind == "str":
            return self.unescape(v)
        if kind == "num":
            if "inf" in v or "nan" in v:
                return None
            f = float(v)
            return int(f) if f.is_integer() and "." not in v and "e" not in v.lower() else f
        if kind == "name":
            return {"true": True, "false": False, "nil": None}.get(v, v)
        if v == "{":
            return self.table()
        raise ValueError(f"valor inesperado {v!r}")

    def table(self):
        arr, obj, n = [], {}, 1
        while True:
            if self.peek()[1] == "}":
                self.next(); break
            if self.peek()[1] == "[":
                self.next(); k = self.value(); self.expect("]"); self.expect("=")
                obj[k] = self.value()
            elif self.peek()[0] == "name" and self.toks[self.i + 1][1] == "=":
                k = self.next()[1]; self.next(); obj[k] = self.value()
            else:
                obj[n] = self.value(); n += 1
            if self.peek()[1] in (",", ";"):
                self.next()
        # tabla tipo lista -> list de Python
        if obj and all(isinstance(k, int) for k in obj) and sorted(obj) == list(range(1, len(obj) + 1)):
            return [obj[k] for k in range(1, len(obj) + 1)]
        return {str(k): v for k, v in obj.items()} if obj else {}

    def assignments(self):
        res = {}
        while self.peek()[0]:
            name = self.next()[1]; self.expect("="); res[name] = self.value()
        return res


def as_list(x):
    if isinstance(x, list):
        return x
    if isinstance(x, dict):
        return [x[k] for k in sorted(x, key=lambda k: int(k) if str(k).isdigit() else 0)]
    return []


def to_sqlite(db, path):
    con = sqlite3.connect(path)
    c = con.cursor()
    c.executescript("""
    DROP TABLE IF EXISTS prices; DROP TABLE IF EXISTS scans; DROP TABLE IF EXISTS scan_deals;
    DROP TABLE IF EXISTS craft_snapshots; DROP TABLE IF EXISTS buys; DROP TABLE IF EXISTS sales;
    DROP TABLE IF EXISTS recipes; DROP TABLE IF EXISTS professions;
    CREATE TABLE prices(realm, item_key, day, date, value, min, qty, scans);
    CREATE TABLE scans(realm, scan_id, time, char, auctions, items, deals, potential_profit);
    CREATE TABLE scan_deals(realm, scan_id, item_key, item_id, name, qty, best, cost, market, max_price, profit, source, recipe);
    CREATE TABLE craft_snapshots(realm, time, recipe_id, name, output_id, char, cost, value, profit, margin_pct);
    CREATE TABLE buys(realm, time, char, item_key, item_id, name, qty, total);
    CREATE TABLE sales(realm, time, name, qty, gross, net);
    CREATE TABLE recipes(realm, char, recipe_id, name, profession, specialty, output_id, output_qty, learned, difficulty, reagents_json);
    CREATE TABLE professions(realm, char, name, level, max, children_json);
    """)
    for realm, r in (db.get("realms") or {}).items():
        for key, rec in (r.get("prices") or {}).items():
            for day, d in (rec.get("h") or {}).items():
                day = int(day)
                c.execute("INSERT INTO prices VALUES(?,?,?,?,?,?,?,?)", (realm, key, day,
                    datetime.date.fromtimestamp(day * 86400).isoformat(), d.get("v"), d.get("m"), d.get("q"), d.get("c")))
        h = r.get("history") or {}
        for sid, sc in enumerate(as_list(h.get("scans")), 1):
            c.execute("INSERT INTO scans VALUES(?,?,?,?,?,?,?,?)", (realm, sid, sc.get("t"), sc.get("char"),
                sc.get("a"), sc.get("i"), sc.get("d"), sc.get("pot")))
            for d in as_list(sc.get("top")):
                c.execute("INSERT INTO scan_deals VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?)", (realm, sid, d.get("k"),
                    d.get("id"), d.get("n"), d.get("q"), d.get("b"), d.get("c"), d.get("mv"), d.get("l"),
                    d.get("p"), d.get("s"), d.get("r")))
        for snap in as_list(h.get("crafts")):
            for x in as_list(snap.get("top")):
                c.execute("INSERT INTO craft_snapshots VALUES(?,?,?,?,?,?,?,?,?,?)", (realm, snap.get("t"),
                    x.get("id"), x.get("n"), x.get("o"), x.get("c"), x.get("cost"), x.get("v"), x.get("p"), x.get("m")))
        led = r.get("ledger") or {}
        for b in as_list(led.get("buys")):
            c.execute("INSERT INTO buys VALUES(?,?,?,?,?,?,?,?)", (realm, b.get("t"), b.get("char"), b.get("key"),
                b.get("itemID"), b.get("name"), b.get("qty"), b.get("total")))
        for s in as_list(led.get("sales")):
            c.execute("INSERT INTO sales VALUES(?,?,?,?,?,?)", (realm, s.get("t"), s.get("name"), s.get("qty"),
                s.get("gross"), s.get("net")))
        for char, ch in (r.get("chars") or {}).items():
            for pname, p in (ch.get("profs") or {}).items():
                c.execute("INSERT INTO professions VALUES(?,?,?,?,?,?)", (realm, char, pname, p.get("lvl"),
                    p.get("max"), json.dumps(p.get("children"), ensure_ascii=False)))
            for rid, rc in (ch.get("recipes") or {}).items():
                c.execute("INSERT INTO recipes VALUES(?,?,?,?,?,?,?,?,?,?,?)", (realm, char, int(rid) if str(rid).isdigit() else rid, rc.get("n"),
                    rc.get("p"), rc.get("s"), rc.get("o"), rc.get("oq"), 1 if rc.get("l") else 0, rc.get("d"),
                    json.dumps(rc.get("r"), ensure_ascii=False)))
    con.commit()
    con.close()


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("savedvariables", help="ruta a SavedVariables/DealScout.lua")
    ap.add_argument("--json", default="dealscout.json", help="archivo JSON de salida (por defecto dealscout.json)")
    ap.add_argument("--sqlite", help="además, crear una base SQLite (ej. dealscout.db)")
    a = ap.parse_args()
    with open(a.savedvariables, encoding="latin-1") as f:
        data = LuaParser(f.read()).assignments()
    db = data.get("DealScoutDB") or {}
    with open(a.json, "w", encoding="utf-8") as f:
        json.dump(db, f, ensure_ascii=False, indent=1)
    print(f"JSON guardado en {a.json}")
    if a.sqlite:
        to_sqlite(db, a.sqlite)
        print(f"SQLite guardado en {a.sqlite} (tablas: prices, scans, scan_deals, craft_snapshots, buys, sales, recipes, professions)")


if __name__ == "__main__":
    sys.exit(main())
