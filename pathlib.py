from pathlib import Path

root = Path("/path/to/folder")

for f in root.rglob("*.php"):
    print(f.name)
