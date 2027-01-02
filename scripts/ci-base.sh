#!/bin/bash
# What a CI run for a push to main compares itself with (.github/workflows/ci.yml, job "changes"): the newest commit
# before this one whose CI run passed. Reads those runs on stdin, newest first, one "<event> <commit>" per line, and
# prints the commit, or nothing when there is none (the workflow then runs everything).
# Compared with the push before it, a run never made up the builds of one that was cancelled or got no runner: on
# 30 Dec 2026 no run built the iPhone app with the CraCore code of c28e05820..6eba9c4d5. Tested by Tests/test_ci_workflow.py.
set -u
head=$(git rev-parse HEAD) || exit 0
while read -r event commit; do
  # A fork's pull request from its own branch "main" is listed under main too.
  case "$event" in push|schedule) ;; *) continue ;; esac
  [ "$commit" != "$head" ] || continue
  git merge-base --is-ancestor "$commit" HEAD 2>/dev/null || continue
  echo "$commit"
  exit 0
done
exit 0
