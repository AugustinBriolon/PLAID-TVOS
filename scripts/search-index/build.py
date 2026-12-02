#!/usr/bin/env python3
"""Builds Sources/Resources/SearchIndex.tsv: the names the search can correct a typo to (ADR 0070).

TMDB's search matches words, not spellings: « hunnger game » finds nothing, and no shorter query leads to « Hunger ».
So the apps carry the best-known films, series and people, in French and under their original name, and correct a
misspelt query against them before asking TMDB. One line per name: `popularity<TAB>name`, most popular first.

Run from the repository root, before a release (new titles are then known):

    python3 -I scripts/search-index/build.py
"""
import concurrent.futures, json, pathlib, sys, unicodedata, urllib.parse, urllib.request

ROOT = pathlib.Path(__file__).resolve().parents[2]
OUT = ROOT / "Sources/Resources/SearchIndex.tsv"
# (endpoint, pages): TMDB serves 500 pages of 20 at most.
SOURCES = [("movie/popular", 500), ("movie/top_rated", 250), ("tv/popular", 300), ("tv/top_rated", 100), ("person/popular", 300)]
# « People popular » follows the news, not fame (it missed Leonardo DiCaprio): the leading cast and the directors of
# the best-known titles are added from their credits.
CREDITED = {"movie": 2000, "tv": 800}
LEADS = 8

def api_key():
    for line in (ROOT / "Config/Secrets.xcconfig").read_text().splitlines():
        if line.startswith("TMDB_API_KEY"):
            return line.split("=", 1)[1].strip()
    sys.exit("TMDB_API_KEY missing from Config/Secrets.xcconfig")

KEY = api_key()

def get(path, **params):
    query = urllib.parse.urlencode({"api_key": KEY, "language": "fr-FR", **params})
    request = urllib.request.Request(f"https://api.themoviedb.org/3/{path}?{query}", headers={"User-Agent": "agent-local"})
    for _ in range(3):
        try:
            with urllib.request.urlopen(request, timeout=20) as response:
                return json.load(response)
        except Exception:
            continue
    return {}

def fetch(job):
    endpoint, page = job
    return endpoint, get(endpoint, page=page).get("results", [])

def credits(job):
    kind, identifier = job
    found = get(f"{kind}/{identifier}/credits")
    crew = [p for p in found.get("crew", []) if p.get("job") in ("Director", "Executive Producer") and kind == "tv" or p.get("job") == "Director"]
    return found.get("cast", [])[:LEADS] + crew[:3]

def latin(name):
    """Names the remote's keyboard can type: at least half Latin letters."""
    letters = [c for c in name if c.isalpha()]
    return bool(letters) and sum("LATIN" in unicodedata.name(c, "") for c in letters) * 2 >= len(letters)

def main():
    jobs = [(endpoint, page) for endpoint, pages in SOURCES for page in range(1, pages + 1)]
    best = {}
    titles = {"movie": {}, "tv": {}}

    def keep(item):
        popularity = float(item.get("popularity") or 0)
        for name in {item.get("title"), item.get("name"), item.get("original_title"), item.get("original_name")}:
            if not name or "\t" in name or "\n" in name or not latin(name) or len(name) > 80:
                continue
            key = name.casefold()
            if popularity > best.get(key, ("", -1))[1]:
                best[key] = (name, popularity)

    with concurrent.futures.ThreadPoolExecutor(max_workers=12) as pool:
        for endpoint, results in pool.map(fetch, jobs):
            kind = endpoint.split("/")[0]
            for item in results:
                keep(item)
                if kind in titles and item.get("id"):
                    # Fame, not this week's buzz: how many people rated the title.
                    titles[kind][item["id"]] = max(titles[kind].get(item["id"], 0), item.get("vote_count") or 0)
        known = [(kind, identifier) for kind, limit in CREDITED.items()
                 for identifier, _ in sorted(titles[kind].items(), key=lambda row: -row[1])[:limit]]
        for people in pool.map(credits, known):
            for person in people:
                keep(person)
    rows = sorted(best.values(), key=lambda row: -row[1])
    if len(rows) < 10000:
        sys.exit(f"only {len(rows)} names: TMDB did not answer, the index is left as it was")
    OUT.write_text("".join(f"{popularity:.1f}\t{name}\n" for name, popularity in rows), encoding="utf-8")
    print(f"{len(rows)} names, {OUT.stat().st_size // 1024} KB -> {OUT.relative_to(ROOT)}")

main()
