#!/usr/bin/env python3
"""What .github/workflows/ci.yml runs on a debug build."""
from pathlib import Path
import os
import re
import subprocess
import tarfile
import tempfile
import textwrap
import unittest

ROOT = Path(__file__).resolve().parents[1]


def step(workflow, name):
    """The text of the step called `name`: from its `- name:` line to the next step's."""
    match = re.search(r"\n( +)- name: " + re.escape(name) + r"\n(.*?)(?=\n\1- |\n\S|\Z)", workflow, re.S)
    return match and match.group(0)


class CIWorkflowTests(unittest.TestCase):
    def test_the_scenario_on_the_debug_build_reports_its_budgets(self):
        # Budgets are a release build's numbers (the recorder costs 0.15-0.3 % of a core on debug, budget 0.1 %): the
        # step failed on all 13 runs before 8 Dec 2026, so a crash in the journey looked like every other run.
        ci = (ROOT / ".github/workflows/ci.yml").read_text()
        self.assertIn("scripts/build.sh debug", ci, "ci.yml no longer builds debug: give the Scenario step its budgets back")
        scenario = step(ci, "Scenario")
        self.assertIsNotNone(scenario, "ci.yml has no Scenario step")
        self.assertRegex(scenario, r"CRA_BUDGETS: report")

    def test_a_crash_in_mains_scenario_fails_the_build(self):
        # Engine -4 (pinned 67051cb13, 19 Dec 2026) crashed Cra at launch on the slower runners (a bookmarks CHECK) on
        # every main commit for an hour, and CI stayed green: the Scenario step doesn't block (budgets stay notes).
        ci = (ROOT / ".github/workflows/ci.yml").read_text()
        scenario = step(ci, "Scenario")
        self.assertIn("tee build/scenario.out", scenario)
        crash = step(ci, "Cra didn't crash")
        self.assertIsNotNone(crash, "ci.yml has no step that fails on a crash in the Scenario step")
        self.assertNotIn("continue-on-error", crash)
        self.assertIn("always()", crash)
        self.assertIn("build/scenario.out", crash)
        for line in ("Cra ended on signal", "crash report"):
            self.assertIn(line, crash)
        # The phrases are scenario.sh's own.
        source = (ROOT / "scripts/scenario.sh").read_text() + (ROOT / "scripts/scenario-files.sh").read_text()
        self.assertIn('problem "Cra ended on signal', source)
        self.assertIn('problem "crash report', source)

    def test_the_tests_job_checks_the_translations(self):
        # Only scripts/test.sh ran them, and CI runs that on a branch's first push alone: a translation pull request
        # (#2392) was green with 7 pieces the check refuses (22 Dec 2026).
        ci = (ROOT / ".github/workflows/ci.yml").read_text()
        job = ci[ci.index("\n  test:\n"):]
        translations = step(job[:re.search(r"\n  [a-z-]+:\n", job[1:]).start() + 1], "Translations")
        self.assertIsNotNone(translations, "the Tests job has no Translations step")
        self.assertIn("python3 -I scripts/l10n.py check", translations)
        self.assertIn("python3 Tests/test_l10n.py", translations)
        self.assertNotIn("\n        if:", translations, "it runs for every pull request and push")
        self.assertNotIn("continue-on-error", translations)


def outputs(*paths, arch_code=""):
    """Every line scripts/ci-changes.sh prints for a change to `paths`, as {name: raw value}.
    `arch_code` is a file whose diff touches #if arch(…), as the workflow finds it."""
    env = {**os.environ, "ARCH_CODE": arch_code}
    out = subprocess.run([str(ROOT / "scripts/ci-changes.sh")], input="".join(p + "\n" for p in paths),
                         capture_output=True, text=True, check=True, env=env).stdout
    return dict(line.split("=", 1) for line in out.splitlines())


def needs(*paths, arch_code=""):
    """Which macOS jobs a change to `paths` takes: {"app": bool, "ios": bool, "arch": bool}."""
    out = outputs(*paths, arch_code=arch_code)
    return {k: out[k] == "true" for k in ("app", "ios", "arch")}


def release_commands():
    """Every `gh release create` in scripts/ and the workflows, as (file, the whole command on one line)."""
    found = []
    for path in sorted([*ROOT.glob("scripts/**/*"), *ROOT.glob(".github/**/*")]):
        if not path.is_file() or path.suffix not in (".sh", ".yml", ".yaml", ".py", ""):
            continue
        text = path.read_text(errors="replace").replace("\\\n", " ")
        found += [(str(path.relative_to(ROOT)), line.strip()) for line in text.splitlines()
                  if re.search(r"gh release create|[\"']release[\"'],\s*[\"']create[\"']", line)
                  and not line.lstrip().startswith("#")]
    return found


class LatestReleaseTests(unittest.TestCase):
    """Every installed Cra reads its update feed from releases/latest/download/appcast.xml, and the website and README
    download from there. A release that isn't the Mac app must never become the latest one, or updates and downloads
    stop for everyone."""

    def test_only_the_mac_release_can_be_the_latest_one(self):
        commands = release_commands()
        self.assertIn(".github/workflows/release.yml", [f for f, _ in commands], "the Mac release is no longer found")
        for file, command in commands:
            if file == ".github/workflows/release.yml":
                continue
            with self.subTest(file=file):
                self.assertIn("--prerelease", command)
                self.assertIn("--latest=false", command)

    def test_nothing_else_makes_a_release_the_latest(self):
        for path in [*ROOT.glob("scripts/**/*.sh"), *ROOT.glob("scripts/**/*.py"), *ROOT.glob(".github/**/*.yml")]:
            with self.subTest(file=str(path.relative_to(ROOT))):
                self.assertNotRegex(path.read_text(errors="replace"), r"--latest(?!=false)\b|make_latest|action-gh-release")

    def test_the_mac_release_workflow_starts_on_v_tags_alone(self):
        release = (ROOT / ".github/workflows/release.yml").read_text()
        self.assertRegex(release, r'tags: \["v\*"\]')


class CIChangesTests(unittest.TestCase):
    """Which macOS jobs a push or pull request takes (18 Dec 2026: jobs ran 5-14 min but waited 10-50 for a runner,
    and every run took four). A job left out must be one that can't fail on the change."""

    def test_a_swift_change_builds_the_mac_app_but_not_intel_or_the_iphone_on_its_own(self):
        self.assertEqual(needs("Sources/Cra/UI/PaneToolbarView.swift"), {"app": True, "ios": False, "arch": False})

    def test_cracore_builds_both_apps(self):
        self.assertEqual(needs("Packages/CraCore/Sources/CraCore/ToolbarAddressText.swift"),
                         {"app": True, "ios": True, "arch": False})

    def test_the_iphone_app_alone_skips_the_mac_builds(self):
        self.assertEqual(needs("iOS/Cra/App.swift"), {"app": False, "ios": True, "arch": False})

    def test_the_app_for_other_systems_builds_neither_the_mac_app_nor_the_iphone(self):
        self.assertEqual(needs("desktop/src/main.rs"), {"app": False, "ios": False, "arch": False})
        self.assertTrue(needs("desktop/src/main.rs", "Sources/Cra/App/main.swift")["app"], "a Mac change beside it still builds")

    def test_tests_and_text_build_nothing_but_still_run_tests(self):
        # The Tests job has no condition: it always runs.
        self.assertEqual(needs("Tests/Scenarios/a.scenario", "Packages/CraCore/Tests/CraCoreTests/A.swift", "docs/x.md"),
                         {"app": False, "ios": False, "arch": False})

    def test_engine_bridge_and_build_scripts_build_intel(self):
        for path in ("engine/chromium/cra/a.mm", "Sources/CraEngine/include/CraEngine.h", "scripts/build.sh", "Package.swift"):
            with self.subTest(path=path):
                self.assertTrue(needs(path)["arch"])
                self.assertTrue(needs(path)["app"])

    def test_code_for_one_cpu_builds_intel(self):
        self.assertTrue(needs("Sources/Cra/Services/Hardware.swift", arch_code="Sources/Cra/Services/Hardware.swift")["arch"])

    def test_the_workflow_itself_runs_everything(self):
        self.assertEqual(needs(".github/workflows/ci.yml"), {"app": True, "ios": True, "arch": True})
        self.assertEqual(needs("scripts/ci-changes.sh"), {"app": True, "ios": True, "arch": True})
        self.assertEqual(needs("scripts/ci-base.sh"), {"app": True, "ios": True, "arch": True})

    def test_ci_yml_gates_the_jobs_on_it_and_never_the_tests(self):
        ci = (ROOT / ".github/workflows/ci.yml").read_text()
        self.assertIn("scripts/ci-changes.sh", ci)
        body = ci[ci.index("\njobs:\n"):]
        heads = list(re.finditer(r"^  ([a-z-]+):$", body, re.M))
        jobs = {m.group(1): body[m.end():(heads[i + 1].start() if i + 1 < len(heads) else len(body))]
                for i, m in enumerate(heads)}
        self.assertEqual(re.findall(r"\n    if: (.*)", jobs["test"]), ["github.event.pull_request.draft != true"],
                         "the Tests job must run on every change, a draft pull request's aside")
        self.assertIn("needs.changes.outputs.ios", jobs["iphone"])
        self.assertIn("needs.changes.outputs.app", jobs["build"])
        self.assertIn("needs.changes.outputs.arch", jobs["build-intel"])
        # Intel on main too only when the change can differ by CPU; once a day main builds everything.
        self.assertNotIn("github.event_name == 'push'", jobs["build-intel"])
        self.assertIn("schedule:", ci[:ci.index("\njobs:\n")])
        # ... in a concurrency group of its own, so a push to main never cancels it while it waits for a runner.
        self.assertIn("github.event_name == 'schedule' && '-daily'", ci[:ci.index("\njobs:\n")])
        self.assertIn("arch\\((x86_64|arm64)\\)", jobs["changes"])
        # A draft takes no macOS runner: Tests skips itself, the builds with the job they need. Marked ready, it runs.
        self.assertRegex(jobs["changes"], r"\n    if: github.event.pull_request.draft != true\n")
        for name in ("iphone", "build", "build-intel"):
            self.assertIn("\n    needs: changes\n", jobs[name], name)
            self.assertNotRegex(jobs[name], r"\n    if: .*(always|cancelled)\(\)", name)
        types = re.search(r"pull_request:\n    types: \[(.*?)\]", ci).group(1).split(", ")
        self.assertEqual(set(types), {"opened", "synchronize", "reopened", "ready_for_review", "converted_to_draft"})
        # The non-blocking launch checks run on main, where a failure is seen, not on every pull request.
        for name in ("Smoke test", "Scenario"):
            self.assertRegex(step(ci, name), r"if: github.event_name != 'pull_request'")


class PullRequestChecksTests(unittest.TestCase):
    """What a pull request's own build runs that a contributor often can't: the scenarios it adds or changes (no engine
    on their Mac) and the real-app MCP suites. On 19 Dec 2026 three contributor PRs reached review with a scenario never
    run in Cra and three with MCP changes never run through mcp_*.py; each waited for an idle Mac here."""

    def test_changed_scenarios_are_listed_by_name(self):
        out = outputs("Tests/Scenarios/zap-ad-frame.scenario", "Tests/Scenarios/video-watch-on-play.scenario",
                      "Sources/Cra/Services/PageScript.swift", "Tests/Scenarios/README.md")
        # PageScript.swift's row adds its media scenarios after the changed ones, each name once.
        self.assertEqual(out["scenarios"], "zap-ad-frame,video-watch-on-play,player-island,widevine-in-a-frame")

    def test_only_plain_scenario_names_are_listed(self):
        # A name goes on a shell command line in the workflow: nothing but letters, digits, dot, dash and underscore.
        out = outputs("Tests/Scenarios/a b.scenario", "Tests/Scenarios/$(x).scenario", "Tests/Scenarios/sub/c.scenario",
                      "Tests/Scenarios/ok-1.scenario")
        self.assertEqual(out["scenarios"], "ok-1")

    def test_no_scenario_lists_nothing(self):
        self.assertEqual(outputs("Sources/Cra/UI/PaneToolbarView.swift")["scenarios"], "")

    def test_code_with_mapped_scenarios_runs_them(self):
        # #2120 (19 Dec 2026) moved the bundled block lists to declarativeNetRequest with CI green: no scenario changed,
        # so none ran, and blocked-frame-collapses failed 2 runs in 4 here (an ad frame loaded before the rules applied).
        out = outputs("Sources/Cra/Services/BlockLists.swift")
        self.assertIn("blocked-frame-collapses", out["scenarios"].split(","))
        self.assertIn("blocked-request-fails", out["scenarios"].split(","))

    def test_mapped_and_changed_scenarios_are_listed_once(self):
        out = outputs("Tests/Scenarios/blocked-request-fails.scenario", "Sources/Cra/Services/BlockLists.swift",
                      "Tests/Scenarios/zap-ad-frame.scenario")
        names = out["scenarios"].split(",")
        self.assertEqual(names[:2], ["blocked-request-fails", "zap-ad-frame"], "the changed ones first")
        self.assertEqual(len(names), len(set(names)))
        self.assertIn("blocked-frame-collapses", names)

    def test_the_map_names_real_scenarios_and_valid_paths(self):
        rows = [line.split("\t") for line in (ROOT / "Tests/scenario-paths.tsv").read_text().splitlines()
                if line.strip() and not line.startswith("#")]
        self.assertTrue(rows)
        for row in rows:
            with self.subTest(row=row):
                self.assertEqual(len(row), 2, "a path pattern, a tab, then scenario names joined by commas")
                re.compile(row[0])
                for name in row[1].split(","):
                    self.assertRegex(name, r"^[A-Za-z0-9._-]+$")
                    self.assertTrue((ROOT / f"Tests/Scenarios/{name}.scenario").is_file(), name)

    def test_mcp_code_runs_the_mcp_suites(self):
        for path in ("Sources/Cra/Services/MCPServer.swift", "Sources/Cra/Services/MCPPage.swift",
                     "Packages/CraCore/Sources/CraCore/MCPPeerCache.swift", "Sources/CraCLI/main.c", "Tests/mcp_cli.py",
                     # An agent's header rules: #2778 merged without mcp_agent's browser_headers checks (26 Dec).
                     "Sources/Cra/Services/BrowserHeadersService.swift",
                     "Sources/Cra/Services/ChromiumFilterLists+HeaderBridge.swift",
                     "Packages/CraCore/Sources/CraCore/BrowserHeadersDNR.swift"):
            with self.subTest(path=path):
                self.assertEqual(outputs(path)["mcp"], "true")
        self.assertEqual(outputs("Sources/Cra/UI/PaneToolbarView.swift")["mcp"], "false")

    def test_the_build_job_runs_them_on_pull_requests_without_blocking(self):
        ci = (ROOT / ".github/workflows/ci.yml").read_text()
        for name, gate in (("Changed scenarios", "needs.changes.outputs.scenarios != ''"),
                           ("MCP suites", "needs.changes.outputs.mcp == 'true'")):
            with self.subTest(step=name):
                text = step(ci, name)
                self.assertIsNotNone(text, f"ci.yml has no {name} step")
                self.assertIn("github.event_name == 'pull_request'", text)
                self.assertIn(gate, text)
                # Not blocking until steady on GitHub's runners; the reviewer reads the step summary.
                self.assertIn("continue-on-error: true", text)
                self.assertIn("GITHUB_STEP_SUMMARY", text)
        self.assertIn("scenarios: ${{ steps.diff.outputs.scenarios }}", ci)
        self.assertIn("mcp: ${{ steps.diff.outputs.mcp }}", ci)


def pull_request_base(expression, stale_base):
    """What a ci.yml `${{ … }}` base expression gives on a pull_request run. `github.event.pull_request.base.sha` is
    main's tip when the PR was opened or last pushed (`stale_base`); a `github.event_name == 'pull_request' && '<ref>'`
    branch gives that ref."""
    first = expression.split("||")[0]
    if "github.event.pull_request.base.sha" in first:
        return stale_base
    match = re.search(r"github\.event_name == 'pull_request' && '([^']+)'", first)
    return match.group(1) if match else None


class PullRequestBaseTests(unittest.TestCase):
    """CI checks out the PR merged into main as main is now. Measured from `pull_request.base.sha`, main's own commits
    since the PR was opened counted as the PR's: #2112 (19 Dec 2026) ran home-page-site-hover, changed on main by
    32ac86b78 after the PR's base, and the coverage gate measured main's lines as the PR's."""

    def git(self, repo, *args):
        return subprocess.run(["git", "-C", repo, *args], capture_output=True, text=True, check=True).stdout

    def test_a_pull_requests_changes_are_its_own_against_the_main_it_is_merged_into(self):
        import tempfile
        ci = (ROOT / ".github/workflows/ci.yml").read_text()
        expressions = re.findall(r"BASE: \$\{\{ (.*?) \}\}", ci) + re.findall(r'coverage\.py --base "\$\{\{ (.*?) \}\}"', ci)
        self.assertEqual(len(expressions), 2, "ci.yml's Files changed BASE and the coverage --base")
        with tempfile.TemporaryDirectory() as repo:
            env = ["-c", "user.name=t", "-c", "user.email=t@example.com"]
            self.git(repo, "init", "-q", "-b", "main")
            def commit(path, message):
                Path(repo, path).parent.mkdir(parents=True, exist_ok=True)
                Path(repo, path).write_text(message)
                self.git(repo, "add", path)
                self.git(repo, *env, "commit", "-q", "-m", message)
            commit("README", "start")
            opened = self.git(repo, "rev-parse", "HEAD").strip()
            self.git(repo, "checkout", "-q", "-b", "pr")
            commit("Tests/Scenarios/space-creation.scenario", "the PR's change")
            self.git(repo, "checkout", "-q", "main")
            commit("Tests/Scenarios/home-page-site-hover.scenario", "main moves on")
            # actions/checkout on a pull_request checks out refs/pull/<n>/merge: the PR merged into main as it is now.
            self.git(repo, *env, "merge", "-q", "--no-ff", "-m", "merge", "pr")
            for expression in expressions:
                base = pull_request_base(expression, opened)
                self.assertIsNotNone(base, expression)
                changed = self.git(repo, "diff", "--name-only", base, "HEAD").split()
                self.assertEqual(changed, ["Tests/Scenarios/space-creation.scenario"], expression)


class MainBaseTests(unittest.TestCase):
    """A push to main compared itself with the push before it, so when that one's run was cancelled or got no runner, no
    run ever made up its builds: on 30 Dec 2026 none built the iPhone app with the CraCore code of c28e05820..6eba9c4d5.
    It compares with the last commit whose run passed. These run ci.yml's own step, with a stand-in for `gh`."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.repo = Path(folder.name) / "repo"
        self.repo.mkdir()
        self.git("init", "-q", "-b", "main")
        self.passed = self.commit("README", "a run that passed")
        self.cancelled = self.commit("iOS/Cra/App.swift", "its run was cancelled")
        self.head = self.commit("Sources/Cra/UI/PaneToolbarView.swift", "the newest push")

    def git(self, *args):
        return subprocess.run(["git", "-C", str(self.repo), "-c", "user.name=t", "-c", "user.email=t@example.com", *args],
                              capture_output=True, text=True, check=True).stdout.strip()

    def commit(self, path, message):
        (self.repo / path).parent.mkdir(parents=True, exist_ok=True)
        (self.repo / path).write_text(message)
        self.git("add", path)
        self.git("commit", "-q", "-m", message)
        return self.git("rev-parse", "HEAD")

    def builds(self, event, runs):
        """The builds the "Files changed" step asks for at HEAD. `runs` is what GitHub lists as passed, newest first, as
        "<event> <commit>"; None when the list can't be read."""
        ci = (ROOT / ".github/workflows/ci.yml").read_text()
        script = textwrap.dedent(step(ci, "Files changed").split("        run: |\n", 1)[1].split("\n\n  test:")[0])
        self.assertNotIn("${{", script)
        tools = self.repo.parent / "bin"
        tools.mkdir(exist_ok=True)
        (tools / "runs").write_text("".join(run + "\n" for run in runs or []))
        (tools / "gh").write_text("#!/bin/bash\n" + ("exit 1\n" if runs is None else f'cat "{tools}/runs"\n'))
        (tools / "gh").chmod(0o755)
        if not (self.repo / "scripts").exists():
            (self.repo / "scripts").symlink_to(ROOT / "scripts")
        output = self.repo.parent / "output"
        output.write_text("")
        env = {**os.environ, "PATH": f"{tools}:{os.environ['PATH']}", "GITHUB_OUTPUT": str(output), "EVENT": event,
               "BASE": "HEAD^1" if event == "pull_request" else "", "GH_REPO": "o/r", "GH_TOKEN": "none"}
        subprocess.run(["bash", "-e", "-c", script], cwd=self.repo, env=env, check=True, capture_output=True)
        out = dict(line.split("=", 1) for line in output.read_text().splitlines())
        return {name for name in ("app", "ios", "arch") if out[name] == "true"}

    def test_a_push_builds_what_a_cancelled_run_left_out(self):
        self.assertEqual(self.builds("push", [f"push {self.passed}"]), {"app", "ios"})

    def test_a_push_after_a_run_that_passed_builds_only_its_own_change(self):
        self.assertEqual(self.builds("push", [f"push {self.cancelled}", f"push {self.passed}"]), {"app"})

    def test_only_mains_own_earlier_runs_count(self):
        # A fork's pull request from its branch "main" is in GitHub's list for main (notm1ke, 29 Dec 2026); a run of this
        # same commit covers nothing before it; a commit that isn't in main's history can't be a base.
        self.git("checkout", "-q", "-b", "elsewhere", self.passed)
        elsewhere = self.commit("docs/x.md", "not on main")
        self.git("checkout", "-q", "main")
        runs = [f"push {self.head}", f"pull_request {self.cancelled}", f"push {elsewhere}", f"schedule {self.passed}"]
        self.assertEqual(self.builds("push", runs), {"app", "ios"})

    def test_everything_builds_when_it_cannot_tell(self):
        for runs in (None, [], ["push " + "1" * 40]):
            with self.subTest(runs=runs):
                self.assertEqual(self.builds("push", runs), {"app", "ios", "arch"})

    def test_the_daily_run_builds_everything_and_a_pull_request_its_own_change(self):
        self.assertEqual(self.builds("schedule", [f"push {self.cancelled}"]), {"app", "ios", "arch"})
        self.assertEqual(self.builds("pull_request", [f"push {self.passed}"]), {"app"})

    def test_the_job_may_read_the_runs(self):
        ci = (ROOT / ".github/workflows/ci.yml").read_text()
        job = ci[ci.index("\n  changes:\n"):ci.index("\n  test:\n")]
        self.assertRegex(job, r"permissions:\n      contents: read\n      actions: read\n")
        self.assertIn("runs?branch=main&status=success", job)


class ReleaseDSYMTests(unittest.TestCase):
    """Release builds extract and verify dSYMs before stripping, and release packaging + CI preserve them."""

    def test_build_strips_release_binaries_after_extracting_dsyms_and_before_signing(self):
        build = (ROOT / "scripts/build.sh").read_text()
        strip_script = (ROOT / "scripts/strip-release-binaries.sh").read_text()
        self.assertIn('scripts/strip-release-binaries.sh "$STAGE/dSYMs"', build)
        self.assertLess(build.index("scripts/strip-release-binaries.sh"), build.index("scripts/check-load-paths.sh"))
        self.assertLess(build.index("scripts/check-load-paths.sh"), build.index("codesign --force"))
        self.assertIn('FINAL_DSYMS="$(dirname "$FINAL_APP")/dSYMs"', build)
        self.assertNotIn("2>/dev/null || true", strip_script)
        self.assertIn('"$STRIP" -x "$bin"', strip_script)

    def test_release_packaging_and_workflows_preserve_dsym_archives(self):
        release_sh = (ROOT / "scripts/release.sh").read_text()
        keep_pending = (ROOT / "scripts/keep-pending.sh").read_text()
        release_yml = (ROOT / ".github/workflows/release.yml").read_text()
        nightly_yml = (ROOT / ".github/workflows/nightly.yml").read_text()

        self.assertIn('ditto -c -k --keepParent "$DSYMS" "build/dist/Cra$SUFFIX-dSYMs.zip"', release_sh)
        self.assertIn('for dsym_bin in Cra CraPluginHost CraPinchHelper CraDockTile; do', release_sh)
        self.assertIn('Cra$SUFFIX-dSYMs.zip', keep_pending)
        self.assertIn('cp "$RESUME/$ARCH/Cra$SUFFIX-dSYMs.zip" "build/dist/Cra$SUFFIX-dSYMs.zip"', release_sh)

        checksums = step(release_yml, "Checksums for both CPUs")
        self.assertIsNotNone(checksums)
        self.assertIn("Cra-dSYMs.zip", checksums)
        self.assertIn("Cra-Intel-dSYMs.zip", checksums)
        self.assertIn("sha256sum Cra*.zip Cra*.dmg Cra*.delta > SHA256SUMS.txt", checksums)

        self.assertIn("name: cra-release-dsyms", nightly_yml)
        self.assertIn("build/Cra-dSYMs.zip", nightly_yml)


class NightlyShardTests(unittest.TestCase):
    def test_the_nightlys_macs_are_in_dark_mode_before_the_scenarios_run(self):
        # On GitHub's Macs, in light mode, eleven scenarios with dark mode's colours never passed (31 Dec 2026).
        nightly = (ROOT / ".github/workflows/nightly.yml").read_text()
        dark = nightly.find("run: scripts/ci-dark-mode.sh")
        self.assertGreater(dark, 0, "nothing puts the nightly's Macs in dark mode")
        self.assertLess(dark, nightly.index("scripts/scenario.sh solid-spaces"))

    def test_only_githubs_macs_are_put_in_dark_mode(self):
        env = {**os.environ, "GITHUB_ACTIONS": ""}
        run = subprocess.run([ROOT / "scripts/ci-dark-mode.sh"], env=env, capture_output=True, text=True)
        self.assertEqual(run.returncode, 2, run.stdout + run.stderr)

    def test_scenarios_on_githubs_macs_take_reduce_motion_as_off(self):
        """GitHub's virtual Macs have Reduce motion and Reduce transparency on. Without this a scenario that knows its
        animations (Tests/Motions) fails there on every pull request, whatever the change (#3319, 2 Jan 2027)."""
        for name, file in (("Scenario", "ci.yml"), ("Changed scenarios", "ci.yml"), ("Scenarios", "nightly.yml")):
            text = (ROOT / ".github/workflows" / file).read_text()
            step = text.split(f"- name: {name}\n", 1)[1].split("- name: ", 1)[0]
            self.assertIn('CRA_TEST_REDUCE: "off"', step, f"{file}: {name}")

    def test_every_scenario_is_in_one_of_the_nightlys_jobs(self):
        # The job list and the n of k/n are written apart: a list of 4 with k/6 would leave a third of them out, unseen.
        nightly = (ROOT / ".github/workflows/nightly.yml").read_text()
        shards = re.search(r"\|\| '(\[1, [\d, ]+\])'\)", nightly)
        self.assertIsNotNone(shards, "nightly.yml has no list of scenario jobs")
        jobs = [int(n) for n in re.findall(r"\d+", shards.group(1))]
        self.assertEqual(jobs, list(range(1, len(jobs) + 1)))
        self.assertEqual(re.findall(r"CRA_SCENARIO_SHARD: \$\{\{ matrix\.shard \}\}/(\d+)", nightly), [str(len(jobs))])
        self.assertEqual(set(re.findall(r"matrix\.shard \}\}/(\d+)", nightly)), {str(len(jobs))}, "a job's name or summary says another count")
        # At night they may all run at once: both backdrops' jobs.
        self.assertEqual(max(int(n) for n in re.findall(r'echo "scenarios=(\d+)"', nightly)), 2 * len(jobs))


class ScenarioLogsTests(unittest.TestCase):
    def test_logs_with_a_question_mark_in_a_name_are_kept(self):
        # GitHub refuses a folder with such a name in it, and the logs of the job that failed were lost.
        with tempfile.TemporaryDirectory() as folder:
            posts = Path(folder) / "build/scenarios/passkey/posts"
            posts.mkdir(parents=True)
            (posts / "passkey?got=from-extension").write_text("kept")
            subprocess.run([ROOT / "scripts/pack-scenario-logs.sh", folder], check=True, capture_output=True)
            with tarfile.open(Path(folder) / "build/scenario-logs.tar.gz") as packed:
                kept = packed.extractfile("scenarios/passkey/posts/passkey?got=from-extension")
                self.assertEqual(kept.read(), b"kept")

    def test_a_scenarios_own_copy_of_cra_is_left_out(self):
        # Two scenarios run a copy of the app in their folder: a job's logs were 500 MB with it, 2 MB without (31 Dec 2026).
        with tempfile.TemporaryDirectory() as folder:
            scenario = Path(folder) / "build/scenarios/app-replaced"
            (scenario / "app/Cra.app/Contents").mkdir(parents=True)
            (scenario / "app/Cra.app/Contents/Info.plist").write_text("the app")
            (scenario / "cra.log").write_text("kept")
            subprocess.run([ROOT / "scripts/pack-scenario-logs.sh", folder], check=True, capture_output=True)
            with tarfile.open(Path(folder) / "build/scenario-logs.tar.gz") as packed:
                self.assertIn("scenarios/app-replaced/cra.log", packed.getnames())
                self.assertEqual([n for n in packed.getnames() if "Cra.app" in n], [])

    def test_a_job_that_ran_no_scenario_has_nothing_to_pack(self):
        with tempfile.TemporaryDirectory() as folder:
            subprocess.run([ROOT / "scripts/pack-scenario-logs.sh", folder], check=True, capture_output=True)
            self.assertFalse((Path(folder) / "build").exists())

    def test_no_workflow_uploads_the_logs_as_a_folder(self):
        for workflow in (ROOT / ".github/workflows").glob("*.yml"):
            self.assertNotRegex(workflow.read_text(), r"path: build/scenarios\s", workflow.name)


if __name__ == "__main__":
    unittest.main()
