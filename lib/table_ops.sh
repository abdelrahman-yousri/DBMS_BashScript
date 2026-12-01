#!/usr/bin/bash

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DB_ROOT="$SCRIPT_DIR/db_store"
CURRENT_DB=""

mkdir -p "$DB_ROOT"

show_dbs() {
    local dbs
    dbs=$(ls -1 "$DB_ROOT")
    if [[ -z "$dbs" ]]; then
        echo "You don't have any database yet."
    else
        echo "Your Databases:"
        echo "$dbs"
    fi
}

use_db() {
    local name="$1"
    if [[ -n "$name" && -d "$DB_ROOT/$name" ]]; then
        CURRENT_DB="$name"
        echo "Successfully connected to '$CURRENT_DB'."
    else
        echo "Error: Database '$name' not found."
    fi
}

create_table() {
    local table="$1"

    if [[ -z "$CURRENT_DB" ]]; then
        echo "Error: Select a database first (USE <db_name>)."
        return
    fi

    if [[ ! "$table" =~ ^[a-zA-Z_][a-zA-Z0-9_]*$ ]]; then
        echo "Error: Invalid table name."
        return
    fi

    local meta_file="$DB_ROOT/$CURRENT_DB/$table.meta"
    local data_file="$DB_ROOT/$CURRENT_DB/$table.data"

    if [[ -f "$meta_file" ]]; then
        echo "Error: Table '$table' already exists."
        return
    fi

    read -r -p "Enter number of columns: " col_count
    if [[ ! "$col_count" =~ ^[1-9][0-9]*$ ]]; then
        echo "Error: Invalid number of columns."
        return
    fi

    local meta_lines=()
    local used_names=()
    local has_pk=0

    for ((i=1; i<=col_count; i++)); do
        echo "--- Column $i ---"

        local col_name=""
        while true; do
            read -r -p "Column name: " col_name
            if [[ ! "$col_name" =~ ^[a-zA-Z_][a-zA-Z0-9_]*$ ]]; then
                echo "Invalid column name, try again."
                continue
            fi

            local duplicate=0
            for name in "${used_names[@]}"; do
                if [[ "$name" == "$col_name" ]]; then
                    duplicate=1
                    break
                fi
            done

            if (( duplicate == 1 )); then
                echo "Column '$col_name' already exists, try another name."
            else
                used_names+=("$col_name")
                break
            fi
        done

        local col_type=""
        while true; do
            read -r -p "Column type (int/str): " col_type
            col_type="${col_type,,}"
            if [[ "$col_type" == "int" || "$col_type" == "str" ]]; then
                break
            else
                echo "Invalid type. Choose 'int' or 'str'."
            fi
        done

        local col_pk=""
        if (( has_pk == 0 )); then
            read -r -p "Make '$col_name' Primary Key? (y/n): " is_pk
            if [[ "$is_pk" == "y" || "$is_pk" == "Y" ]]; then
                col_pk="pk"
                has_pk=1
            fi
        fi

        meta_lines+=("$col_name|$col_type|$col_pk")
    done

    if (( has_pk == 0 )); then
        meta_lines[0]="${meta_lines[0]}pk"
        echo "Note: No PK selected, first column set as Primary Key."
    fi

    printf "%s\n" "${meta_lines[@]}" > "$meta_file"
    touch "$data_file"
    echo "Table '$table' created successfully."
}

show_tables() {
    if [[ -z "$CURRENT_DB" ]]; then
        echo "Error: Select a database first (USE <db_name>)."
        return
    fi

    local found=0
    echo "Tables in '$CURRENT_DB':"
    for file in "$DB_ROOT/$CURRENT_DB"/*.meta; do
        [[ -e "$file" ]] || continue
        basename "$file" .meta
        found=1
    done

    if (( found == 0 )); then
        echo "No tables found."
    fi
}

drop_table() {
    local table="$1"

    if [[ -z "$CURRENT_DB" ]]; then
        echo "Error: Select a database first (USE <db_name>)."
        return
    fi

    local meta_file="$DB_ROOT/$CURRENT_DB/$table.meta"
    local data_file="$DB_ROOT/$CURRENT_DB/$table.data"

    if [[ ! -f "$meta_file" ]]; then
        echo "Error: Table '$table' not found."
        return
    fi

    read -r -p "Are you sure you want to drop table '$table'? (y/n): " confirm
    if [[ "$confirm" == "y" || "$confirm" == "Y" ]]; then
        rm -f "$meta_file" "$data_file"
        echo "Table '$table' dropped successfully."
    else
        echo "Drop cancelled."
    fi
}

echo "DDL Mode - type 'USE <db>' first, or 'exit' to quit"

while true; do
    read -r -p "ddl(${CURRENT_DB:-none})> " query
    query="${query%;}"
    read -r cmd1 cmd2 cmd3 <<< "$query"

    cmd1="${cmd1^^}"
    cmd2_upper="${cmd2^^}"

    if [[ "$cmd1" == "EXIT" || "$cmd1" == "QUIT" ]]; then
        echo "GoodBye"
        break
    elif [[ -z "$cmd1" ]]; then
        continue
    elif [[ "$cmd1" == "SHOW" && "$cmd2_upper" == "DATABASES" ]]; then
        show_dbs
    elif [[ "$cmd1" == "USE" ]]; then
        use_db "$cmd2"
    elif [[ "$cmd1" == "CREATE" && "$cmd2_upper" == "TABLE" ]]; then
        create_table "$cmd3"
    elif [[ "$cmd1" == "SHOW" && "$cmd2_upper" == "TABLES" ]]; then
        show_tables
    elif [[ "$cmd1" == "DROP" && "$cmd2_upper" == "TABLE" ]]; then
        drop_table "$cmd3"
    else
        echo "Syntax Error"
    fi
done
