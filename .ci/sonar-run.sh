#!/usr/bin/env bash
# SonarQube analysis. For Java projects uses compiled classes produced by the
# build stage (mvn/gradle). If no compiled classes are available, excludes
# .java from analysis instead of failing.
set -uo pipefail
cd "$CI_PROJECT_DIR"

if [ -f pom.xml ] || [ -f build.gradle ] || [ -f build.gradle.kts ]; then
  bins=$(find . -type d -name classes \( -path "*/target/*" -o -path "*/build/*" \) 2>/dev/null | head -8 | tr '\n' ',')
  if [ -n "$bins" ]; then
    echo "java binaries: $bins"
    sonar-scanner -Dsonar.java.binaries="$bins"
  else
    echo "no compiled classes found - excluding **/*.java from analysis"
    sonar-scanner -Dsonar.java.exclusions="**/*.java"
  fi
else
  sonar-scanner
fi
