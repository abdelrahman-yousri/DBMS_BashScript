#!/bin/bash

TEMP_TABLE_FILE="/tmp/query_result_$$.txt"
declare -a COLUMN_ARGS

# Delete temporary table file if present
function cleanup_temp_file() {
    if [[ -f "$TEMP_TABLE_FILE" ]]
    then
        rm -f "$TEMP_TABLE_FILE"
    fi
}

# Read pipe-delimited table from stdin and display it in a Zenity
function print_table() {
    # Check for zenity using 'type' 
    if ! type zenity >/dev/null 2>&1
    then
        echo "Error: zenity is not installed."
        return 1
    fi

    # Save everything that arrives on stdin in the temp file
    cat > "$TEMP_TABLE_FILE"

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

    # Print every field of every row (lines 2 onwards) on its own line and pipe them straight into zenity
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