#!/bin/bash

# Global variables
# $$ is the process id of the running shell, so each session gets its own file
TEMP_TABLE_FILE="/tmp/query_result_$$.txt"
declare -a COLUMN_ARGS

# Delete temporary table file if present
function cleanup_temp_file() {
    if [[ -f "$TEMP_TABLE_FILE" ]]
    then
        rm -f "$TEMP_TABLE_FILE"
    fi
}

# Read pipe-delimited table from stdin and display it in a Zenity list dialog
function print_table() {
    local bad_row

    # Check for zenity using 'type' (as taught in course materials)
    if ! type zenity >/dev/null 2>&1
    then
        echo "Error: zenity is not installed."
        return 1
    fi

    # Save everything that arrives on stdin (header line + rows) in the temp file
    cat > "$TEMP_TABLE_FILE"

    # Only the header (or nothing) arrived: no rows to show
    if [[ $(awk 'END { print NR }' "$TEMP_TABLE_FILE") -le 1 ]]
    then
        echo "No rows."
        cleanup_temp_file
        return 0
    fi

    # Check that every row must have the same number of fields as line 1 (the header)
    bad_row=$(awk -F'|' '{
        if (NR == 1)
            n = NF
        if (NR > 1 && NF != n) {
            print NR - 1
            exit
        }
    }' "$TEMP_TABLE_FILE")

    if [[ -n "$bad_row" ]]
    then
        show_error "Internal error: row $bad_row does not have the same number of fields as the header"
        cleanup_temp_file
        return 1
    fi

    # One --column=<name> argument for every name in line 1
    COLUMN_ARGS=($(awk -F'|' '{
        if (NR == 1) {
            i = 1
            while (i <= NF) {
                print "--column=" $i
                i++
            }
        }
    }' "$TEMP_TABLE_FILE"))

    # Print every field of every row (lines 2 onwards) on its own line and
    # pipe them straight into zenity, which reads the cells from stdin
    awk -F'|' '{
        if (NR > 1) {
            i = 1
            while (i <= NF) {
                print $i
                i++
            }
        }
    }' "$TEMP_TABLE_FILE" | zenity --list \
        --title="Query Result" \
        --text="" \
        --width=600 \
        --height=400 \
        "${COLUMN_ARGS[@]}" \
        > /dev/null 2>&1

    cleanup_temp_file

    return 0
}