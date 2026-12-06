#!/usr/bin/bash

# Check that all given column names exist in the table
check_columns_exist() {
    local table="$1"
    shift
    local col
    for col in "$@"; do
        col="${col,,}"
        if [ -z "$(get_column_index "$table" "$col")" ]; then
            show_error "Column '$col' does not exist in table '$table'."
            return 1
        fi
    done
    return 0
}

# Check that a value matches the column type (int or varchar)
check_value_fits() {
    local table="$1"
    local col_name="$2"
    local val="$3"
    local val_type="$4"

    local col_type
    col_type="$(get_column_type "$table" "$col_name")"

    # Check integer columns
    if [ "$col_type" = "int" ]; then
        if [ "$val_type" != "NUMBER" ]; then
            show_error "Column '$col_name' expects an integer, got '$val'."
            return 1
        fi
        return 0
    fi

    # Check string (varchar) columns
    if [ "$val_type" != "STRING" ]; then
        show_error "Column '$col_name' expects a string, got '$val'."
        return 1
    fi

    return 0
}

# Check that a primary key value is not already used in the table
check_pk_unique() {
    local table="$1"
    local pk_col="$2"
    local pk_val="$3"
    local pk_idx pk_type pk_is_num data_file found

    pk_idx="$(get_column_index "$table" "$pk_col")"
    pk_type="$(get_column_type "$table" "$pk_col")"
    pk_is_num=0
    if [ "$pk_type" = "int" ]; then
        pk_is_num=1
    fi
    data_file="$(data_file_path "$table")"

    # Compare as numbers if PK is int (so 5 and 05 match), otherwise as text
    found="$(
        PK_VAL="$pk_val" awk -F'|' -v idx="$pk_idx" -v is_num="$pk_is_num" '
            NF > 0 {
                if (is_num == 1) {
                    if ($idx != "" && ($idx + 0) == (ENVIRON["PK_VAL"] + 0)) {
                        print "yes"; exit
                    }
                } else {
                    if ($idx == ENVIRON["PK_VAL"]) {
                        print "yes"; exit
                    }
                }
            }
        ' "$data_file"
    )"

    if [ "$found" = "yes" ]; then
        show_error "Duplicate primary key value '$pk_val' for column '$pk_col'."
        return 1
    fi

    return 0
}

# Join values into a single row separated by '|'
build_row_line() {
    local line=""
    local first=1
    local val
    for val in "$@"; do
        if [ "$first" -eq 1 ]; then
            line="$val"
            first=0
        else
            line="$line|$val"
        fi
    done
    printf '%s\n' "$line"
}

# Validate the WHERE column and check if its value matches the column type
validate_where() {
    local table="$1"
    local where_col="${PARSED_WHERE_COL,,}"
    WHERE_COL_IDX=0
    WHERE_IS_NUM=0

    if [ "$PARSED_HAS_WHERE" -ne 1 ]; then
        return 0
    fi

    WHERE_COL_IDX="$(get_column_index "$table" "$where_col")"
    if [ -z "$WHERE_COL_IDX" ]; then
        show_error "Column '$where_col' in WHERE does not exist in table '$table'."
        return 1
    fi

    local col_type
    col_type="$(get_column_type "$table" "$where_col")"

    if [ "$col_type" = "int" ]; then
        if [ "$PARSED_WHERE_TYPE" != "NUMBER" ]; then
            show_error "WHERE column '$where_col' expects an integer, got '$PARSED_WHERE_VALUE'."
            return 1
        fi
        WHERE_IS_NUM=1
    elif [ "$col_type" != "int" ] && [ "$PARSED_WHERE_TYPE" = "NUMBER" ]; then
        show_error "WHERE column '$where_col' expects a string, got '$PARSED_WHERE_VALUE'."
        return 1
    fi

    return 0
}

# ================= Main DML Functions =================

# Insert a new row into a table after validating columns, types, and primary key
insert_row() {
    if [ -z "$CURRENT_DB" ]; then
        show_error "No database selected. Run USE <database> first."
        return 1
    fi

    local table="${PARSED_TABLE,,}"

    if ! table_exists "$table"; then
        show_error "Table '$table' does not exist."
        return 1
    fi

    local total_cols val_count
    total_cols="$(get_column_count "$table")"
    val_count="${#PARSED_VALUES[@]}"

    # Values must match the table column count, in order
    if [ "$val_count" -ne "$total_cols" ]; then
        show_error "Expected $total_cols value(s), got $val_count."
        return 1
    fi

    # Check every value against its column type and find the PK value
    local i col_name pk_col pk_val=""
    pk_col="$(get_pk_column "$table")"

    for (( i=0; i<total_cols; i++ )); do
        col_name="$(get_column_name "$table" "$((i + 1))")"
        if ! check_value_fits "$table" "$col_name" "${PARSED_VALUES[$i]}" "${PARSED_VALUE_TYPES[$i]}"; then
            return 1
        fi
        if [ "$col_name" = "$pk_col" ]; then
            pk_val="${PARSED_VALUES[$i]}"
        fi
    done

    # Check that the primary key value is unique
    if [ -n "$pk_col" ]; then
        if ! check_pk_unique "$table" "$pk_col" "$pk_val"; then
            return 1
        fi
    fi

    local row_line
    row_line="$(build_row_line "${PARSED_VALUES[@]}")"

    if ! append_row "$table" "$row_line"; then
        show_error "Failed to insert row into '$table'."
        return 1
    fi

    printf '1 row inserted.\n'
    return 0
}

# Select rows from a table (with optional WHERE) and display them using print_table
select_rows() {
    if [ -z "$CURRENT_DB" ]; then
        show_error "No database selected. Run USE <database> first."
        return 1
    fi

    local table="${PARSED_TABLE,,}"

    if ! table_exists "$table"; then
        show_error "Table '$table' does not exist."
        return 1
    fi

    local total_cols i col idx
    local col_indices=""
    local header=""
    total_cols="$(get_column_count "$table")"

    # Build the list of column indices and the table header
    if [ "${#PARSED_COLUMNS[@]}" -eq 1 ] && [ "${PARSED_COLUMNS[0]}" = "*" ]; then
        for (( i=1; i<=total_cols; i++ )); do
            col="$(get_column_name "$table" "$i")"
            if [ "$i" -eq 1 ]; then
                col_indices="$i"
                header="$col"
            else
                col_indices="$col_indices,$i"
                header="$header|$col"
            fi
        done
    else
        if ! check_columns_exist "$table" "${PARSED_COLUMNS[@]}"; then
            return 1
        fi
        for (( i=0; i<${#PARSED_COLUMNS[@]}; i++ )); do
            col="${PARSED_COLUMNS[$i],,}"
            idx="$(get_column_index "$table" "$col")"
            if [ "$i" -eq 0 ]; then
                col_indices="$idx"
                header="$col"
            else
                col_indices="$col_indices,$idx"
                header="$header|$col"
            fi
        done
    fi

    if ! validate_where "$table"; then
        return 1
    fi

    local data_file rows
    data_file="$(data_file_path "$table")"

    # Filter rows using awk and print only the requested columns
    rows="$(
        W_VAL="$PARSED_WHERE_VALUE" awk -F'|' \
            -v cols="$col_indices" \
            -v has_w="$PARSED_HAS_WHERE" \
            -v wcol="$WHERE_COL_IDX" \
            -v op="$PARSED_WHERE_OP" \
            -v is_num="$WHERE_IS_NUM" '
        BEGIN {
            n = split(cols, c, ",")
            wval = ENVIRON["W_VAL"]
        }
        NF > 0 {
            ok = 1
            if (has_w == 1) {
                cell = $wcol
                target = wval
                if (is_num == 1) {
                    if (cell == "") {
                        ok = 0
                    } else {
                        cell = cell + 0
                        target = target + 0
                        if      (op == "=")  ok = (cell == target)
                        else if (op == "!=") ok = (cell != target)
                        else if (op == ">")  ok = (cell >  target)
                        else if (op == "<")  ok = (cell <  target)
                        else if (op == ">=") ok = (cell >= target)
                        else if (op == "<=") ok = (cell <= target)
                    }
                } else {
                    if      (op == "=")  ok = (cell == target)
                    else if (op == "!=") ok = (cell != target)
                    else if (op == ">")  ok = (cell >  target)
                    else if (op == "<")  ok = (cell <  target)
                    else if (op == ">=") ok = (cell >= target)
                    else if (op == "<=") ok = (cell <= target)
                }
            }
            if (ok) {
                out = ""
                for (i = 1; i <= n; i++) {
                    if (i == 1) out = $(c[i])
                    else out = out "|" $(c[i])
                }
                print out
            }
        }' "$data_file"
    )"

    if [ -z "$rows" ]; then
        printf 'No rows.\n'
        return 0
    fi

    # Send header and matching rows to printer.sh
    {
        printf '%s\n' "$header"
        printf '%s\n' "$rows"
    } | print_table
    return 0
}

# Delete matching rows from a table (or all rows if no WHERE is given)
delete_rows() {
    if [ -z "$CURRENT_DB" ]; then
        show_error "No database selected. Run USE <database> first."
        return 1
    fi

    local table="${PARSED_TABLE,,}"

    if ! table_exists "$table"; then
        show_error "Table '$table' does not exist."
        return 1
    fi

    if ! validate_where "$table"; then
        return 1
    fi

    local data_file tmp_file deleted_count
    data_file="$(data_file_path "$table")"
    tmp_file="$data_file.tmp"

    # Write non-matching rows to a temp file and count deleted rows
    deleted_count="$(
        W_VAL="$PARSED_WHERE_VALUE" awk -F'|' \
            -v has_w="$PARSED_HAS_WHERE" \
            -v wcol="$WHERE_COL_IDX" \
            -v op="$PARSED_WHERE_OP" \
            -v is_num="$WHERE_IS_NUM" \
            -v out_file="$tmp_file" '
        BEGIN {
            wval = ENVIRON["W_VAL"]
            del_cnt = 0
            printf "" > out_file
        }
        NF > 0 {
            match_row = 1
            if (has_w == 1) {
                cell = $wcol
                target = wval
                if (is_num == 1) {
                    if (cell == "") {
                        match_row = 0
                    } else {
                        cell = cell + 0
                        target = target + 0
                        if      (op == "=")  match_row = (cell == target)
                        else if (op == "!=") match_row = (cell != target)
                        else if (op == ">")  match_row = (cell >  target)
                        else if (op == "<")  match_row = (cell <  target)
                        else if (op == ">=") match_row = (cell >= target)
                        else if (op == "<=") match_row = (cell <= target)
                    }
                } else {
                    if      (op == "=")  match_row = (cell == target)
                    else if (op == "!=") match_row = (cell != target)
                    else if (op == ">")  match_row = (cell >  target)
                    else if (op == "<")  match_row = (cell <  target)
                    else if (op == ">=") match_row = (cell >= target)
                    else if (op == "<=") match_row = (cell <= target)
                }
            }

            if (match_row) {
                del_cnt++
            } else {
                print $0 >> out_file
            }
        }
        END {
            close(out_file)
            print del_cnt
        }' "$data_file"
    )"

    # If awk failed, delete the temp file and keep the original data safe
    if [ $? -ne 0 ]; then
        rm -f "$tmp_file"
        show_error "Failed to delete rows from '$table'."
        return 1
    fi

    if ! rewrite_data "$table" "$tmp_file"; then
        rm -f "$tmp_file"
        show_error "Failed to save changes to '$table'."
        return 1
    fi

    printf '%s row(s) deleted.\n' "$deleted_count"
    return 0
}

# Update column values in matching rows (with full validation before writing)
update_rows() {
    if [ -z "$CURRENT_DB" ]; then
        show_error "No database selected. Run USE <database> first."
        return 1
    fi

    local table="${PARSED_TABLE,,}"

    if ! table_exists "$table"; then
        show_error "Table '$table' does not exist."
        return 1
    fi

    if ! check_columns_exist "$table" "$PARSED_SET_COL"; then
        return 1
    fi

    if ! validate_where "$table"; then
        return 1
    fi

    local col="${PARSED_SET_COL,,}"
    local set_idx
    local pk_col pk_idx="" pk_type="" pk_is_num=0
    local updating_pk=0

    pk_col="$(get_pk_column "$table")"
    if [ -n "$pk_col" ]; then
        pk_idx="$(get_column_index "$table" "$pk_col")"
        pk_type="$(get_column_type "$table" "$pk_col")"
        if [ "$pk_type" = "int" ]; then
            pk_is_num=1
        fi
    fi

    # Validate the new SET value before modifying the data file
    if ! check_value_fits "$table" "$col" "$PARSED_SET_VALUE" "$PARSED_SET_TYPE"; then
        return 1
    fi

    set_idx="$(get_column_index "$table" "$col")"

    if [ -n "$pk_col" ] && [ "$col" = "$pk_col" ]; then
        updating_pk=1
    fi

    local data_file tmp_file
    data_file="$(data_file_path "$table")"

    # If updating the PK, make sure at most 1 row matches and no other row has that PK
    if [ "$updating_pk" -eq 1 ]; then
        local pk_check
        pk_check="$(
            W_VAL="$PARSED_WHERE_VALUE" NEW_PK="$PARSED_SET_VALUE" awk -F'|' \
                -v has_w="$PARSED_HAS_WHERE" \
                -v wcol="$WHERE_COL_IDX" \
                -v op="$PARSED_WHERE_OP" \
                -v is_num="$WHERE_IS_NUM" \
                -v pkc="$pk_idx" \
                -v pk_num="$pk_is_num" '
            BEGIN {
                wval = ENVIRON["W_VAL"]
                npk = ENVIRON["NEW_PK"]
                matched = 0
                conflict = 0
            }
            NF > 0 {
                match_row = 1
                if (has_w == 1) {
                    cell = $wcol
                    target = wval
                    if (is_num == 1) {
                        if (cell == "") {
                            match_row = 0
                        } else {
                            cell = cell + 0
                            target = target + 0
                            if      (op == "=")  match_row = (cell == target)
                            else if (op == "!=") match_row = (cell != target)
                            else if (op == ">")  match_row = (cell >  target)
                            else if (op == "<")  match_row = (cell <  target)
                            else if (op == ">=") match_row = (cell >= target)
                            else if (op == "<=") match_row = (cell <= target)
                        }
                    } else {
                        if      (op == "=")  match_row = (cell == target)
                        else if (op == "!=") match_row = (cell != target)
                        else if (op == ">")  match_row = (cell >  target)
                        else if (op == "<")  match_row = (cell <  target)
                        else if (op == ">=") match_row = (cell >= target)
                        else if (op == "<=") match_row = (cell <= target)
                    }
                }
                if (match_row) {
                    matched++
                } else {
                    if (pk_num == 1) {
                        if ($pkc != "" && ($pkc + 0) == (npk + 0)) conflict = 1
                    } else {
                        if ($pkc == npk) conflict = 1
                    }
                }
            }
            END {
                if (matched > 1) print "MULTI"
                else if (matched == 1 && conflict == 1) print "DUP"
                else print "OK"
            }' "$data_file"
        )"

        if [ "$pk_check" = "MULTI" ]; then
            show_error "Cannot set multiple rows to the same primary key '$PARSED_SET_VALUE'."
            return 1
        elif [ "$pk_check" = "DUP" ]; then
            show_error "Duplicate primary key value '$PARSED_SET_VALUE' for column '$pk_col'."
            return 1
        fi
    fi

    tmp_file="$data_file.tmp"
    local updated_count

    # Write updated rows into a temp file and count how many rows changed
    updated_count="$(
        W_VAL="$PARSED_WHERE_VALUE" SET_VAL="$PARSED_SET_VALUE" awk -F'|' -v OFS='|' \
            -v has_w="$PARSED_HAS_WHERE" \
            -v wcol="$WHERE_COL_IDX" \
            -v op="$PARSED_WHERE_OP" \
            -v is_num="$WHERE_IS_NUM" \
            -v scol="$set_idx" \
            -v out_file="$tmp_file" '
        BEGIN {
            wval = ENVIRON["W_VAL"]
            sval = ENVIRON["SET_VAL"]
            upd_cnt = 0
            printf "" > out_file
        }
        NF > 0 {
            match_row = 1
            if (has_w == 1) {
                cell = $wcol
                target = wval
                if (is_num == 1) {
                    if (cell == "") {
                        match_row = 0
                    } else {
                        cell = cell + 0
                        target = target + 0
                        if      (op == "=")  match_row = (cell == target)
                        else if (op == "!=") match_row = (cell != target)
                        else if (op == ">")  match_row = (cell >  target)
                        else if (op == "<")  match_row = (cell <  target)
                        else if (op == ">=") match_row = (cell >= target)
                        else if (op == "<=") match_row = (cell <= target)
                    }
                } else {
                    if      (op == "=")  match_row = (cell == target)
                    else if (op == "!=") match_row = (cell != target)
                    else if (op == ">")  match_row = (cell >  target)
                    else if (op == "<")  match_row = (cell <  target)
                    else if (op == ">=") match_row = (cell >= target)
                    else if (op == "<=") match_row = (cell <= target)
                }
            }
            if (match_row) {
                $scol = sval
                upd_cnt++
            }
            print $0 >> out_file
        }
        END {
            close(out_file)
            print upd_cnt
        }' "$data_file"
    )"

    # If awk failed, remove temp file so original data stays untouched
    if [ $? -ne 0 ]; then
        rm -f "$tmp_file"
        show_error "Failed to update rows in '$table'."
        return 1
    fi

    if ! rewrite_data "$table" "$tmp_file"; then
        rm -f "$tmp_file"
        show_error "Failed to save changes to '$table'."
        return 1
    fi

    printf '%s row(s) updated.\n' "$updated_count"
    return 0
}
