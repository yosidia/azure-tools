"""Generate a synthetic test list of bank + branch references for the
Bank & Branch Code Resolver agent.

- Bank names and codes are fictional (Contoso, Fabrikam, ...).
- Branch names are drawn from a pool of fictional localities, so the free-text
  inputs look like real branch references.
- The bank/branch COMBINATIONS are randomized, so a given branch does not
  necessarily exist for that bank in your index. This is intentional: the goal
  is to exercise the agent's batch lookup + structured output. Replace the BANKS
  and BRANCH_LOCALITIES lists with values that exist in your own search index
  to also check the resolved codes.

Outputs (written next to this script):
  bank-branch-<count>.txt  -> one free-text reference per line (paste into the agent)
  bank-branch-<count>.csv  -> input, expected_bank_code, expected_bank_name

Usage:
  python generate_test_list.py [--count 500] [--seed 42]
"""

import argparse
import csv
import os
import random

# Fictional bank codes and names.
BANKS = [
    ("101", "Contoso Bank"),
    ("102", "Fabrikam Savings"),
    ("103", "Northwind Trust"),
    ("104", "Adventure Works Bank"),
    ("105", "Tailspin Credit Union"),
    ("106", "Wide World Importers Bank"),
    ("107", "Litware National Bank"),
    ("108", "Proseware Financial"),
    ("109", "Woodgrove Bank"),
    ("110", "Coho Community Bank"),
    ("111", "Margie's Mutual"),
    ("112", "Lucerne Private Bank"),
]

# Fictional localities / neighborhoods used as branch names.
BRANCH_LOCALITIES = [
    "Springfield Central", "Springfield Riverside", "Springfield Heights",
    "Riverton Old Town", "Riverton Market Square", "Riverton Harbor",
    "Lakeview Center", "Lakeview North", "Lakeview Station",
    "Fairview Downtown", "Fairview Business Park", "Fairview Hillcrest",
    "Maplewood Center", "Maplewood East", "Maplewood Plaza",
    "Oakdale Main Street", "Oakdale Commons", "Oakdale West",
    "Brookfield Center", "Brookfield Airport", "Brookfield University",
    "Clearwater Bay", "Clearwater Center", "Clearwater Industrial",
    "Greenville Center", "Greenville Mall", "Greenville South",
    "Hillsboro Square", "Hillsboro Heights", "Hillsboro Junction",
    "Kingston Center", "Kingston Waterfront", "Kingston Gardens",
    "Ashford Central", "Ashford Retail Park", "Ashford Garden District",
    "Millbrook Center", "Millbrook Commons", "Millbrook Crossing",
    "Stonebridge Center", "Stonebridge Marina", "Stonebridge Park",
]

BRANCH_SUFFIXES = [
    "Main Branch", "Business Center", "", "", "", "Mall Branch", "Square",
]


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--count", type=int, default=500, help="number of references to generate")
    parser.add_argument("--seed", type=int, default=42, help="random seed (reproducible output)")
    args = parser.parse_args()

    max_unique = len(BANKS) * len(BRANCH_LOCALITIES) * len(set(BRANCH_SUFFIXES))
    if args.count > max_unique:
        parser.error(f"--count is too large; at most {max_unique} unique references can be generated")

    random.seed(args.seed)
    here = os.path.dirname(os.path.abspath(__file__))
    txt_path = os.path.join(here, f"bank-branch-{args.count}.txt")
    csv_path = os.path.join(here, f"bank-branch-{args.count}.csv")

    rows = []
    seen = set()
    while len(rows) < args.count:
        code, bank = random.choice(BANKS)
        locality = random.choice(BRANCH_LOCALITIES)
        suffix = random.choice(BRANCH_SUFFIXES)
        branch = f"{locality} {suffix}".strip()
        ref = f"{bank} - {branch}"
        if ref in seen:
            continue
        seen.add(ref)
        rows.append((ref, code, bank))

    with open(txt_path, "w", encoding="utf-8") as f:
        for ref, _code, _bank in rows:
            f.write(ref + "\n")

    with open(csv_path, "w", encoding="utf-8", newline="") as f:
        writer = csv.writer(f)
        writer.writerow(["input", "expected_bank_code", "expected_bank_name"])
        writer.writerows(rows)

    print(f"Wrote {len(rows)} references to:")
    print(f"  {txt_path}")
    print(f"  {csv_path}")


if __name__ == "__main__":
    main()
