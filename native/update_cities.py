#!/usr/bin/env python3
"""Rebuild the offline catalog from GeoNames (CC BY 4.0), standard library only."""
import collections
import io
import json
import pathlib
import tempfile
import urllib.request
import zipfile

BASE = "https://download.geonames.org/export/dump/"
ROOT = pathlib.Path(__file__).resolve().parent


def rebuild():
    with tempfile.TemporaryDirectory(prefix="hovrly-catalog-") as work:
        def archive(name):
            path = pathlib.Path(work) / name
            urllib.request.urlretrieve(BASE + name, path)
            return zipfile.ZipFile(path)

        with archive("cities15000.zip") as cities:
            rows = [line.rstrip("\n").split("\t") for line in io.TextIOWrapper(cities.open("cities15000.txt"))]
        rows = [r for r in rows if int(r[14]) >= 150000 and r[17]]
        wanted = {r[0] for r in rows}
        names = collections.defaultdict(list)
        with archive("alternateNamesV2.zip") as aliases:
            for line in io.TextIOWrapper(aliases.open("alternateNamesV2.txt")):
                a = line.rstrip("\n").split("\t")
                if a[1] in wanted and a[2] in ("ru", "en") and a[7] != "1" and a[6] != "1":
                    names[a[1]].append((a[2], a[4] == "1", a[3]))
        with urllib.request.urlopen(BASE + "admin1CodesASCII.txt") as response:
            regions = {a[0]: a[1] for a in (line.decode().rstrip("\n").split("\t") for line in response)}
        duplicates = collections.Counter((r[2] or r[1], r[8]) for r in rows)
        result = []
        for r in rows:
            city = dict(i=r[0], n=r[2] or r[1], c=r[8], t=r[17], p=int(r[14]), lat=float(r[4]), lon=float(r[5]))
            aliases = sorted(names[r[0]], key=lambda a: (a[0] != "ru", not a[1], len(a[2]), a[2]))
            russian = [a[2] for a in aliases if a[0] == "ru"]
            if russian:
                city["r"] = russian[0]
            search = list(dict.fromkeys([r[1]] + [a[2] for a in aliases]))
            search = [a for a in search if a != city["n"]]
            if search:
                city["a"] = "|".join(search)
            if duplicates[(city["n"], city["c"])] > 1:
                city["g"] = regions.get(r[8] + "." + r[10], r[10]) or r[0]
            result.append(city)
        result.sort(key=lambda c: (-c["p"], c["i"]))
        path = ROOT / "Sources/Hovrly/Resources/Cities.json"
        data = json.dumps(result, ensure_ascii=False, separators=(",", ":"))
        # Replace only after the complete download and conversion succeed.
        path.with_suffix(".new").write_text(data + "\n", encoding="utf-8")
        path.with_suffix(".new").replace(path)
        print(f"{len(result)} cities, {sum('r' in c for c in result)} Russian names, {len(data.encode())} bytes")


if __name__ == "__main__":
    rebuild()
