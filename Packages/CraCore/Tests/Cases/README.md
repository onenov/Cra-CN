# CraCore's behaviour, as cases

What CraCore's public functions answer, as JSON that needs no Swift to read. A core in another language
is right when it gives these answers. `Mobile/` isn't covered.

- `<Source file>.json`: the cases of the functions in that file of `Packages/CraCore/Sources/CraCore`.
- `types.json`: what each type named there is made of.
- `coverage.tsv`: every public function and value without cases, and why.

## A case

```json
{"id": "SidebarMerge.mergeList(base:local:remote:)", "takes": [["base", "[UUID]"], ...], "gives": "[UUID]", "cases": [
  {"name": "edge 7", "in": {"base": [], "local": [], "remote": ["00000007-..."]}, "out": ["00000007-..."]}
```

`in` has a value for each name in `takes`; `self` is the value a method is called on. A function without `takes`
is a constant. `out` is the answer. When a function changes what it's given, `out` is an object with its answer under
`result` and `self` or the parameter as `{"changed": {the fields that differ now, null for one that's gone}}`, or whole
when it isn't an object. An error is `{"throws": "..."}`.

| Type | Written as |
|---|---|
| Date | ISO 8601 in UTC, thousandths only when there are some; `distantPast`, `distantFuture` |
| Data | base64 |
| Set | a list in the order of its elements' JSON texts |
| Dictionary | an object when its keys are texts, a list of `[key, value]` otherwise |
| Range | `[low, high]` |
| enum | `"name"`, or `{"name": [what it carries]}`, an object when that is labelled |
| a type with `file form` in `types.json` | as Cra's own files hold it |
| a function given to a function | `{"table": [[[arguments], answer], ...], "else": the answer to anything else}` |

Compare numbers to one part in a billion. A text over 2,000 characters in an answer is `{"characters", "sha256"}`
(of its UTF-8). `<a new id>` stands for a UUID made up on the spot. Answers are for UTC, English (US), the home
folder `/Users/me` and the current folder `/`.

## Running them

- `scripts/test-core-cases.sh` asks today's CraCore every case and fails when an answer differs.
- `CRA_CASES_RECORD=1 scripts/test-core-cases.sh` writes today's answers, for a change that is meant. The pull
  request then shows each changed answer. Inputs stay, so a case written by hand (a name and `in`) gets its `out` here.
- `scripts/core-cases.py grow` finds cases for functions that have none.
- `scripts/core-cases.py words` asks every word the code's tables are looked up by and no case has asked yet, and keeps those
  that are answered another way than a word no table knows. `grow` does that for the functions it finds cases for. Run it
  after a table got new rows: no check notices those.
- `scripts/core-cases.py grow --more --kept <file>` leaves the cases there are and adds what CraCore's own tests ask, where it
  takes another way through the code or gets another kind of answer. `scripts/core-cases/capture.py` writes that file.
- `scripts/core-cases.py steady --with build/core-cases/answers` asks every case 20 times and removes those whose answer
  hangs on the order of a set or a dictionary, which Swift changes with every start. Run it after `grow`.
- `scripts/core-cases.py coverage` counts them, and fails when a public function is neither recorded nor listed.
- `scripts/core-cases.py check --with <program>` asks another program. It's run as `<program> <questions> <answers>`,
  reads one `{"id", "in"}` a line and writes one `{"out"}` a line.

The Swift that calls each function is written from the compiler's description of CraCore's API when the cases run
(`scripts/core-cases/api.py`), so a renamed function is reported, and nothing here breaks the build.
