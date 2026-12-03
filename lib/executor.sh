#!/usr/bin/bash

function function_exist {
    local fn="$1"
    if [ "$(type -t "$fn")" = "function" ]; then
        "$fn"
        return $?
    fi
    show_error "Not implemented yet: $fn"
    return 1
}

function execute_statement {
    case "$PARSED_TYPE" in
        CREATE_DATABASE) function_exist "create_database" ; return $? ;;
        DROP_DATABASE)   function_exist "drop_database"   ; return $? ;;
        USE_DATABASE)    function_exist "use_database"    ; return $? ;;
        LIST_DATABASES)  function_exist "list_databases"  ; return $? ;;
        CREATE_TABLE)    function_exist "create_table"    ; return $? ;;
        DROP_TABLE)      function_exist "drop_table"      ; return $? ;;
        LIST_TABLES)     function_exist "list_tables"     ; return $? ;;
        INSERT)          function_exist "insert_row"      ; return $? ;;
        SELECT)          function_exist "select_rows"     ; return $? ;;
        UPDATE)          function_exist "update_rows"     ; return $? ;;
        DELETE)          function_exist "delete_rows"     ; return $? ;;
        *)
            show_error "Internal error: unknown statement type '$PARSED_TYPE'"
            return 1
            ;;
    esac
}
