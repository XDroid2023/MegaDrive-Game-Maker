"""Build an offline lookup table from Libretro metadata, not game files."""
import collections
import json
import re
from pathlib import Path

tree = json.loads(Path(".build/tree.json").read_text())
covers = {item["path"][14:-4] for item in tree["tree"]
          if item["path"].startswith("Named_Boxarts/") and item["path"].endswith(".png")}
lookup = {}
serials = collections.defaultdict(set)
for entry in Path(".build/games.dat").read_text().split("\ngame (")[1:]:
    title = re.search(r'\n\s*name "([^"]+)"', entry)[1]
    title = re.sub(r'[&*/:`<>?\\|]', '_', title)
    serial = re.search(r'\n\s*serial "([^"]+)"', entry)
    if serial:
        key = re.sub('[^A-Z0-9]', '', serial[1].upper()).removeprefix("GM")
        if key:
            serials[key].add(title)
    if title in covers:
        for digest in re.findall(r'sha1 ([A-Fa-f0-9]{40})', entry):
            lookup[digest.lower()] = title

# Never select a random game for a shared or placeholder product ID.
for key, titles in serials.items():
    if len({name.split(" (")[0] for name in titles}) == 1 and titles & covers:
        lookup[key] = min(titles & covers, key=lambda name: (len(name), name))
Path("Artwork.json").write_text(json.dumps(lookup, sort_keys=True, indent=1) + "\n")
print(len(lookup), "lookup keys")
