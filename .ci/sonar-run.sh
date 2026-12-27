#!/usr/bin/env bash
# SonarQube analysis. For Java projects uses compiled classes collected by the
# build stage into .sonar-classes/ (survives git checkout, unlike target/).
# If no compiled classes are available, excludes .java from analysis instead
# of failing (the Java analyzer refuses to run on uncompiled sources).
set -uo pipefail
cd "$CI_PROJECT_DIR"

if [ -d .sonar-classes ] && [ -n "$(find .sonar-classes -type f -name '*.class' 2>/dev/null | head -1)" ]; then
  bins=$(find .sonar-classes -mindepth 1 -maxdepth 1 -type d 2>/dev/null | tr '\n' ',')
  echo "java binaries: ${bins:-.sonar-classes}"
  sonar-scanner -Dsonar.java.binaries="${bins:-.sonar-classes}"
else
  if find . -path ./.git -prune -o -name '*.java' -print -quit 2>/dev/null | grep -q .; then
    echo "no compiled classes found - excluding **/*.java from analysis"
    sonar-scanner -Dsonar.exclusions="**/*.java"
  else
    sonar-scanner
  fi
fi
