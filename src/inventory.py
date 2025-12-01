#!/usr/bin/env python3
from pathlib import Path
from collections import defaultdict


def get_dataset(file: Path) -> tuple[str | None, str]:
    parts = file.stem.replace(".zs", "").split("-")
    if len(parts) >= 2:
        return parts[0], parts[-1]
    else:
        return None, parts[0]


datasets = defaultdict(set)
OUTPUT = Path("output/merged")
files = list(OUTPUT.glob("*.nc"))
global_datasets = []

def main():
    for file in files:
        iso3, d = get_dataset(file)
        if iso3:
            datasets[d].add(iso3)
        else:
            global_datasets.append(d)


    i = 0
    for d in sorted(datasets):
        i += 1
        print(f"{i:2d}. {d:26s}", " ".join(sorted(datasets[d])))
    for d in global_datasets:
        i += 1
        print(f"{i:2d}. {d:26s}", "global")


if __name__ == "__main__":
    main()
