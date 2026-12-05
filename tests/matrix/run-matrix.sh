#!/usr/bin/env bash
# Coverage matrix driver.
#
# Runs one beanshooter `serial` invocation per (gadget, target JDK, library set,
# TemplatesImpl gate) cell against a purpose-built target server, classifies the
# outcome into one of five states, and either RECORDS the result or ASSERTS it.
#
#   bash tests/matrix/run-matrix.sh --record          # first run: writes expected.tsv
#   bash tests/matrix/run-matrix.sh --verify          # later runs: fails on any diff
#   bash tests/matrix/run-matrix.sh --record --fast   # 12-cell subset, for a quick loop
#
# Why a separate server instead of the published jmx-example-server image: that
# image is a single JDK 11 with one library set and hardcoded ports 9010/1090/4444,
# so it cannot express a matrix at all. See scratch/plan-test-framework.md.
#
# The five outcomes are NOT interchangeable:
#   EXEC          the payload's command created a marker file
#   READ_NO_EXEC  the canary arrived but no marker: the chain did not fire silently
#   READ_REJECTED the target read the payload and refused it on purpose, e.g. the
#                 TemplatesImpl guard; the chain never had a chance to run
#   GEN_FAIL      beanshooter could not generate the payload
#   DELIVER_FAIL  connection or protocol error; the payload never reached a target
#
# READ_NO_EXEC is the state the old suite reported as success (findings F9/F14).
# READ_REJECTED matters because it is the ONLY outcome that shows a modern JDK doing
# what it intends: it proves delivery worked and the mitigation is present. Recording
# it as DELIVER_FAIL would blame the tool for a correctly defended target.
#
# Generation is pinned to JDK 8 in its own container (finding F16: no gadget needs
# a modern generator, and a modern generator only loses gadgets). Payload bytes are
# never read back into the driver (finding F2: reading a payload executes it).

set -uo pipefail

MATRIX_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$MATRIX_DIR/../.." && pwd)"
BS_JAR="${BS_JAR:-$ROOT/target/beanshooter-5.0.0-jar-with-dependencies.jar}"
SERVER_JAR="$MATRIX_DIR/server/target/matrix-server-1.0.0-jar-with-dependencies.jar"
EXPECTED="$MATRIX_DIR/expected.tsv"
WORK="${WORK:-$ROOT/scratch/mtx-run}"
LIBS_SRC="${MATRIX_LIBS:-$ROOT/scratch/research-envs/libs}"
YSO_DIR="${MATRIX_YSO:-$ROOT/scratch/bin}"

MODE=""
FAST=0
for arg in "$@"; do
    case "$arg" in
        --record) MODE=record ;;
        --verify) MODE=verify ;;
        --fast)   FAST=1 ;;
        *) echo "unknown argument: $arg" >&2; exit 2 ;;
    esac
done

if [[ -z "$MODE" ]]; then
    echo "usage: $0 --record|--verify [--fast]" >&2
    exit 2
fi

# Fixture checks exit 77 (the harness convention) rather than failing: a missing
# gadget jar must never look like a coverage regression.
[[ -f "$BS_JAR" ]] || { echo "missing beanshooter jar: $BS_JAR" >&2; exit 77; }
[[ -f "$SERVER_JAR" ]] || { echo "missing matrix server jar: $SERVER_JAR (mvn package in tests/matrix/server)" >&2; exit 77; }
[[ -d "$LIBS_SRC" ]] || { echo "missing fixture libraries: $LIBS_SRC" >&2; exit 77; }

# The three libraries ship as differently named files; the ids beanshooter derives
# from them ("ysoserial-0.0.6", "y4er", "bf") are what the output names, so the
# driver never depends on a file name being pretty.
YSO_FROHOFF="ysoserial-0.0.6.jar"
YSO_Y4ER="y4er.jar"
YSO_BF="bf.jar"

for yso in "$YSO_FROHOFF" "$YSO_Y4ER" "$YSO_BF"; do
    [[ -f "$YSO_DIR/$yso" ]] || { echo "missing ysoserial fixture: $YSO_DIR/$yso" >&2; exit 77; }
done

DOCKER="${DOCKER:-docker}"
GENERATOR_IMAGE="${GENERATOR_IMAGE:-eclipse-temurin:8-jdk}"
NET="beanshooter-matrix-$$"
BASE_PORT=9300

mkdir -p "$WORK/markers" "$WORK/libs"
rm -f "$WORK"/markers/* "$WORK"/server-*.log "$WORK"/client-*.log 2>/dev/null

cleanup()
{
    "$DOCKER" rm -f "matrix-srv-$$" >/dev/null 2>&1
    "$DOCKER" network rm "$NET" >/dev/null 2>&1
    rm -rf "$WORK/libs"
}
trap cleanup EXIT

"$DOCKER" network create "$NET" >/dev/null || { echo "cannot create docker network" >&2; exit 1; }

native() { cygpath -m "$1"; }

# --- library sets ---------------------------------------------------------
#
# Chosen by mechanism, not convenience (plan section 3). Each set is the minimum
# that lets the chains in that row resolve. A chain cannot fire when its library is
# absent, and that absence has to be a recorded reason, not a mystery.

libs_for_set()
{
    case "$1" in
        none)   echo "" ;;
        cc3)    echo "commons-collections-3.1.jar" ;;
        cc4)    echo "commons-collections4-4.0.jar" ;;
        bu)     echo "commons-beanutils-1.9.2.jar commons-collections-3.1.jar commons-logging-1.2.jar" ;;
        groovy) echo "groovy-2.3.9.jar commons-collections-3.1.jar" ;;
        mixed)  echo "commons-collections-3.1.jar commons-collections4-4.0.jar commons-beanutils-1.9.2.jar commons-logging-1.2.jar spring-core-4.1.4.RELEASE.jar spring-beans-4.1.4.RELEASE.jar spring-aop-4.1.4.RELEASE.jar aopalliance-1.0.jar" ;;
        *)      echo "" ;;
    esac
}

# --- cells ----------------------------------------------------------------
#
# gadget|jdk|libs|gate
#
# Every row is tied to a measured mechanism, so a later reader can tell a
# deliberate expectation from a stale one. The reason column in expected.tsv
# carries the explanation.

# A gadget's argument is part of the gadget's contract, not a free-form shell
# command. URLDNS takes a URL, JRMPClient a host:port, JRMPListener a listen port.
# Passing "touch /markers/x" to all of them would report a generation failure that
# says nothing about the target, so each gadget gets the argument its own code
# expects and only the exec-capable ones get the marker command.
cell_argument()
{
    local gadget="$1" host="$2" port="$3" marker="$4"

    case "$gadget" in
        URLDNS)
            printf 'http://%s/' "$host"
            ;;
        JRMPClient)
            printf '%s:1099' "$host"
            ;;
        JRMPListener)
            printf '1099'
            ;;
        *)
            printf 'touch /markers/%s' "$marker"
            ;;
    esac
}

cells()
{
    cat <<'CELLS'
CommonsCollections6|8|cc3|default
CommonsCollections6|11|cc3|default
CommonsCollections6|17|cc3|default
CommonsCollections6|21|cc3|default
CommonsCollections6|25|cc3|default
CommonsCollections5|8|cc3|default
CommonsCollections5|11|cc3|default
CommonsCollections5|17|cc3|default
CommonsCollections5|21|cc3|default
CommonsCollections7|8|cc3|default
CommonsCollections7|17|cc3|default
CommonsCollections2|8|cc4|open
CommonsCollections2|17|cc4|open
CommonsCollections8|8|cc4|open
CommonsCollections12|8|cc3|default
CommonsCollections12|17|cc3|default
CommonsBeanutils1|8|bu|open
CommonsBeanutils1|17|bu|open
CommonsBeanutils1|17|bu|default
Groovy1|8|groovy|default
Groovy1|17|groovy|default
Spring1|8|mixed|default
Spring1|17|mixed|default
URLDNS|8|none|default
URLDNS|17|none|default
CELLS
}

# --- one cell -------------------------------------------------------------

# Prints "<outcome>\t<reason>" for a cell.
run_cell()
{
    local gadget="$1" jdk="$2" set="$3" gate="$4"
    local index="$5"
    local port=$((BASE_PORT + index))
    local container="matrix-srv-$$"
    local marker_name="marker-$index-$gadget"
    local marker_path="$WORK/markers/$marker_name"
    # A marker left over from an earlier run would be read as EXEC without this run
    # having executed anything, so each cell starts from a known-absent marker.
    rm -f "$marker_path"
    local server_log="$WORK/server-$index.log"
    local client_log="$WORK/client-$index.log"

    rm -rf "$WORK/libs"
    mkdir -p "$WORK/libs"
    local lib
    for lib in $(libs_for_set "$set"); do
        if [[ ! -f "$LIBS_SRC/$lib" ]]; then
            printf 'DELIVER_FAIL\tfixture jar missing: %s\n' "$lib"
            return
        fi
        cp "$LIBS_SRC/$lib" "$WORK/libs/"
    done

    # TemplatesImpl is default-deny since the Oct 2026 CPU (F13), so the flag has
    # to be stated explicitly. On 17+ the XSLTC packages also need opening or the
    # TemplatesImpl chain cannot compile its bytecode.
    local gate_args=()
    if [[ "$gate" == "open" ]]; then
        gate_args+=("-Djdk.xml.enableTemplatesImplDeserialization=true")
        if [[ "$jdk" -ge 17 ]]; then
            gate_args+=(
                "--add-opens" "java.xml/com.sun.org.apache.xalan.internal.xsltc.trax=ALL-UNNAMED"
                "--add-opens" "java.xml/com.sun.org.apache.xalan.internal.xsltc.runtime=ALL-UNNAMED"
            )
        fi
    else
        gate_args+=("-Djdk.xml.enableTemplatesImplDeserialization=false")
    fi

    "$DOCKER" rm -f "$container" >/dev/null 2>&1
    if ! MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*' "$DOCKER" run -d --rm \
            --name "$container" \
            --network "$NET" \
            -v "$(native "$SERVER_JAR"):/opt/server.jar:ro" \
            -v "$(native "$WORK/libs"):/opt/libs:ro" \
            -v "$(native "$WORK/markers"):/markers" \
            "eclipse-temurin:${jdk}-jdk" \
            /opt/java/openjdk/bin/java "${gate_args[@]}" \
                -Dmatrix.port="$port" -Dmatrix.jmxmp=0 -Dmatrix.raw=0 \
                -Dmatrix.host="$container" \
                -Dmatrix.libs=/opt/libs -Dmatrix.marker=/markers -Dmatrix.tag=matrix \
                -jar /opt/server.jar > /dev/null 2>&1; then
        printf 'DELIVER_FAIL\tserver container failed to start\n'
        return
    fi

    # `docker run -d` prints the container id, not the process output, so the log
    # has to be pulled from the daemon. Reading the id as if it were the log is
    # exactly the mistake that made every cell look like a startup timeout.
    local waited=0
    while (( waited < 60 )); do
        "$DOCKER" logs "$container" > "$server_log" 2>&1
        if grep -q 'READY-ALL' "$server_log" 2>/dev/null; then
            break
        fi
        sleep 0.5
        waited=$((waited + 1))
    done

    if ! grep -q 'READY-ALL' "$server_log" 2>/dev/null; then
        printf 'DELIVER_FAIL\tserver did not become ready within 30s: %s\n' \
            "$(grep -m1 -E 'Exception|Error|READY' "$server_log" 2>/dev/null | cut -c1-140)"
        return
    fi

    local command
    command="$(cell_argument "$gadget" "$container" "$port" "$marker_name")"

    MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*' timeout 120 "$DOCKER" run --rm \
        --network "$NET" \
        -v "$(native "$BS_JAR"):/opt/beanshooter.jar:ro" \
        -v "$(native "$YSO_DIR"):/opt/yso:ro" \
        "$GENERATOR_IMAGE" \
        /opt/java/openjdk/bin/java -jar /opt/beanshooter.jar serial \
            "$container" "$port" "$gadget" "$command" \
            --no-color \
            --yso "/opt/yso/$YSO_FROHOFF" \
            --yso "/opt/yso/$YSO_Y4ER" \
            --yso "/opt/yso/$YSO_BF" \
        > "$client_log" 2>&1
    local rc=$?

    local exec_state=no
    [[ -f "$marker_path" ]] && exec_state=yes

    # Classification order matters: generation failure is checked before delivery,
    # because a generation failure also produces a non-zero exit status.
    if grep -q 'Creating ysoserial payload... failed\.' "$client_log" 2>/dev/null; then
        printf 'GEN_FAIL\t%s\n' "$(grep -m1 -F 'failed to generate the payload' "$client_log" | sed 's/^\[+\][[:space:]]*//' | cut -c1-160)"
        return
    fi
    if grep -q 'failed after it may have modified state' "$client_log" 2>/dev/null; then
        printf 'GEN_FAIL\t%s\n' "$(grep -m1 -F 'failed after it may have modified state' "$client_log" | sed 's/^\[+\][[:space:]]*//' | cut -c1-160)"
        return
    fi

    if grep -q 'Deserialization attack was probably successful' "$client_log" 2>/dev/null; then
        if [[ "$exec_state" == "yes" ]]; then
            printf 'EXEC\tpayload command created the marker file\n'
        elif grep -q 'Support for deserializing TemplatesImpl is disabled' "$client_log" 2>/dev/null; then
            printf 'READ_REJECTED\ttarget read the payload and refused TemplatesImpl (gate closed)\n'
        else
            printf 'READ_NO_EXEC\tcanary arrived, marker absent (chain did not fire)\n'
        fi
        return
    fi

    # The guard can also fire before the canary line is printed, because the target
    # throws while reading the first element. Treat an explicit guard message as
    # proof of delivery regardless of how far the stream got.
    if [[ "$exec_state" == "no" ]] && \
       grep -q 'Support for deserializing TemplatesImpl is disabled' "$client_log" 2>/dev/null; then
        printf 'READ_REJECTED\ttarget read the payload and refused TemplatesImpl (gate closed)\n'
        return
    fi

    # The target may read the whole stream and then fail to resolve a gadget class.
    # That is a delivery success with a classpath mismatch, not a transport failure,
    # and it is the honest label for groovy/js libraries missing on the target.
    # Checked AFTER the marker, because a created marker is direct proof that the
    # chain did run and must never be downgraded by a diagnostic line.
    if [[ "$exec_state" == "yes" ]]; then
        # The canary is the second element of the payload array, so a chain that
        # executes while the first element is read never reaches it. A created
        # marker with no canary line is therefore the normal EXEC case, not an
        # anomaly, and the reason says so instead of sounding like a warning.
        printf 'EXEC\tmarker created before the canary element was read\n'
        return
    fi

    if grep -q 'Caught ClassNotFoundException after the payload object was sent' "$client_log" 2>/dev/null; then
        printf 'READ_NO_EXEC\tpayload delivered, a gadget class is absent on the target\n'
        return
    fi

    printf 'DELIVER_FAIL\t%s\n' "$(grep -m1 -E 'ConnectException|Target refused|Exception' "$client_log" | sed 's/^\[[+-]\][[:space:]]*//' | cut -c1-160)"
}

# --- driver ---------------------------------------------------------------

printf 'mode=%s generator=%s cells=%s\n' "$MODE" "$GENERATOR_IMAGE" \
    "$( [[ "$FAST" -eq 1 ]] && echo fast || echo full )"

index=0
failures=0
rows=()

while IFS='|' read -r gadget jdk set gate; do
    [[ -z "$gadget" ]] && continue
    if [[ "$FAST" -eq 1 ]]; then
        case "$gadget" in
            CommonsCollections6|CommonsCollections5|CommonsBeanutils1) ;;
            *) continue ;;
        esac
    fi

    printf '  [%02d] %-22s jdk=%-2s libs=%-6s gate=%-7s ' "$index" "$gadget" "$jdk" "$set" "$gate"
    result="$(run_cell "$gadget" "$jdk" "$set" "$gate" "$index")"
    outcome="${result%%$'\t'*}"
    reason="${result#*$'\t'}"
    printf '%s\n' "$outcome"

    rows+=("$(printf '%s\t%s\t%s\t%s\t%s\t%s' "$gadget" "$jdk" "$set" "$gate" "$outcome" "$reason")")
    index=$((index + 1))
done < <(cells)

printf '\n'

if [[ "$MODE" == "record" ]]; then
    # A fast record covers a subset of the cells, so writing it over the full
    # table would silently delete every row the subset does not contain. That is
    # not hypothetical: a `--record --fast` run used to check the fast-cell count
    # truncated the committed 25-cell table to 12. A subset record is therefore
    # written to its own file and never to the committed table.
    if [[ "$FAST" -eq 1 ]]; then
        target="$MATRIX_DIR/expected-fast.tsv"
        {
            printf 'gadget\tjdk\tlibs\tgate\toutcome\treason\n'
            printf '%s\n' "${rows[@]}"
        } > "$target"
        printf 'recorded %d cells to %s\n' "${#rows[@]}" "$target"
        printf 'the full table %s is untouched; --verify always reads the full one\n' "$EXPECTED"
        exit 0
    fi

    {
        printf 'gadget\tjdk\tlibs\tgate\toutcome\treason\n'
        printf '%s\n' "${rows[@]}"
    } > "$EXPECTED"
    printf 'recorded %d cells to %s\n' "${#rows[@]}" "$EXPECTED"
    exit 0
fi

# verify
if [[ ! -f "$EXPECTED" ]]; then
    echo "no expected.tsv: run with --record first and review the reason column" >&2
    exit 1
fi

passed=0
while IFS=$'\t' read -r gadget jdk set gate expected_outcome expected_reason; do
    [[ "$gadget" == "gadget" || -z "$gadget" ]] && continue
    actual=""
    for row in "${rows[@]}"; do
        IFS=$'\t' read -r g j s t o r <<< "$row"
        if [[ "$g" == "$gadget" && "$j" == "$jdk" && "$s" == "$set" && "$t" == "$gate" ]]; then
            actual="$o"
            break
        fi
    done
    if [[ "$actual" == "$expected_outcome" ]]; then
        passed=$((passed + 1))
    else
        failures=$((failures + 1))
        printf 'FAIL: %s jdk=%s libs=%s gate=%s expected=%s actual=%s\n' \
            "$gadget" "$jdk" "$set" "$gate" "$expected_outcome" "${actual:-<not run>}"
    fi
done < "$EXPECTED"

printf 'passed: %d, failed: %d\n' "$passed" "$failures"
[[ "$failures" -eq 0 ]] || exit 1
