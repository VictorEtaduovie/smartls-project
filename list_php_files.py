import os

base = os.path.abspath(".")

for root, _, files in os.walk(base):
    for f in files:
        if f.lower().endswith(".php"):
            full = os.path.join(root, f)
            rel = os.path.relpath(full, base)
            print(rel.replace("\\", "/"))
