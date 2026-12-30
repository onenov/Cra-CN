# Privacy in the macOS maintenance build

Cra has no install check-in or usage reporting in this build. It ignores legacy usage
consent, install identifiers and reporting timestamps. The only field still read from
`sharing.json` is the crash-report watermark. A previous opt-out of all anonymous
data sets the crash preference to Never send. Otherwise its existing choice is kept.

Settings ▸ Privacy ▸ Data retains the separate crash-report choice. The existing
`Sharing.mayReport` guard only allows the upstream release bundle with an update
feed and the normal data directory, or an explicit test endpoint. The maintenance
bundle `browser.cra.orevx` does not send reports to the upstream service.

## Crash reports

macOS writes `~/Library/Logs/DiagnosticReports/Cra-*.ips` (and `Cra Helper (…)-*.ips`). 30 s
after launch an eligible build looks for ones written since the last look (`sharing.json`'s
`crashesSeenUntil`; the very first look only sets it, so reports from before the choice never
go), at most 5, newest first. Then, by the setting:

- **Ask each time:** "Cra quit unexpectedly" (or "Part of Cra stopped unexpectedly"), with
  Send, Show Report (opens exactly what would be sent in TextEdit) and Don't Send, and an
  "Always send crash reports" checkbox.
- **Send automatically:** sent without a dialog.
- **Never send:** passed over.

`POST https://crabrowser.app/api/crash` with `CrashReports.reduce`'s output, `{ id, header, body }`:

- `id`: a new random UUID.
- `header`: `app_name`, `app_version`, `build_version`, `slice_uuid`, `bundleID`, `bug_type`,
  `os_version`, `name`, `platform`.
- `body`: `exception`, `termination`, `asi`, `ktriageinfo`, `faultingThread`, `threads` (id, name,
  queue, triggered, frames; no registers), `lastExceptionBacktrace`, `usedImages` (name, uuid,
  base, size, arch, bundle id and version; no path), `legacyInfo`, `sharedCache`, `bundleInfo`,
  `cpuType`, `translated`, `procName`, `procRole`, `modelCode`, `osVersion`, `uptime`, and one thing
  macOS's report doesn't have, `craMemory` (Victor, 29 Dec 2026): how much memory Cra was using.

| `craMemory` | Example | Notes |
|---|---|---|
| `craMB` | `412` | Cra itself. |
| `pagesMB`, `gpuMB`, `utilityMB` | `1830` | Its page, GPU and other helpers, each kind added up. Left out when there were none. |
| `secondsBefore` | `41` | How long before the crash that was. |

The numbers are the last ones the performance recorder wrote in the session that crashed
(`Perf/blackbox.previous.json`; CraCore's `CrashMemory`). There is no `craMemory` when performance recording is
off, when Cra crashed before the recorder's first write (about a minute after launch), or when the file is from
another session or from after the crash.

When AppKit stops Cra on an Objective-C exception, Cra ends the app itself with the exception's
name, reason and the frames it was thrown from (image name + offset, no paths) as the termination
reason, which macOS puts in `termination.reasons`; the name and reason are also the crashed
thread's `queue` (`Sources/CraEngine/ExceptionDiagnostics.m`). They go through the same redaction as
the rest of the report.

Everything else in the .ips is dropped, among it `crashReporterKey` (the same for every report
from a Mac), `sleepWakeUUID`, `bootSessionUUID`, `userID`, `incident`, `procPath`, the parent and
responsible processes, `vmRegionInfo` (names mapped files), `storeInfo` and `trialInfo`. The
result then goes through `DiagnosticsRedaction` (addresses keep their host, the home folder
becomes `~`). Over 512 KB, only the crashed thread is kept. A failed send isn't retried.
