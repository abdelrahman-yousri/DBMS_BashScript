#!/usr/bin/bash

# Create a new database folder (stored in lowercase)
create_database() {
    local db="${PARSED_DB,,}"

    if is_reserved_word "$db"; then
        show_error "Database name '$db' is a reserved word."
        return 1
    fi

    if [ -d "$DB_ROOT/$db" ]; then
        show_error "Database '$db' already exists."
        return 1
    fi

     mkdir -p "$DB_ROOT/$db"
    printf "Database '%s' created.\n" "$db"
    return 0
}

# Print all existing database names
list_databases() {
    local found=0
    local dir

    for dir in "$DB_ROOT"/*; do
        if [ -d "$dir" ]; then
            basename "$dir"
            found=1
        fi
    done

    if [ "$found" -eq 0 ]; then
        printf 'No databases.\n'
    fi

    return 0
}

# Select an existing database as the active database
use_database() {
    local db="${PARSED_DB,,}"

    if [ ! -d "$DB_ROOT/$db" ]; then
        show_error "Database '$db' does not exist."
        return 1
    fi

    CURRENT_DB="$db"
    printf "Using database '%s'.\n" "$CURRENT_DB"
    return 0
}

# Delete a database folder and clear CURRENT_DB if it was active
drop_database() {
    local db="${PARSED_DB,,}"

    if [ ! -d "$DB_ROOT/$db" ]; then
        show_error "Database '$db' does not exist."
        return 1
    fi

    if ! rm -rf "$DB_ROOT/$db"; then
        show_error "Failed to drop database '$db'."
        return 1
    fi

    # Reset CURRENT_DB if we just deleted the active database
    if [ "$CURRENT_DB" = "$db" ]; then
        CURRENT_DB=""
    fi

    printf "Database '%s' dropped.\n" "$db"
    return 0
}
