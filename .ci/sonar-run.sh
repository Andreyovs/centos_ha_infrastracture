#!/usr/bin/env bash
# SonarQube analysis. NOTE: the sonar-scanner-cli image has no find(1), so this
# script uses bash globbing only (globstar/nullglob).
# For Java projects uses compiled classes collected by the build stage into
# .sonar-classes/ (survives git checkout, unlike target/). If no compiled
# classes are available, excludes .java from analysis instead of failing
# (the Java analyzer refuses to run on uncompiled sources).
set -uo pipefail
cd "$CI_PROJECT_DIR"
shopt -s globstar nullglob 2>/dev/null || true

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
  bins=$(IFS=,; printf '%s' "${dirs[*]}")
  echo "java binaries: $bins"
  sonar-scanner -Dsonar.java.binaries="$bins"
else
  javas=(./**/*.java)
  if [ "${#javas[@]}" -gt 0 ]; then
    echo "no compiled classes found - excluding **/*.java from analysis"
    sonar-scanner -Dsonar.exclusions="**/*.java"
  else
    sonar-scanner
  fi
fi
