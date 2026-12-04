#!/usr/bin/bash

BASE_DIR="$(pwd)"
LIB_DIR="$BASE_DIR/lib"
DB_ROOT="$BASE_DIR/databases"

# This variable will be used in repl.sh and parser.sh
TRIMMED=""

# Function to remove leading and trailing spaces/tabs from a string
function trim {
    TRIMMED=$(echo "$1" | sed 's/^[[:space:]]*//' | sed 's/[[:space:]]*$//')
}      

function show_error {
    echo "ERROR-> $1" >&2
}

# Function to flag whether inside or outside the qoutes
function toggle_quote {
    if [ $in_q -eq 0 ]; then
        in_q=1
    else
        in_q=0
    fi
}

if [ ! -d "$DB_ROOT" ]; then
    mkdir -p "$DB_ROOT"
    if [ $? -ne 0 ]; then
        echo "Cannot create the databases folder: $DB_ROOT" >&2
        exit 1
    fi
fi

libraries="repl parser executor storage db_ops table_ops dml_ops printer"
for lib in $libraries
do
    if [ -f "$LIB_DIR/$lib.sh" ]; then
        source "$LIB_DIR/$lib.sh"
    fi
done


start_repl
exit $?