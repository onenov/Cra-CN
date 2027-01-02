#!/usr/bin/env python3
"""The arithmetic of the engine's fingerprinting protection (cra_noise.h, which fingerprinting-protection.patch adds to
Chromium): what a page reads back must not contradict itself (#3227). Compiled on its own, so it runs without an engine;
Tests/Scenarios/fingerprinting-consistency.scenario checks the same in a page."""
import pathlib
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
PATCH = ROOT / "engine/chromium/patches/fingerprinting-protection.patch"
HEADER = "third_party/blink/public/common/fingerprinting_protection/cra_noise.h"

CPP = r'''
#include <cstdio>
#include <cstdlib>
#include <set>
#include "cra_noise.h"

using namespace blink::cra_noise;

#define CHECK(x) do { if (!(x)) { std::printf("line %d: %s\n", __LINE__, #x); std::exit(1); } } while (0)

int main() {
  CHECK(KeyForSite(0, "example.com") == 0);
  CHECK(KeyForSite(7, "example.com") != 0);
  CHECK(KeyForSite(7, "example.com") == KeyForSite(7, "example.com"));
  CHECK(KeyForSite(7, "example.com") != KeyForSite(7, "example.org"));
  CHECK(KeyForSite(7, "example.com") != KeyForSite(8, "example.com"));

  std::set<std::string> tables;
  for (uint64_t seed = 1; seed <= 2000; ++seed) {
    const uint64_t key = KeyForSite(seed, "example.com");
    int moved = 0, before = 0;
    std::string table;
    for (int level = 0; level < 256; ++level) {
      const int read = NoisedLevel(key, level);
      CHECK(std::abs(read - level) <= 3);
      CHECK(NoisedLevel(key, read) == read);  // read, drawn and read again
      CHECK(read >= before);                  // a gradient stays one
      before = read;
      moved += read != level;
      table += static_cast<char>(read);
    }
    CHECK(NoisedLevel(key, 0) == 0);
    CHECK(NoisedLevel(key, 255) == 255);
    CHECK(moved > 128);
    tables.insert(table);
  }
  CHECK(tables.size() == 2000);  // no two seeds read alike
  for (int level = 0; level < 256; ++level) CHECK(NoisedLevel(0, level) == level);
  std::puts("ok");
}
'''


def added_file(patch: str, path: str) -> str:
    part = patch.split(f"diff --git a/{path} b/{path}\n", 1)[1].split("\ndiff --git ", 1)[0]
    return "\n".join(line[1:] for line in part.splitlines() if line.startswith("+") and not line.startswith("+++")) + "\n"


class FingerprintingNoise(unittest.TestCase):
    def test_a_level_reads_back_the_same_however_it_is_read(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = pathlib.Path(tmp)
            (folder / "cra_noise.h").write_text(added_file(PATCH.read_text(), HEADER))
            (folder / "main.cc").write_text("#include <string>\n" + CPP)
            subprocess.run(["xcrun", "clang++", "-std=c++20", "-Wall", "-Wextra", "-Werror", "-fsanitize=undefined",
                            "-o", str(folder / "noise"), str(folder / "main.cc")], check=True)
            run = subprocess.run([str(folder / "noise")], capture_output=True, text=True)
            self.assertEqual((run.returncode, run.stdout), (0, "ok\n"))

    def test_every_canvas_readback_uses_it(self):
        patch = PATCH.read_text()
        self.assertIn("+    levels[level] = cra_noise::NoisedLevel(key, static_cast<uint8_t>(level));", patch)
        # Chromium's own noise reads neighbouring pixels, so it depends on the rectangle read.
        self.assertNotIn("+  NoisePixels(NoiseHash", patch)

    def test_shared_and_service_workers_get_the_key_of_their_top_level_site(self):
        patch = PATCH.read_text()
        for path in ["content/browser/worker_host/shared_worker_host.cc",
                     "content/browser/service_worker/embedded_worker_instance.cc"]:
            part = patch.split(f"diff --git a/{path} ", 1)[1].split("\ndiff --git ", 1)[0]
            self.assertIn("cra_noise::KeyForSite(", part)
            self.assertIn("top_level_site()", part)


if __name__ == "__main__":
    unittest.main()
