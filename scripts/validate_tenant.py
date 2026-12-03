#!/usr/bin/env python3
"""Validate tenant files. Run in CI on every PR touching tenants/*.yaml.

Hard failures (exit 1):
  - missing required keys
  - residency/region mismatch (EU data must stay in the EU, incl. failover region)
  - dedicated tier with SLO < 99.95 or shared with SLO < 99.9
  - duplicate tenant slugs
"""
import sys
import pathlib
import yaml

REQUIRED = {"tenant", "tier", "residency", "cloud", "region", "failover_region", "ring", "slo_availability", "sizing"}
PREFIX = {"eu": ("eu-", "europe-", "westeurope", "northeurope", "germanywestcentral"), "us": ("us-", "northamerica-", "eastus", "westus"), "in": ("ap-south-", "asia-south", "centralindia", "southindia")}


def region_ok(res: str, region: str) -> bool:
    return region.startswith(PREFIX[res])


def main() -> int:
    errors, seen = [], set()
    files = [p for p in pathlib.Path("tenants").glob("*.yaml") if not p.name.startswith("_")]
    for f in files:
        d = yaml.safe_load(f.read_text())
        missing = REQUIRED - d.keys()
        if missing:
            errors.append(f"{f}: missing keys {sorted(missing)}")
            continue
        if d["tenant"] in seen:
            errors.append(f"{f}: duplicate tenant {d['tenant']}")
        seen.add(d["tenant"])
        if d["tenant"] != f.stem:
            errors.append(f"{f}: tenant '{d['tenant']}' must match filename")
        res = d["residency"]
        if res not in PREFIX:
            errors.append(f"{f}: unknown residency {res}")
            continue
        for key in ("region", "failover_region"):
            if not region_ok(res, d[key]):
                errors.append(f"{f}: {key}={d[key]} violates residency={res}")
        floor = 99.95 if d["tier"] == "dedicated" else 99.9
        if d["slo_availability"] < floor:
            errors.append(f"{f}: slo_availability {d['slo_availability']} below tier floor {floor}")
    for e in errors:
        print("ERROR:", e)
    print(f"checked {len(files)} tenant file(s), {len(errors)} error(s)")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
