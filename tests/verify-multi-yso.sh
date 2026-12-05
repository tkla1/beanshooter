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
JAVAC_BIN="javac"
JAVAP_BIN="javap"

if [[ -n "${JAVA_HOME:-}" ]]; then
    JAVA_BIN="$JAVA_HOME/bin/java"
    JAVAC_BIN="$JAVA_HOME/bin/javac"
    JAVAP_BIN="$JAVA_HOME/bin/javap"
fi

# java -cp uses ; on Windows and : everywhere else.
case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*) CP_SEP=";" ;;
    *) CP_SEP=":" ;;
esac

# The JVM and javac are native programs: they cannot read MSYS paths such as /c/...
# This converts a path for them without touching file contents.
to_native()
{
    if command -v cygpath >/dev/null 2>&1; then
        cygpath -m "$1"
    else
        printf '%s' "$1"
    fi
}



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

# Runs beanshooter and records both its output and its exit status in OUT and RC.
# The status is deliberately not discarded: several cases assert that a run fails,
# and a nominal success case must not silently pass when the process crashed after
# printing a matching line.
run_bs()
{
    set +e
    OUT="$("$JAVA_BIN" "${FLAGS[@]}" -jar "$BS_JAR" "$@" 2>&1)"
    RC=$?
    set -e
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

assert_rc()
{
    local name="$1"
    local actual="$2"
    local expected="$3"

    if [[ "$actual" == "$expected" ]]; then
        echo "PASS: $name"
        PASS=$((PASS + 1))

    else
        echo "FAIL: $name"
        echo "  expected exit status: $expected"
        echo "  actual exit status:   $actual"
        FAIL=$((FAIL + 1))
    fi
}

count_occurrences()
{
    local haystack="$1"
    local needle="$2"

    printf '%s\n' "$haystack" | grep -cF -- "$needle" || true
}

assert_count()
{
    local name="$1"
    local haystack="$2"
    local needle="$3"
    local expected="$4"
    local actual

    actual="$(count_occurrences "$haystack" "$needle")"

    if [[ "$actual" == "$expected" ]]; then
        echo "PASS: $name"
        PASS=$((PASS + 1))

    else
        echo "FAIL: $name"
        echo "  expected $expected occurrence(s) of: $needle"
        echo "  actual: $actual"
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

run_bs yso --no-color --yso "$FROHOFF" --yso "$Y4ER"
assert_contains "inventory header" "$OUT" "Configured ysoserial libraries:"
assert_contains "inventory lists frohoff" "$OUT" "ysoserial-0.0.6"
assert_contains "inventory lists y4er" "$OUT" "y4er"
assert_contains "inventory has PAYLOAD column" "$OUT" "PAYLOAD"
assert_contains "inventory row for the common gadget" "$OUT" "CommonsCollections6"
assert_contains "inventory marks template style fork" "$OUT" "y4er*"
assert_contains "inventory prints the configured index" "$OUT" "[0]"
assert_rc "inventory run succeeds" "$RC" 0

# Comparing the whole normalised row means a table that fabricates extra columns or
# marks a payload absent on both sides cannot pass. Padding is intentional, so the
# comparison collapses runs of spaces before matching.
COMMON_ROW="$(printf '%s\n' "$OUT" | grep -F 'CommonsCollections6' | head -1)"
COMMON_ROW_TRIMMED="$(printf '%s' "$COMMON_ROW" | sed 's/^\[+\] *//;s/[[:space:]]*$//' | tr -s ' ')"
assert_equals "inventory attribution for a shared payload is exact" "$COMMON_ROW_TRIMMED" "CommonsCollections6 + +"

# A payload only the second library has must be marked absent on the first column.
CEYLON_ROW="$(printf '%s\n' "$OUT" | grep -F 'Ceylon' | head -1)"
CEYLON_ROW_TRIMMED="$(printf '%s' "$CEYLON_ROW" | sed 's/^\[+\] *//;s/[[:space:]]*$//' | tr -s ' ')"
assert_equals "inventory attributes a single-library payload to one column" "$CEYLON_ROW_TRIMMED" "Ceylon - +"

run_bs yso --no-color --yso "$FROHOFF"
assert_not_contains "inventory does not connect to a target" "$OUT" "Target"
assert_rc "single library inventory succeeds" "$RC" 0
assert_not_contains "single library has no id suffix marker" "$OUT" "CommonsCollections6  +"

echo "== 2. identifier de-duplication =="

run_bs yso --no-color --yso "$FROHOFF" --yso "$FROHOFF"
assert_not_contains "a repeated identical path is de-duplicated" "$OUT" "ysoserial-0.0.6-2"
assert_rc "repeated --yso succeeds" "$RC" 0

echo "== 3. single library output is unchanged =="

# Every serial case below targets 127.0.0.1:1, which is closed on purpose: the
# assertions are about generation, so the run must reach the delivery step and
# then fail with a connection error. Asserting exit status 1 therefore proves the
# case got past generation; a generation failure would print a different message
# and, more importantly, would not print the "done." line these cases assert.

run_bs serial 127.0.0.1 1 CommonsCollections6 id --no-color --yso "$FROHOFF"
assert_contains "single library success line is unchanged" "$OUT" "Creating ysoserial payload... done."
assert_not_contains "single library success line carries no id" "$OUT" "done. ("
assert_rc "single library run fails at delivery, not generation" "$RC" 1

# Byte-identical output cannot be proven by a substring, because a substring does not
# exclude extra text on the same line. The creation line is therefore compared as a
# whole, after stripping the logger prefix, which is the only byte that legitimately
# differs between the one-library path and a multi-library run.
CREATION_LINE="$(printf '%s\n' "$OUT" | grep -F 'Creating ysoserial payload' | head -1)"
CREATION_LINE_TRIMMED="$(printf '%s' "$CREATION_LINE" | sed 's/^\[+\][[:space:]]*//;s/[[:space:]]*$//')"
assert_equals "single library creation line is exactly the old line" "$CREATION_LINE_TRIMMED" "Creating ysoserial payload... done."

echo "== 4. fallback and preference =="

# Spring1 is not generatable by y4er, so the request must fall back to frohoff.
run_bs serial 127.0.0.1 1 Spring1 id --no-color --yso "$Y4ER" --yso "$FROHOFF"
assert_contains "fallback reaches the second library" "$OUT" "done. (ysoserial-0.0.6)"
assert_contains "fallback reports the failed attempt" "$OUT" "failed to generate the payload"
assert_rc "fallback run reaches delivery" "$RC" 1
assert_contains "fallback failure is the closed port" "$OUT" "Target refused the connection"
assert_count "fallback made exactly one failed attempt" "$OUT" "failed to generate the payload" 1
assert_count "fallback printed exactly one success line" "$OUT" "Creating ysoserial payload... done." 1

run_bs serial 127.0.0.1 1 Spring1 id --no-color --yso "$Y4ER" --yso "$FROHOFF" --yso-no-fallback
assert_contains "no-fallback turns the same case into a failure" "$OUT" "failed."
assert_contains "no-fallback reports the single attempt" "$OUT" "failed to generate"
assert_rc "no-fallback run fails" "$RC" 1
assert_count "no-fallback made exactly one attempt" "$OUT" "failed to generate" 1
assert_not_contains "no-fallback prints no success line" "$OUT" "Creating ysoserial payload... done."

# C3P02 exists only in the BishopFox fork.
run_bs serial 127.0.0.1 1 C3P02 'http://127.0.0.1:8000/:Exploit' --no-color --yso "$FROHOFF" --yso "$BF"
assert_contains "gadget only in the second library is found" "$OUT" "done. (bf)"
assert_rc "second-library lookup reaches delivery" "$RC" 1

run_bs serial 127.0.0.1 1 CommonsCollections6 id --no-color --yso "$FROHOFF" --yso "$Y4ER" --yso-prefer y4er
assert_contains "preference by identifier selects that library" "$OUT" "done. (y4er)"
assert_rc "identifier preference reaches delivery" "$RC" 1

run_bs serial 127.0.0.1 1 CommonsCollections6 id --no-color --yso "$FROHOFF" --yso "$Y4ER" --yso-prefer 1
assert_contains "preference by index selects the configured library" "$OUT" "done. (y4er)"
assert_rc "index preference reaches delivery" "$RC" 1

echo "== 5. command quoting demotion =="

run_bs serial 127.0.0.1 1 CommonsCollections3 'cmd /c "echo hi"' --no-color --yso "$Y4ER" --yso "$FROHOFF"
assert_contains "quoted command avoids the template style library" "$OUT" "done. (ysoserial-0.0.6)"
assert_rc "quoted command run reaches delivery" "$RC" 1

# Demotion is not fallback: the demoted library must be skipped, so no failed-attempt
# line for it may appear. Without this, a run that tried it, failed, and fell back
# would be indistinguishable from a run that never tried it.
assert_count "demotion attempts no failed candidate" "$OUT" "failed to generate the payload" 0
assert_count "demotion printed exactly one success line" "$OUT" "Creating ysoserial payload... done." 1

echo "== 6. incompatible library is skipped, not fatal =="

PIMPS="$ROOT/scratch/research-yso/pimps/target/ysoserial-modified.jar"

if [[ -f "$PIMPS" ]]; then
    run_bs serial 127.0.0.1 1 CommonsCollections6 id --no-color --yso "$PIMPS" --yso "$FROHOFF"
    assert_contains "incompatible library is reported" "$OUT" "Ignoring incompatible ysoserial library"
    assert_contains "incompatible library states the required API" "$OUT" 'requires ysoserial.payloads.ObjectPayload$Utils.makePayloadObject(String, String)'
    assert_contains "resolution continues with the next library" "$OUT" "done. (ysoserial-0.0.6)"
    assert_rc "incompatible library is skipped and delivery is attempted" "$RC" 1
    assert_count "incompatible library warns exactly once" "$OUT" "Ignoring incompatible ysoserial library" 1
    assert_count "incompatible library is not retried as a candidate" "$OUT" "failed to generate the payload" 0
else
    echo "SKIP: pimps fixture not built at $PIMPS"
fi

echo "== 7. empty and unknown values =="

run_bs yso --no-color --yso ""
assert_contains "empty --yso is a usage error" "$OUT" "option was specified without a path"
assert_rc "empty --yso fails" "$RC" 1

run_bs serial 127.0.0.1 1 NotAGadget id --no-color --yso "$FROHOFF"
assert_contains "unknown gadget names the gadget" "$OUT" "provides the gadget NotAGadget"
assert_contains "unknown gadget points at the inventory action" "$OUT" "yso action"
assert_rc "unknown gadget fails" "$RC" 1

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
run_bs yso --no-color --config "$CONFIG"
assert_contains "config file supplies a single library" "$OUT" "ysoserial-0.0.6"
assert_contains "config file library is compatible" "$OUT" "PAYLOAD"
assert_rc "config file inventory succeeds" "$RC" 0

printf 'yso=%s,%s\n' "$FROHOFF_NATIVE" "$Y4ER_NATIVE" > "$CONFIG"
run_bs yso --no-color --config "$CONFIG"
assert_contains "config file accepts a comma separated list" "$OUT" "ysoserial-0.0.6"
assert_contains "config file list includes the second library" "$OUT" "y4er ("
assert_rc "config file list inventory succeeds" "$RC" 0

run_bs serial 127.0.0.1 1 CommonsCollections8 id --no-color --config "$CONFIG"
assert_contains "config list resolves a gadget only the second library has" "$OUT" "done. (y4er)"
assert_rc "config list run reaches delivery" "$RC" 1

echo "== 9. generate never lets a Throwable escape =="

# Every jar here is built by the harness itself from source stubs, each attacking a
# different foreign-code path: the static initialiser, the reflective call, the message
# accessor, the cause accessor, and the loader cleanup. Either way generate() and
# inspection must RETURN a failure, never throw, because the resolver cannot make a safe
# decision about a candidate whose failure it cannot observe.
BOUNDARY_SRC="$ROOT/tests/fixtures"
BOUNDARY_OUT="$BOUNDARY_SRC/out"

if [[ -x "$BOUNDARY_SRC/mkfixtures.sh" ]]; then
    bash "$BOUNDARY_SRC/mkfixtures.sh" >/dev/null 2>&1

    # --release 8 keeps the probes runnable on every JDK the harness supports, and
    # hides the "source value 8 is obsolete" warning that JDK 21 emits.
    BS_JAR_NATIVE="$(to_native "$BS_JAR")"
    BOUNDARY_NATIVE="$(to_native "$BOUNDARY_SRC")"
    BOUNDARY_CP="$BS_JAR_NATIVE$CP_SEP$BOUNDARY_NATIVE"

    # --release exists only on JDK 9+; JDK 8 uses the older -source/-target pair.
    if "$JAVAC_BIN" --release 8 -version >/dev/null 2>&1; then
        RELEASE_FLAGS=(--release 8)
    else
        RELEASE_FLAGS=(-source 8 -target 8)
    fi

    "$JAVAC_BIN" "${RELEASE_FLAGS[@]}" -nowarn -cp "$BS_JAR_NATIVE" -d "$BOUNDARY_NATIVE" \
        "$BOUNDARY_NATIVE/BoundaryTest.java" "$BOUNDARY_NATIVE/PermissionTest.java" >/dev/null 2>&1

    for fixture in error-on-init error-on-invoke hostile-message diagnostic-cause; do
        OUT="$("$JAVA_BIN" -cp "$BOUNDARY_CP" BoundaryTest "$(to_native "$BOUNDARY_OUT/$fixture.jar")" 2>&1)"
        assert_contains "$fixture returns instead of escaping" "$OUT" "RETURNED: success=false"
        assert_not_contains "$fixture does not escape" "$OUT" "ESCAPED"
    done

    # A throwable whose getMessage() itself throws must still be describable.
    OUT="$("$JAVA_BIN" -cp "$BOUNDARY_CP" BoundaryTest "$(to_native "$BOUNDARY_OUT/hostile-message.jar")" 2>&1)"
    assert_contains "hostile getMessage is replaced by a placeholder" "$OUT" "message unavailable"

    # A throwable whose getCause() itself throws must still be classifiable.
    OUT="$("$JAVA_BIN" -cp "$BOUNDARY_CP" BoundaryTest "$(to_native "$BOUNDARY_OUT/diagnostic-cause.jar")" 2>&1)"
    assert_contains "diagnostic getCause is not consulted unguarded" "$OUT" "Diagnostic"

    # Inspection runs before generation, so a loader that refuses to close must not
    # abort the CLI while it reports an incompatibility.
    OUT="$("$JAVA_BIN" -cp "$BOUNDARY_CP" PermissionTest "$(to_native "$BOUNDARY_OUT/failing.jar")" 2>&1)"
    assert_contains "inspection survives a loader that refuses to close" "$OUT" "INSPECTED:"
    assert_not_contains "loader close denial does not escape inspection" "$OUT" "ESCAPED"

else
    echo "SKIP: boundary fixture builder not present at $BOUNDARY_SRC/mkfixtures.sh"
fi

echo "== 10. inventory attribution matches the resolver =="

# The payload index can be narrower than the jar. The resolver treats the jar entry as
# authoritative, so the inventory cell must too; otherwise it prints "-" for a payload
# the tool can generate. Both fixture jars exist to make that disagreement visible.
if [[ -f "$BOUNDARY_OUT/sparse.jar" ]]; then
    run_bs yso --no-color --yso "$FROHOFF" --yso "$BOUNDARY_OUT/sparse.jar"

    # The sparse jar indexes only "Listed" but physically contains CommonsCollections6.
    # Its row must carry two columns, and the sparse column must be "+", not "-".
    SPARSE_ROW="$(printf '%s\n' "$OUT" | grep -F 'CommonsCollections6' | head -1)"
    SPARSE_ROW_TRIMMED="$(printf '%s' "$SPARSE_ROW" | sed 's/^\[+\] *//;s/[[:space:]]*$//' | tr -s ' ')"
    assert_equals "sparse index does not hide a physically present payload" "$SPARSE_ROW_TRIMMED" "CommonsCollections6 + +"

    run_bs yso --no-color --yso "$FROHOFF" --yso "$BOUNDARY_OUT/lazy.jar"
    LAZY_ROW="$(printf '%s\n' "$OUT" | grep -F 'CommonsCollections6' | head -1)"
    LAZY_ROW_TRIMMED="$(printf '%s' "$LAZY_ROW" | sed 's/^\[+\] *//;s/[[:space:]]*$//' | tr -s ' ')"
    assert_equals "a library with an unusable index is marked unknown" "$LAZY_ROW_TRIMMED" "CommonsCollections6 + ?"
    assert_contains "an unusable index is explained" "$OUT" "still used for payload creation"

    # A single-library inventory must have exactly one library column, and its common
    # gadget must be marked present. Comparing the whole row as a literal means a table
    # that wrongly lists two jars cannot pass.
    run_bs yso --no-color --yso "$FROHOFF"
    SINGLE_ROW="$(printf '%s\n' "$OUT" | grep -F 'CommonsCollections6' | head -1)"
    SINGLE_ROW_TRIMMED="$(printf '%s' "$SINGLE_ROW" | sed 's/^\[+\] *//;s/[[:space:]]*$//' | tr -s ' ')"
    assert_equals "single library row has one present column" "$SINGLE_ROW_TRIMMED" "CommonsCollections6 +"

else
    echo "SKIP: attribution fixtures not built"
fi

echo "== 11. Java 8 class floor =="

# javap ships with every JDK, so this works in the Temurin 8 image where python does not.
# Assert the classes this change introduces, which is the part that can regress.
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
