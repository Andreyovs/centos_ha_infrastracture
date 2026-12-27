#!/usr/bin/env bash
# SonarQube analysis. For Java projects uses compiled classes collected by the
# build stage into .sonar-classes/ (survives git checkout, unlike target/).
# If no compiled classes are available, excludes .java from analysis instead
# of failing.
set -uo pipefail
cd "$CI_PROJECT_DIR"

if [ -f pom.xml ] || [ -f build.gradle ] || [ -f build.gradle.kts ]; then
  if [ -d .sonar-classes ]; then
    bins=$(find .sonar-classes -mindepth 1 -maxdepth 1 -type d 2>/dev/null | tr '\n' ',')
    echo "java binaries: ${bins:-.sonar-classes}"
    sonar-scanner -Dsonar.java.binaries="${bins:-.sonar-classes}"
  else
    echo "no compiled classes found - excluding **/*.java from analysis"
    sonar-scanner -Dsonar.exclusions="**/*.java"
  fi
else
  sonar-scanner
fi
