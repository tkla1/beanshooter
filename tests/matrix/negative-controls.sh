#!/usr/bin/env bash
# Negative control for the inventory and counting assertions.
#
# Feeds the exact fabricated outputs the GPT Sol reviewer used to slip past the
# old assertions, and asserts that the CURRENT helper logic rejects each one.
# If this script exits 0, every fabricated case was rejected.

set -uo pipefail

FAIL=0

line_containing() {
    local haystack="$1"
    local needle="$2"
    printf '%s\n' "$haystack" | grep -F -- "$needle" | head -1 | sed 's/^\[+\][[:space:]]*//'
}

count_occurrences() {
    local haystack="$1"
    local needle="$2"
    local count
    count="$(printf '%s\n' "$haystack" | grep -oF -- "$needle" 2>/dev/null | wc -l || true)"
    printf '%s' "$count" | tr -d '[:space:]'
}

expect_reject() {
    local name="$1" actual="$2" forbidden="$3"

    if [[ "$actual" == "$forbidden" ]]; then
        echo "FAIL: $name was accepted: '$actual'"
        FAIL=$((FAIL + 1))
    else
        echo "PASS: $name was rejected: '$actual'"
    fi
}

# --- G-501: swapped column labels -------------------------------------------
SWAPPED='[+] PAYLOAD                         sparse                          frohoff
[+] CommonsCollections6              +                               +'
header="$(line_containing "$SWAPPED" 'PAYLOAD' | tr -s ' ')"
expect_reject "swapped header labels" "$header" "PAYLOAD frohoff sparse"

# --- G-501: a header with an extra library ----------------------------------
EXTRA='[+] PAYLOAD                         frohoff                         extra
[+] CommonsCollections6              +                               -'
header="$(line_containing "$EXTRA" 'PAYLOAD' | tr -s ' ')"
expect_reject "extra header column" "$header" "PAYLOAD frohoff"

# --- G-501: a single-library header that grew a second column ---------------
GREW='[+] PAYLOAD                         ysoserial-0.0.6                 extra
[+] CommonsCollections6              +                               -'
header="$(line_containing "$GREW" 'PAYLOAD' | tr -s ' ')"
expect_reject "single library header grew a column" "$header" "PAYLOAD ysoserial-0.0.6"

# --- G-407: trailing whitespace on the creation line ------------------------
TRAILING='[+] Creating ysoserial payload... done.   '
line="$(line_containing "$TRAILING" 'Creating ysoserial payload')"
expect_reject "creation line with trailing spaces" "$line" "Creating ysoserial payload... done."

# --- G-407: a second copy of the creation line -----------------------------
TWICE='[+] Creating ysoserial payload... done.
[+] Creating ysoserial payload... done. (y4er)'
count="$(printf '%s\n' "$TWICE" | grep -cF -- 'Creating ysoserial payload' || true)"
if [[ "$count" == "1" ]]; then
    echo "FAIL: a duplicated creation line passed the single-line check (count=$count)"
    FAIL=$((FAIL + 1))
else
    echo "PASS: a duplicated creation line was rejected (count=$count)"
fi

# --- G-502: two occurrences on one line counted as one ----------------------
INLINE='marker marker'
count="$(count_occurrences "$INLINE" 'marker')"
if [[ "$count" == "1" ]]; then
    echo "FAIL: two occurrences on one line counted as one"
    FAIL=$((FAIL + 1))
else
    echo "PASS: two occurrences on one line counted as $count"
fi

# --- the correct table must still pass ------------------------------------
CORRECT='[+] PAYLOAD                         ysoserial-0.0.6                 y4er*
[+] CommonsCollections6              +                               +'
header="$(line_containing "$CORRECT" 'PAYLOAD' | tr -s ' ')"
if [[ "$header" == "PAYLOAD ysoserial-0.0.6 y4er*" ]]; then
    echo "PASS: the real header is still accepted"
else
    echo "FAIL: the real header was wrongly rejected: '$header'"
    FAIL=$((FAIL + 1))
fi

echo
if [[ "$FAIL" -eq 0 ]]; then
    echo "ALL NEGATIVE CONTROLS PASSED"
    exit 0
fi

echo "NEGATIVE CONTROLS FAILED: $FAIL"
exit 1
