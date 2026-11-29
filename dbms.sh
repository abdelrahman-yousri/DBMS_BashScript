#!/usr/bin/bash


# Locate project folder based on current working directory
BASE_DIR="$(pwd)"
LIB_DIR="$BASE_DIR/lib"
DB_ROOT="$BASE_DIR/databases"

# Global variable used by callers to read trimmed text
TRIMMED=""

# Function to remove leading and trailing spaces/tabs from a string
function trim {
    local text="$1"
    # Strip leading spaces/tabs, then strip trailing spaces/tabs using sed
    TRIMMED=$(echo "$text" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')
}

# Create the main databases folder if it does not exist yet
if [ ! -d "$DB_ROOT" ]; then
    mkdir -p "$DB_ROOT"
    if [ $? -ne 0 ]; then
        echo "Cannot create the databases folder: $DB_ROOT" >&2
        exit 1
    fi
fi

# Optional library files
optional_libs="printer storage validator db_ops table_ops dml_ops executor"
for lib in $optional_libs
do
    if [ -f "$LIB_DIR/$lib.sh" ]; then
        source "$LIB_DIR/$lib.sh"
    fi
done

# Required library files
required_libs="parser repl"
for lib in $required_libs
do
    if [ -f "$LIB_DIR/$lib.sh" ]; then
        source "$LIB_DIR/$lib.sh"
    else
        echo "Missing required file: $LIB_DIR/$lib.sh" >&2
        exit 1
    fi
done

# Start the interactive loop
start_repl
exit $?