#!/usr/bin/env bash
# SonarQube analysis. NOTE: the sonar-scanner-cli image has no find(1), so this
# script uses bash globbing only (globstar/nullglob).
#
# For Java projects uses compiled classes collected by the build stage into
# .sonar-classes/ (survives git checkout, unlike target/). If no compiled
# classes are available, excludes .java from analysis instead of failing
# (the Java analyzer refuses to run on uncompiled sources).
#
# SonarQube CE (9.9) has no branch analysis, so every non-default branch is
# analyzed into its own project: <base>_b_<sanitized-branch>. The default
# branch keeps the plain base project key.
set -uo pipefail
cd "$CI_PROJECT_DIR"
shopt -s globstar nullglob 2>/dev/null || true

# Branch-specific project key (CE: one project per non-default branch)
EXTRA=()
branch="${CI_COMMIT_BRANCH:-}"
if [ -n "$branch" ] && [ "$branch" != "${CI_DEFAULT_BRANCH:-}" ]; then
  base_key=$(sed -n 's/^sonar\.projectKey=//p' sonar-project.properties 2>/dev/null | head -1)
  [ -n "$base_key" ] || base_key="andreyovs_${CI_PROJECT_NAME:-unknown}"
  sbranch=$(printf '%s' "$branch" | sed 's/[^A-Za-z0-9]/_/g')
  EXTRA+=(-Dsonar.projectKey="${base_key}_b_${sbranch}")
  echo "branch project: ${base_key}_b_${sbranch} (branch: $branch)"
fi

classes=(.sonar-classes/**/*.class)
if [ "${#classes[@]}" -gt 0 ]; then
  declare -A seen=()
  dirs=()
  for f in "${classes[@]}"; do
    d="${f%/*}"
    if [ -z "${seen[$d]:-}" ]; then
      seen[$d]=1
      dirs+=("$d")
    fi
  done
  bins=$(IFS=,; echo "${dirs[*]}")
  echo "java binaries: $bins"
  sonar-scanner "${EXTRA[@]}" -Dsonar.java.binaries="$bins"
else
  javas=(./**/*.java)
  if [ "${#javas[@]}" -gt 0 ]; then
    echo "no compiled classes found - excluding **/*.java from analysis"
    sonar-scanner "${EXTRA[@]}" -Dsonar.exclusions="**/*.java"
  else
    sonar-scanner "${EXTRA[@]}"
  fi
fi
