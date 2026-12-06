#!/usr/bin/bash

# Check if a word is a reserved SQL keyword (case-insensitive)
is_reserved_word() {
    local word="$1"
    case "$word" in
        select|from|where|insert|into|values|update|set|delete|create|drop|use|show|list|database|databases|table|tables|primary|key|int|varchar|null|and|or|not|as|by|order|group)
            return 0
            ;;
        *)
            return 1
            ;;
    esac
}

# Create a new table and save its structure in a .meta file
create_table() {
    if [ -z "$CURRENT_DB" ]; then
        show_error "No database selected. Run USE <database> first."
        return 1
    fi

    # Convert table name and primary key to lowercase
    local table="${PARSED_TABLE,,}"
    local pk="${PARSED_PK,,}"

    if is_reserved_word "$table"; then
        show_error "Table name '$table' is a reserved word."
        return 1
    fi

    if table_exists "$table"; then
        show_error "Table '$table' already exists."
        return 1
    fi

    local col_count="${#PARSED_COLUMNS[@]}"
    if [ "$col_count" -eq 0 ]; then
        show_error "Table must have at least one column."
        return 1
    fi

    local i j col col_type pk_flag
    local meta_content=""

    for (( i=0; i<col_count; i++ )); do
        # Convert column name and type to lowercase
        col="${PARSED_COLUMNS[$i],,}"
        col_type="${PARSED_COLTYPES[$i],,}"

        if is_reserved_word "$col"; then
            show_error "Column name '$col' is a reserved word."
            return 1
        fi

        # Check for duplicate column names (case-insensitive)
        for (( j=0; j<i; j++ )); do
            if [ "${PARSED_COLUMNS[$j],,}" = "$col" ]; then
                show_error "Duplicate column name '$col'."
                return 1
            fi
        done

        # Only PRIMARY KEY may follow the type, so any other extra word is an error
        if [[ "$col_type" == *" "* ]]; then
            show_error "Only PRIMARY KEY may follow the type."
            return 1
        fi

        # Check that column type is int or varchar
        if [[ "$col_type" != "int" && "$col_type" != "varchar" ]]; then
            show_error "Invalid type '$col_type' for column '$col'."
            return 1
        fi

        # Mark the primary key column with PK
        pk_flag=""
        if [ -n "$pk" ] && [ "$col" = "$pk" ]; then
            pk_flag="PK"
        fi

        # Build the .meta content line by line (col|type|PK)
        if [ "$i" -eq 0 ]; then
            meta_content="$col|$col_type|$pk_flag"
        else
            meta_content="$meta_content"$'\n'"$col|$col_type|$pk_flag"
        fi
    done

    if ! write_meta "$table" "$meta_content"; then
        show_error "Failed to create table '$table'."
        return 1
    fi

    printf "Table '%s' created.\n" "$table"
    return 0
}

# Print all tables in the active database
list_tables() {
    if [ -z "$CURRENT_DB" ]; then
        show_error "No database selected. Run USE <database> first."
        return 1
    fi

    # Use storage.sh helper to list tables from disk
    if ! list_table_names; then
        printf 'No tables.\n'
    fi

    return 0
}

# Delete a table and its files from the active database
drop_table() {
    if [ -z "$CURRENT_DB" ]; then
        show_error "No database selected. Run USE <database> first."
        return 1
    fi

    local table="${PARSED_TABLE,,}"

    if ! table_exists "$table"; then
        show_error "Table '$table' does not exist."
        return 1
    fi

    if ! remove_table_files "$table"; then
        show_error "Failed to drop table '$table'."
        return 1
    fi

    printf "Table '%s' dropped.\n" "$table"
    return 0
}
