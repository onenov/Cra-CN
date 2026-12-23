#!/bin/bash
# Prints the download counts of a release's update feeds (appcast*.xml), one tab-separated line each:
#   <recorded at, UTC>  <release tag>  <asset>  <download count>
#   scripts/feed-counts.sh v0.1.49
# GitHub resets the count when a release asset is replaced.
set -euo pipefail
TAG="${1:?usage: scripts/feed-counts.sh <release tag>}"
REPO="${CRA_REPO:-crabrowser/cra}"
NOW="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
gh api "repos/$REPO/releases/tags/$TAG" | python3 -c '
import json, sys
now, tag = sys.argv[1], sys.argv[2]
for asset in sorted(json.load(sys.stdin)["assets"], key=lambda a: a["name"]):
    name, count = asset["name"], asset["download_count"]
    if name.startswith("appcast") and name.endswith(".xml"):
        print(f"{now}\t{tag}\t{name}\t{count}")
' "$NOW" "$TAG"
