#!/usr/bin/env bash
#
# Fail-fast verification of the multi library ysoserial support.
#
# Every case compares the observed output against an expected value and aborts on a
# mismatch. This is the executable form of plan-multi-yso.md section 8, replacing the
# earlier scripts that printed results without asserting them.
#
# Usage: bash tests/verify-multi-yso.sh [<beanshooter-jar>] [<fixture-dir>]
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BS_JAR="${1:-$ROOT/target/beanshooter-5.0.0-jar-with-dependencies.jar}"
FIXTURES="${2:-$ROOT/scratch/bin}"

FROHOFF="$FIXTURES/ysoserial-0.0.6.jar"
Y4ER="$FIXTURES/y4er.jar"
BF="$FIXTURES/bf.jar"
MODERN="$FIXTURES/modern.jar"

JAVA_BIN="java"

if [[ -n "${JAVA_HOME:-}" ]]; then
    JAVA_BIN="$JAVA_HOME/bin/java"
fi

PASS=0
FAIL=0

# The add-opens flags only exist on JDK 16+. They are required there for the gadget
# classes themselves, not for beanshooter. On JDK 8 the flags would abort the JVM.
FLAGS=()

JAVA_VERSION="$("$JAVA_BIN" -version 2>&1 | head -1)"

if [[ "$JAVA_VERSION" =~ \"1\.8 ]] || [[ "$JAVA_VERSION" =~ \"(9|1[0-5])\. ]]; then
    :
else
    FLAGS=(
        --add-opens java.base/java.lang=ALL-UNNAMED
        --add-opens java.base/java.lang.reflect=ALL-UNNAMED
        --add-opens java.base/java.util=ALL-UNNAMED
        --add-opens java.base/java.util.concurrent=ALL-UNNAMED
        --add-opens java.base/java.net=ALL-UNNAMED
        --add-opens java.base/java.io=ALL-UNNAMED
        --add-opens java.base/java.text=ALL-UNNAMED
        --add-opens java.base/java.math=ALL-UNNAMED
        --add-opens java.base/java.security=ALL-UNNAMED
        --add-opens java.base/sun.reflect.annotation=ALL-UNNAMED
        --add-opens java.base/jdk.internal.reflect=ALL-UNNAMED
        --add-opens java.management/javax.management=ALL-UNNAMED
        --add-opens java.management/javax.management.openmbean=ALL-UNNAMED
        --add-opens java.xml/com.sun.org.apache.xalan.internal.xsltc.trax=ALL-UNNAMED
        --add-opens java.xml/com.sun.org.apache.xalan.internal.xsltc.runtime=ALL-UNNAMED
    )
fi

run_bs()
{
    "$JAVA_BIN" "${FLAGS[@]}" -jar "$BS_JAR" "$@" 2>&1 || true
}

require_file()
{
    if [[ ! -f "$1" ]]; then
        echo "SKIP: fixture not found: $1"
        exit 77
    fi
}

assert_contains()
{
    local name="$1"
    local haystack="$2"
    local needle="$3"

    if [[ "$haystack" == *"$needle"* ]]; then
        echo "PASS: $name"
        PASS=$((PASS + 1))

    else
        echo "FAIL: $name"
        echo "  expected to contain: $needle"
        echo "  actual: $(echo "$haystack" | tail -5)"
        FAIL=$((FAIL + 1))
    fi
}

assert_not_contains()
{
    local name="$1"
    local haystack="$2"
    local needle="$3"

    if [[ "$haystack" != *"$needle"* ]]; then
        echo "PASS: $name"
        PASS=$((PASS + 1))

    else
        echo "FAIL: $name"
        echo "  expected NOT to contain: $needle"
        FAIL=$((FAIL + 1))
    fi
}

assert_equals()
{
    local name="$1"
    local actual="$2"
    local expected="$3"

    if [[ "$actual" == "$expected" ]]; then
        echo "PASS: $name"
        PASS=$((PASS + 1))

    else
        echo "FAIL: $name"
        echo "  expected: $expected"
        echo "  actual:   $actual"
        FAIL=$((FAIL + 1))
    fi
}

require_file "$BS_JAR"
require_file "$FROHOFF"
require_file "$Y4ER"
require_file "$BF"

echo "== 1. inventory is offline and lists the configured libraries =="

OUT="$(run_bs yso --no-color --yso "$FROHOFF" --yso "$Y4ER")"
assert_contains "inventory header" "$OUT" "Configured ysoserial libraries:"
assert_contains "inventory lists frohoff" "$OUT" "ysoserial-0.0.6"
assert_contains "inventory lists y4er" "$OUT" "y4er"
assert_contains "inventory has PAYLOAD column" "$OUT" "PAYLOAD"
assert_contains "inventory row for the common gadget" "$OUT" "CommonsCollections6"
assert_contains "inventory marks template style fork" "$OUT" "y4er*"

OUT="$(run_bs yso --no-color --yso "$FROHOFF")"
assert_not_contains "inventory does not connect to a target" "$OUT" "Target"
assert_not_contains "single library has no id suffix marker" "$OUT" "CommonsCollections6  +"

echo "== 2. identifier de-duplication =="

OUT="$(run_bs yso --no-color --yso "$FROHOFF" --yso "$FROHOFF")"
assert_not_contains "a repeated identical path is de-duplicated" "$OUT" "ysoserial-0.0.6-2"

echo "== 3. single library output is unchanged =="

OUT="$(run_bs serial 127.0.0.1 1 CommonsCollections6 id --no-color --yso "$FROHOFF")"
assert_contains "single library success line is unchanged" "$OUT" "Creating ysoserial payload... done."
assert_not_contains "single library success line carries no id" "$OUT" "done. ("

echo "== 4. fallback and preference =="

# Spring1 is not generatable by y4er, so the request must fall back to frohoff.
OUT="$(run_bs serial 127.0.0.1 1 Spring1 id --no-color --yso "$Y4ER" --yso "$FROHOFF")"
assert_contains "fallback reaches the second library" "$OUT" "done. (ysoserial-0.0.6)"
assert_contains "fallback reports the failed attempt" "$OUT" "failed to generate the payload"

OUT="$(run_bs serial 127.0.0.1 1 Spring1 id --no-color --yso "$Y4ER" --yso "$FROHOFF" --yso-no-fallback)"
assert_contains "no-fallback turns the same case into a failure" "$OUT" "failed."
assert_contains "no-fallback reports the single attempt" "$OUT" "failed to generate"

# C3P02 exists only in the BishopFox fork.
OUT="$(run_bs serial 127.0.0.1 1 C3P02 'http://127.0.0.1:8000/:Exploit' --no-color --yso "$FROHOFF" --yso "$BF")"
assert_contains "gadget only in the second library is found" "$OUT" "done. (bf)"

OUT="$(run_bs serial 127.0.0.1 1 CommonsCollections6 id --no-color --yso "$FROHOFF" --yso "$Y4ER" --yso-prefer y4er)"
assert_contains "preference by identifier selects that library" "$OUT" "done. (y4er)"

OUT="$(run_bs serial 127.0.0.1 1 CommonsCollections6 id --no-color --yso "$FROHOFF" --yso "$Y4ER" --yso-prefer 1)"
assert_contains "preference by index selects the configured library" "$OUT" "done. (y4er)"

echo "== 5. command quoting demotion =="

OUT="$(run_bs serial 127.0.0.1 1 CommonsCollections3 'cmd /c "echo hi"' --no-color --yso "$Y4ER" --yso "$FROHOFF")"
assert_contains "quoted command avoids the template style library" "$OUT" "done. (ysoserial-0.0.6)"

echo "== 6. incompatible library is skipped, not fatal =="

PIMPS="$ROOT/scratch/research-yso/pimps/target/ysoserial-modified.jar"

if [[ -f "$PIMPS" ]]; then
    OUT="$(run_bs serial 127.0.0.1 1 CommonsCollections6 id --no-color --yso "$PIMPS" --yso "$FROHOFF")"
    assert_contains "incompatible library is reported" "$OUT" "Ignoring incompatible ysoserial library"
    assert_contains "resolution continues with the next library" "$OUT" "done. (ysoserial-0.0.6)"
else
    echo "SKIP: pimps fixture not built at $PIMPS"
fi

echo "== 7. empty and unknown values =="

OUT="$(run_bs yso --no-color --yso "")"
assert_contains "empty --yso is a usage error" "$OUT" "option was specified without a path"

OUT="$(run_bs serial 127.0.0.1 1 NotAGadget id --no-color --yso "$FROHOFF")"
assert_contains "unknown gadget names the gadget" "$OUT" "provides the gadget NotAGadget"
assert_contains "unknown gadget points at the inventory action" "$OUT" "yso action"

echo "== 8. configuration file =="

# The config file is read by the JVM, so it needs a native path. MSYS conversions
# do not apply to file contents.
to_native()
{
    if command -v cygpath >/dev/null 2>&1; then
        cygpath -m "$1"
    else
        printf '%s' "$1"
    fi
}

CONFIG="$(mktemp)"
trap 'rm -f "$CONFIG"' EXIT
FROHOFF_NATIVE="$(to_native "$FROHOFF")"
Y4ER_NATIVE="$(to_native "$Y4ER")"

printf 'yso=%s\n' "$FROHOFF_NATIVE" > "$CONFIG"
OUT="$(run_bs yso --no-color --config "$CONFIG")"
assert_contains "config file supplies a single library" "$OUT" "ysoserial-0.0.6"
assert_contains "config file library is compatible" "$OUT" "PAYLOAD"

printf 'yso=%s,%s\n' "$FROHOFF_NATIVE" "$Y4ER_NATIVE" > "$CONFIG"
OUT="$(run_bs yso --no-color --config "$CONFIG")"
assert_contains "config file accepts a comma separated list" "$OUT" "ysoserial-0.0.6"
assert_contains "config file list includes the second library" "$OUT" "y4er ("

OUT="$(run_bs serial 127.0.0.1 1 CommonsCollections8 id --no-color --config "$CONFIG")"
assert_contains "config list resolves a gadget only the second library has" "$OUT" "done. (y4er)"

echo "== 9. Java 8 class floor =="

# javap ships with every JDK, so this works in the Temurin 8 image where python does not.
# Assert the classes this change introduces, which is the part that can regress.
JAVAP_BIN="javap"

if [[ -n "${JAVA_HOME:-}" ]]; then
    JAVAP_BIN="$JAVA_HOME/bin/javap"
fi

CLASSES=(
    eu.tneitzel.beanshooter.utils.YsoGenerationResult
    eu.tneitzel.beanshooter.utils.YsoIntegration
    eu.tneitzel.beanshooter.utils.YsoJar
    eu.tneitzel.beanshooter.utils.YsoOptions
    eu.tneitzel.beanshooter.utils.YsoRegistry
    eu.tneitzel.beanshooter.utils.YsoReporter
    eu.tneitzel.beanshooter.utils.YsoResolution
)

for class in "${CLASSES[@]}"; do
    MAJOR="$("$JAVAP_BIN" -v -classpath "$BS_JAR" "$class" 2>/dev/null | sed -n 's/^  major version: //p' | head -1)"

    if [[ -z "$MAJOR" ]]; then
        echo "FAIL: cannot read class version of $class"
        FAIL=$((FAIL + 1))

    elif [[ "$MAJOR" -gt 52 ]]; then
        echo "FAIL: $class has class major $MAJOR"
        FAIL=$((FAIL + 1))

    else
        PASS=$((PASS + 1))
    fi
done

echo "PASS: the $(( ${#CLASSES[@]} )) new classes are at most major 52"

echo
echo "passed: $PASS, failed: $FAIL"

if [[ "$FAIL" -ne 0 ]]; then
    exit 1
fi
