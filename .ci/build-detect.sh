#!/usr/bin/env bash
# Lightweight auto-build/detection for heterogeneous personal repos.
# Detects the project type and runs cheap, safe checks. Never downloads
# arbitrary dependencies. Exits non-zero only on hard syntax errors.
set -uo pipefail

cd "$CI_PROJECT_DIR"
echo "=== build-detect ==="
declare -a detected=()
status=0

have() { command -v "$1" >/dev/null 2>&1; }

# Collect compiled Java classes into .sonar-classes/ so the sonar stage can
# pass them to the Java analyzer (target/ gets wiped by git checkout).
collect_sonar_classes() {
  local found=0
  rm -rf .sonar-classes
  while IFS= read -r d; do
    rel="${d#./}"
    mkdir -p ".sonar-classes/$(dirname "$rel")"
    cp -r "$d" ".sonar-classes/$rel" || true
    found=1
  done < <(find . -type d \( -path "*/target/classes" -o -path "*/build/classes" \) -not -path "./.sonar-classes/*" 2>/dev/null)
  if [ "$found" = 1 ]; then
    echo "collected sonar java classes into .sonar-classes/ ($(du -sh .sonar-classes 2>/dev/null | cut -f1))"
  else
    rmdir .sonar-classes 2>/dev/null || true
  fi
}

# --- detection ---
[[ -f pom.xml ]] && detected+=("java-maven")
[[ -f build.gradle || -f build.gradle.kts ]] && detected+=("java-gradle")
[[ -f go.mod ]] && detected+=("go")
[[ -f Cargo.toml ]] && detected+=("rust")
[[ -f package.json ]] && detected+=("node")
find . -path ./node_modules -prune -o -name '*.py' -print -quit | grep -q . && detected+=("python")
[[ -f Makefile ]] && detected+=("makefile")

if [[ ${#detected[@]} -eq 0 ]]; then
  echo "no recognized build system — nothing to build (docs/infra/notebook repo)"
  exit 0
fi

echo "detected: ${detected[*]}"

# --- python: syntax check ---
for t in "${detected[@]}"; do
  case "$t" in
    python)
      if have python3; then
        echo "--- python: py_compile (syntax) ---"
        if ! python3 -m compileall -q -f -x 'node_modules|\.git|\.venv|venv' . 2>/tmp/pyerr; then
          echo "PYTHON SYNTAX ERRORS:"; cat /tmp/pyerr; status=1
        else
          echo "python: OK"
        fi
      fi
      ;;
    node)
      if have node; then
        echo "--- node: --check on .js (excluding node_modules) ---"
        fail=0
        while IFS= read -r f; do
          if ! node --check "$f" 2>/tmp/jserr; then
            echo "SYNTAX ERROR in $f:"; cat /tmp/jserr; fail=1
          fi
        done < <(find . -path ./node_modules -prune -o -name '*.js' -print | head -200)
        [[ $fail -eq 0 ]] && echo "node: OK" || status=1
      fi
      ;;
    go)
      if have go; then
        echo "--- go: go build ./... ---"
        if ! go build ./... 2>/tmp/goerr; then echo "GO BUILD ERRORS:"; cat /tmp/goerr; status=1; else echo "go: OK"; fi
      else
        echo "go: toolchain not installed, skipping"
      fi
      ;;
    rust)
      if have cargo; then
        echo "--- rust: cargo check ---"
        if ! cargo check --quiet 2>/tmp/rserr; then echo "RUST CHECK ERRORS:"; cat /tmp/rserr; status=1; else echo "rust: OK"; fi
      else
        echo "rust: toolchain not installed, skipping"
      fi
      ;;
    java-maven|java-gradle)
      case "$t" in
        java-maven)
          if have mvn; then
            echo "--- java: mvn compile (soft, for sonar binaries) ---"
            if mvn -q -DskipTests compile 2>/tmp/mvnerr; then
              echo "java: compiled OK"
              collect_sonar_classes
            else
              echo "java: mvn compile failed (non-blocking):"
              tail -5 /tmp/mvnerr
            fi
          else
            echo "java: maven not installed, skipping"
          fi
          ;;
        java-gradle)
          if [ -x ./gradlew ]; then
            echo "--- java: ./gradlew compileJava (soft) ---"
            if ./gradlew -q compileJava 2>/tmp/gwerr; then
              echo "java: compiled OK"
              collect_sonar_classes
            else
              echo "java: gradle compile failed (non-blocking)"
              tail -5 /tmp/gwerr
            fi
          else
            echo "java: gradle wrapper not found, skipping"
          fi
          ;;
      esac
      ;;
    makefile)
      echo "makefile present: 'make' not run automatically (may have side effects); consider adding a dedicated stage"
      ;;
  esac
done

echo "=== build-detect done (status=$status) ==="
exit $status
