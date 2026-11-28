#!/usr/bin/bash

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DB_ROOT="$SCRIPT_DIR/db_store"
CURRENT_DB=""

mkdir -p "$DB_ROOT"
create_db() {
    local name="$1"
    if [[ ! "$name" =~ ^[a-zA-Z_][a-zA-Z0-9_]*$ ]]; then
        echo "Error:invalid DataBase Name."
        return
    fi

    if [[ -d "$DB_ROOT/$name" ]]; then
        echo "Error: DataBase is Exist"
    else
        mkdir "$DB_ROOT/$name"
        echo "$name DataBase is created" 
    fi
}

show_dbs() {
    local dbs=$(ls -1 "$DB_ROOT")
    if [[ -z "$dbs" ]]; then
        echo "you Don't have any DataBase yet"
    else
	echo "Your Databases: "
        echo "$dbs"
    fi
}

use_db() {
    local name="$1"
    if [[ -d "$DB_ROOT/$name" ]]; then
        CURRENT_DB="$name"
        echo "successfully connected  '$CURRENT_DB'."
    else
        echo "Error: $name is not found."
    fi
}

drop_db() {
    local name="$1"
    if [[ ! -d "$DB_ROOT/$name" ]]; then
        echo "Error: $name is not found."
        return
    fi

    read -r -p "are you sure to drop '$name'? (y/n): " confirm
    if [[ "$confirm" == "y" || "$confirm" == "Y" ]]; then
        rm -rf "$DB_ROOT/$name"

        [[ "$CURRENT_DB" == "$name" ]] && CURRENT_DB=""
        echo "Drop '$name' successfuly."
    else
        echo "you cancel Drop"
    fi
}

echo "Hello in Abdo DBMS if u Want exit write exit"

while true; 
do
    read -r -p "sql(${CURRENT_DB:-none})> " query
    query="${query%;}"
read -r cmd1 cmd2 cmd3 <<< "$query"

    cmd1="${cmd1^^}"
    cmd2_upper="${cmd2^^}"

    if [[ "$cmd1" == "EXIT" || "$cmd1" == "QUIT" ]]; then
        echo "GoodBye"
        break
    elif [[ "$cmd1" == "CREATE" && "$cmd2_upper" == "DATABASE" ]]; then
        create_db "$cmd3"
    elif [[ "$cmd1" == "SHOW" && "$cmd2_upper" == "DATABASES" ]]; then
        show_dbs
    elif [[ "$cmd1" == "USE" ]]; then
        use_db "$cmd2"
    elif [[ "$cmd1" == "DROP" && "$cmd2_upper" == "DATABASE" ]]; then
        drop_db "$cmd3"
    elif [[ -z "$cmd1" ]]; then
        continue
    else
        echo "Syntax Error"
    fi    
done
