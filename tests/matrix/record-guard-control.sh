#!/usr/bin/env bash
# Negative control for the fast-record guard.
#
# The guard exists because `--record --fast` once truncated the committed 25-cell
# table to 12 rows. A guard that is never shown to prevent its bug is a comment
# with a condition attached.
#
# Method: extract the record block from the shipped driver verbatim, run it twice
# against a scratch copy of the table — once as shipped, once with only the guard's
# condition inverted — and require that the shipped form leaves the table alone
# while the mutated form destroys it. The block is extracted by line range from the
# real file, so editing the driver changes what this control tests.

set -uo pipefail

MATRIX_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$MATRIX_DIR/../.." && pwd)"
WORK="$ROOT/scratch/record-guard-check"
DRIVER="$MATRIX_DIR/run-matrix.sh"

rm -rf "$WORK"
mkdir -p "$WORK"

# The record block starts at `if [[ "$MODE" == "record" ]]` and ends at the `fi`
# that closes it, which is the line before the `# verify` comment.
start="$(grep -n '^if \[\[ "\$MODE" == "record" \]\]' "$DRIVER" | head -1 | cut -d: -f1)"
end="$(grep -n '^# verify' "$DRIVER" | head -1 | cut -d: -f1)"

if [[ -z "$start" || -z "$end" || "$end" -le "$start" ]]; then
    echo "FAIL: could not locate the record block in $DRIVER" >&2
    exit 1
fi

sed -n "${start},$((end - 1))p" "$DRIVER" > "$WORK/block.sh"

if ! grep -q 'expected-fast.tsv' "$WORK/block.sh"; then
    echo "FAIL: the extracted block has no fast-record guard; the bug is back" >&2
    exit 1
fi

# Run the block with the environment it expects. mode=record, FAST as given.
run_block()
{
    local block="$1" fast="$2" table="$3"

    (
        MODE=record
        FAST="$fast"
        MATRIX_DIR="$WORK"
        EXPECTED="$table"
        rows=("CommonsCollections6	8	cc3	default	EXEC	stub")
        # shellcheck disable=SC1090
        source "$block"
    ) > "$WORK/run-$fast.log" 2>&1
    return $?
}

cp "$MATRIX_DIR/expected.tsv" "$WORK/table.tsv"
before="$(md5sum "$WORK/table.tsv" | cut -d' ' -f1)"

# 1. Shipped form, FAST=1: must not touch the table.
run_block "$WORK/block.sh" 1 "$WORK/table.tsv"
rc=$?
after="$(md5sum "$WORK/table.tsv" | cut -d' ' -f1)"

if [[ "$rc" -ne 0 ]]; then
    echo "FAIL: the shipped block exited $rc under FAST=1" >&2
    cat "$WORK/run-1.log" >&2
    exit 1
fi

if [[ "$before" != "$after" ]]; then
    echo "FAIL: the shipped block modified the table under FAST=1" >&2
    exit 1
fi

if [[ ! -f "$WORK/expected-fast.tsv" ]]; then
    echo "FAIL: the shipped block did not write the subset file under FAST=1" >&2
    exit 1
fi

echo "CONFIRMED: shipped form leaves the table byte-identical and writes expected-fast.tsv"

# 2. Mutated form: invert the guard's condition, so the fast path falls through to
# the unconditional overwrite that caused the bug. Only that condition changes.
sed 's/if \[\[ "\$FAST" -eq 1 \]\]; then/if [[ "$FAST" -eq 0 ]]; then/' \
    "$WORK/block.sh" > "$WORK/block-mutated.sh"

if cmp -s "$WORK/block.sh" "$WORK/block-mutated.sh"; then
    echo "FAIL: the mutation did not apply; the control proves nothing" >&2
    exit 1
fi

cp "$MATRIX_DIR/expected.tsv" "$WORK/table2.tsv"
before2="$(md5sum "$WORK/table2.tsv" | cut -d' ' -f1)"
run_block "$WORK/block-mutated.sh" 1 "$WORK/table2.tsv"
after2="$(md5sum "$WORK/table2.tsv" | cut -d' ' -f1)"
lines2="$(wc -l < "$WORK/table2.tsv" | tr -d '[:space:]')"

if [[ "$before2" == "$after2" ]]; then
    echo "FAIL: the mutated block did not truncate the table, so this control cannot" >&2
    echo "      distinguish guarded from unguarded" >&2
    exit 1
fi

echo "CONFIRMED: without the guard, a subset record truncates the table to $lines2 lines"

original="$(wc -l < "$MATRIX_DIR/expected.tsv" | tr -d '[:space:]')"
if [[ "$original" -le "$lines2" ]]; then
    echo "FAIL: the committed table has $original lines, not more than the truncated $lines2" >&2
    exit 1
fi

echo "ALL RECORD GUARD CONTROLS PASSED"
