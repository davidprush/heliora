#!/usr/bin/env python3
"""Builds Resources/Sky/stars.bin, the bright stars behind Heliora.

Every value comes from Wikidata, whose data is in the public domain under CC0 1.0. The queries go to
the public QLever copy of Wikidata. Stars count when they have a number in the Bright Star Catalogue
(HR) or the Hipparcos Catalogue (HIP) and shine at magnitude 7.0 or brighter. Neither catalogue is
copied: the numbers are only names that Wikidata records.

Where Wikidata has no V magnitude, it is worked out from Gaia G, or from the infrared K band and the
spectral type. A few bright double stars that have none of these are listed in BRIGHT below.

    python3 scripts/make_sky.py            query, build and write
    python3 scripts/make_sky.py --cache d  keep the answers of the queries in folder d

File format, little endian: "HSKY", version 1, star count, 0 as UInt32; then for each star, brightest
first: right ascension and declination in millionths of a degree (Int32, ICRS at J2000.0), V and B-V in
thousandths of a magnitude (Int16), HR and 0 (UInt16), HIP (UInt32). A number of 0 means none.
"""
import math, os, re, struct, sys, time, urllib.parse, urllib.request

LIMIT = 7.0
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Resources", "Sky", "stars.bin")
PREFIXES = "".join("PREFIX %s: <http://www.wikidata.org/%s> " % p for p in
                   [("wd", "entity/"), ("wdt", "prop/direct/"), ("p", "prop/"), ("ps", "prop/statement/"), ("pq", "prop/qualifier/")])
NAMED = '?s p:P528/ps:P528 ?n . FILTER(STRSTARTS(?n, "%s ")) '
QUERIES = {
    "name": "SELECT DISTINCT ?s ?n WHERE { " + NAMED + "}",
    "place": "SELECT DISTINCT ?s ?ra ?dec WHERE { " + NAMED + "?s wdt:P6257 ?ra ; wdt:P6258 ?dec . }",
    "light": "SELECT DISTINCT ?s ?m ?b WHERE { " + NAMED + "?s p:P1215 ?q . ?q ps:P1215 ?m . FILTER(?m < 9) OPTIONAL { ?q pq:P1227 ?b } }",
    "type": "SELECT DISTINCT ?s ?t WHERE { " + NAMED + "?s wdt:P215 ?t . }",
}
V, B, G, K = "Q4892529", "Q6746395", "Q66659648", "Q15978293"
# Bright doubles whose entries carry no magnitude: well-known combined values, by HR.
BRIGHT = {3485: 1.96, 5054: 2.23, 6406: 2.8, 897: 2.9, 3890: 2.9, 4844: 3.05, 5789: 3.8, 5849: 3.84, 596: 3.8, 546: 3.9, 3665: 3.89,
          9072: 4.0, 937: 4.05, 8494: 4.2, 840: 4.2, 5683: 4.3, 5733: 4.3, 5210: 4.3, 6401: 4.3, 707: 4.5, 5704: 4.5, 7955: 4.5,
          1726: 4.5, 5781: 4.5, 8317: 4.6, 7592: 4.6, 2564: 4.7, 5371: 4.9, 5497: 4.9}
# Entries whose place belongs to a different star than their name does.
WRONG = {"Q2357648", "Q14555183", "Q3599266", "Q926721", "Q10293386", "Q66491152"}
# Novae and long-period variables whose entries give the peak of an outburst, by HR and HIP.
FADED = {("HR", 5958), ("HIP", 102190), ("HIP", 120212)}
# Numbers of the Bright Star Catalogue that were never steady stars: old novae, supernovae, clusters and a galaxy.
NOT_STARS = {92, 95, 182, 1057, 1841, 2472, 2496, 3515, 3671, 6309, 6515, 7189, 7539, 8296}
HR_OF_HIP = {67472: 5193}
# B-V and V-K of main-sequence and giant stars by spectral class, from textbook tables.
CLASS = {"O": (-0.31, -0.85), "B0": (-0.30, -0.80), "B5": (-0.17, -0.42), "A0": (0.0, 0.0), "A5": (0.16, 0.38), "F0": (0.31, 0.72), "F5": (0.44, 1.05),
         "G0": (0.59, 1.4), "G5": (0.74, 1.7), "K0": (0.95, 2.2), "K5": (1.45, 3.5), "M0": (1.56, 3.85), "M5": (1.62, 5.9), "M9": (1.6, 8.0)}


def rows(kind, prefix, cache):
    path = cache and os.path.join(cache, "%s-%s.tsv" % (kind, prefix))
    if path and os.path.exists(path):
        text = open(path, encoding="utf-8").read()
    else:
        query = PREFIXES + QUERIES[kind] % prefix
        request = urllib.request.Request("https://qlever.dev/api/wikidata", urllib.parse.urlencode({"query": query}).encode(),
                                         {"User-Agent": "Heliora make_sky.py (one-off catalogue build)", "Accept": "text/tab-separated-values"})
        text = urllib.request.urlopen(request, timeout=300).read().decode()
        if path:
            open(path, "w", encoding="utf-8").write(text)
        time.sleep(20)      # The service is shared.
    for line in text.splitlines()[1:]:
        cells = line.split("\t")
        if not any("genid" in c for c in cells):
            yield [c.split("/")[-1].strip(">") if c.startswith("<") else c.split("^^")[0].strip('"') for c in cells]


def spectral(t):
    """B-V and V-K for a class such as K0III, between the entries of the table."""
    m = re.match(r"[a-z]*([OBAFGKM])(\d?)", t.strip())
    if not m:
        return None
    if m[1] == "O":
        return CLASS["O"]
    at = "OBAFGKM".index(m[1]) * 10 + int(m[2] or 5)
    points = sorted(("OBAFGKM".index(k[0]) * 10 + int(k[1]), v) for k, v in CLASS.items() if len(k) == 2)
    for (x, a), (y, b) in zip(points, points[1:]):
        if x <= at <= y:
            f = (at - x) / (y - x)
            return tuple(p + (q - p) * f for p, q in zip(a, b))
    return points[-1][1]


def middle(values):
    s = sorted(values)
    return s[(len(s) - 1) // 2]


def unit(ra, dec):
    a, d = math.radians(ra), math.radians(dec)
    return (math.cos(d) * math.cos(a), math.cos(d) * math.sin(a), math.sin(d))


def collect(cache=None):
    stars = {}
    for prefix in ("HR", "HIP"):
        for item, name in rows("name", prefix, cache):
            m = re.fullmatch(prefix + r" (\d+)", name)
            if m and item not in WRONG:
                stars.setdefault(item, {"HR": set(), "HIP": set(), "place": [], "light": {}, "type": None})[prefix].add(int(m[1]))
        for item, ra, dec in rows("place", prefix, cache):
            if item in stars: stars[item]["place"].append((float(ra), float(dec)))
        for item, *rest in rows("light", prefix, cache):
            if item in stars: stars[item]["light"].setdefault(rest[1] if len(rest) > 1 else "", []).append(float(rest[0]))
        for item, t in rows("type", prefix, cache):
            if item in stars: stars[item]["type"] = t
    out, sources = [], {}
    for item, s in stars.items():
        if not s["place"]:
            continue
        light, hr, hip = s["light"], min(s["HR"], default=0), min(s["HIP"], default=0)
        hr = hr or HR_OF_HIP.get(hip, 0)
        guess = spectral(s["type"]) if s["type"] else None
        if ("HR", hr) in FADED or ("HIP", hip) in FADED or hr in NOT_STARS:
            continue
        colour = middle(light[B]) - middle(light[V]) if B in light and V in light else None
        carbon = (s["type"] or "")[:1] in "CNRS" and s["type"]
        if colour is None or not -0.4 < colour < (5 if carbon or not guess else 2.2):
            colour = guess[0] if guess else 2.6 if carbon else 0.6
        if V in light: v, how = middle(light[V]), "V"
        elif hr in BRIGHT: v, how = BRIGHT[hr], "listed"
        elif "" in light: v, how = middle(light[""]), "no band"
        elif G in light: v, how = middle(light[G]) + 0.02 + 0.22 * max(colour, 0) ** 1.5, "from G"
        elif K in light and guess: v, how = middle(light[K]) + guess[1], "from K"
        else: continue
        if how == "V" and G in light and middle(light[G]) > v + 2.2 and v > 3:      # A variable star listed at its brightest.
            v, how = middle(light[G]) + 0.02 + 0.22 * max(colour, 0) ** 1.5, "from G"
        if v <= LIMIT:
            out.append({"item": item, "ra": s["place"][0][0] % 360, "dec": s["place"][0][1], "v": v, "bv": colour, "hr": hr, "hip": hip, "how": how})
    # A double star can have an entry for the pair and one for each part. The brightest within 36 arcseconds stays, and it takes over a missing number.
    out.sort(key=lambda s: (s["v"], s["hr"] or 99999, s["hip"]))
    cells, kept = {}, []
    for s in out:
        u = unit(s["ra"], s["dec"]); key = tuple(int(c * 200) for c in u)
        near = [k for d in [(x, y, z) for x in (-1, 0, 1) for y in (-1, 0, 1) for z in (-1, 0, 1)] for k in cells.get(tuple(a + b for a, b in zip(key, d)), []) if math.dist(k["u"], u) < math.radians(0.01)]
        if near:
            for n in ("hr", "hip"):
                near[0][n] = near[0][n] or s[n]
            near[0]["also"] = near[0].get("also", []) + [s["hr"]]
            continue
        s["u"] = u; cells.setdefault(key, []).append(s); kept.append(s); sources[s["how"]] = sources.get(s["how"], 0) + 1
    print("%d stars to magnitude %.1f, %d with an HR number, magnitudes %s" % (len(kept), LIMIT, sum(1 for s in kept if s["hr"]), sources))
    return kept


def write(stars, path=OUT):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(b"HSKY" + struct.pack("<III", 1, len(stars), 0))
        for s in stars:
            f.write(struct.pack("<iihhHHI", round(s["ra"] * 1e6), round(s["dec"] * 1e6), round(s["v"] * 1000), round(s["bv"] * 1000), s["hr"], 0, s["hip"]))
    print("wrote %d bytes" % os.path.getsize(path))


if __name__ == "__main__":
    cache = sys.argv[sys.argv.index("--cache") + 1] if "--cache" in sys.argv else None
    if cache: os.makedirs(cache, exist_ok=True)
    write(collect(cache))
