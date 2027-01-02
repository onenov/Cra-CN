# What Cra does, in one list

`Tests/behaviours.tsv` names every app command, stored setting, file Cra keeps and function that animates, and beside
each the check that fails when it breaks. `scripts/behaviours.py` reads the names from the Swift, so the list can't
fall behind: `scripts/test.sh` fails when something new has no row, or a row names a check that isn't there.

Two more lists cover the rest: `Tests/web-features.tsv` is every way a page reaches its browser
([web-features.md](web-features.md)), and `Tests/promises/` is every fix that shipped ([testing.md](testing.md), rule 8).

## Adding something

1. Run `scripts/behaviours.py --update`. It adds the row, and fills in the check when one already names it.
2. If the third column says `gap`, write the check and name it: `scenarios <name>` or `tests <file>`.
3. Only when no test can judge it: `person: <why>`, with a line in [release-checklist.md](release-checklist.md) that says
   `behaviour: <name>` and what to look at.

The header's number of gaps only goes down, so a new behaviour can't be added as one.

## Which scenario really runs it

A test that names a function doesn't always run it. `scripts/behaviour-trace.py` asks the app itself: it runs scenarios
on a Cra built with `CRA_COVERAGE=1 scripts/build.sh debug` and writes down which animation lines each one ran.

It resumes where it stopped. `--write` sums the runs up in `build/trace/behaviours.tsv`, and
`scripts/behaviours.py --traced build/trace/behaviours.tsv` names the scenarios in the list.

## Does the check really catch it?

A scenario that runs a line hasn't proved what the line does. Two scripts close that:

- `scripts/motions.py` holds a scenario to the animations it is known to start, with their times and curves
  (`Tests/Motions/<scenario>.txt`, [testing.md](testing.md), "From outside the app").
- `scripts/faults.py` breaks behaviours on purpose, in a copy of the checkout and never in the checkout itself: a command
  that does nothing, a setting that is ignored, a file that is never found, an animation that takes twice as long. One
  build holds every fault, asleep until `CRA_FAULT=<kind>:<name>` wakes it, and each must fail the scenario its row names.
  One that doesn't is a weak check: make the check stronger.

An animation whose check is a scenario needs a `Tests/Motions` file for one of the scenarios its row names;
`scripts/behaviours.py` fails without it. `faults.py run` plays each scenario without the fault first, then with it, and
counts it as caught only when it fails twice with it. It runs three at a time (`CRA_LANES`).
