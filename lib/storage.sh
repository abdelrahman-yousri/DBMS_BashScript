#!/usr/bin/bash

# Return the full path of the table's .meta file (in lowercase)
meta_file_path() {
    local db="${CURRENT_DB,,}"
    local table="${1,,}"
    printf '%s/%s/%s.meta\n' "$DB_ROOT" "$db" "$table"
}

# Return the full path of the table's .data file (in lowercase)
data_file_path() {
    local db="${CURRENT_DB,,}"
    local table="${1,,}"
    printf '%s/%s/%s.data\n' "$DB_ROOT" "$db" "$table"
}

# Check if a table exists by checking its .meta file
table_exists() {
    local table="${1,,}"
    local meta_file
    meta_file="$(meta_file_path "$table")"
    [ -f "$meta_file" ]
}

# Read and print all lines from the table's .meta file
read_meta() {
    local table="${1,,}"
    cat "$(meta_file_path "$table")"
}

# Save table columns into .meta and create an empty .data file (when initial)
write_meta() {
    local table="${1,,}"
    local content="$2"
    printf '%s\n' "$content" > "$(meta_file_path "$table")" && \  
    : > "$(data_file_path "$table")"
}

# Read and print all rows from the table's .data file
read_data() {
    local table="${1,,}"
    cat "$(data_file_path "$table")"
}

# Add a new row to the end of the table's .data file
append_row() {
    local table="${1,,}"
    local row_line="$2"
    printf '%s\n' "$row_line" >> "$(data_file_path "$table")"
}

# Replace the old .data file with the new temp file
rewrite_data() {
    local table="${1,,}"
    local tmp_file="$2"
    mv "$tmp_file" "$(data_file_path "$table")"
}

# Delete both .meta and .data files for a table
remove_table_files() {
    local table="${1,,}"
    rm -f "$(meta_file_path "$table")" "$(data_file_path "$table")"
}

# Print all table names in the current database (returns 1 if no tables exist)
list_table_names() {
    local db="${CURRENT_DB,,}"
    local found=0
    local file
    for file in "$DB_ROOT/$db"/*.meta; do
        if [ -f "$file" ]; then
            basename "$file" .meta
            found=1
        fi
    done
    [ "$found" -eq 1 ]
}

# Count how many columns the table has
get_column_count() {
    local table="${1,,}"
    awk 'NF { count++ } END { print count + 0 }' "$(meta_file_path "$table")"
}

# Find the column position (1, 2, 3...) by its name
get_column_index() {
    local table="${1,,}"
    local col_name="${2,,}"
    awk -F'|' -v name="$col_name" '$1 == name { print NR; exit }' "$(meta_file_path "$table")"
}

# Find the column name by its position (1, 2, 3...)
get_column_name() {
    local table="${1,,}"
    local col_index="$2"
    awk -F'|' -v idx="$col_index" 'NR == idx { print $1; exit }' "$(meta_file_path "$table")"
}

# Find the data type of a column (int or varchar)
get_column_type() {
    local table="${1,,}"
    local col_name="${2,,}"
    awk -F'|' -v name="$col_name" '$1 == name { print $2; exit }' "$(meta_file_path "$table")"
}
