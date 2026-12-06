#!/usr/bin/bash

PROMPT_MAIN="
sql>> "                   # This prints every time a new statement is entered
PROMPT_CONT="   -> "      # for continuation of statement
PROMPT=""                 # Holds the active prompt chosen by show_prompt function
STATEMENT_RAW=""          # Holds the multiline statement
FLAT_STATEMENT=""         # Holds the flattened statemnt
GUIDE_FILE="$BASE_DIR/guide.txt"   # Text file displayed by the \? command
REPL_ERROR=""           # Hold error messages produced inside REPL functions   

# Function that shows the prompt whether the main or the continuation prompt 
function show_prompt {
    if [ "$1" = "cont" ]; then
        PROMPT="$PROMPT_CONT"
    elif [ -n "$CURRENT_DB" ]; then
        PROMPT="
sql($CURRENT_DB)>> "
    else
        PROMPT="$PROMPT_MAIN"
    fi
}

# Function to check if the first line asks to quit the REPL
function handle_exit {

    trim "$1"
    case "$TRIMMED" in
        [eE][xX][iI][tT] | [eE][xX][iI][tT]\; | [qQ][uU][iI][tT] | [qQ][uU][iI][tT]\; | \\q | \\q\;)
            return 0
            ;;
        *)
            return 1
            ;;
    esac
}

# Function to check for a trailing ';'
function statement_is_complete {
    trim "$1"
    # Check if the trimmed text ends with a semicolon
    case "$TRIMMED" in
        *\;)
            return 0
            ;;
        *)
            return 1
            ;;
    esac
}

# Function to read input lines until a complete statement is formed
function read_statement {
    local line rc          # line holds the line read from the user, rc holds the exit status of read
    STATEMENT_RAW=""
    show_prompt main       # cont not given as argument so main prompt is displayed
    
    while true
    do
        read -e -r -p "$PROMPT" line
        rc=$?

        # If read hit Ctrl+D on new line
        if [ $rc -ne 0 ] && [ -z "$line" ]; then
            if [ -n "$STATEMENT_RAW" ]; then
                echo "Incomplete statement (no closing ';')." >&2
            fi
            return 1
        fi
        
        # if the user enters \c it means cancel the statement
        trim "$line"
        if [ "$TRIMMED" = '\c' ]; then
            STATEMENT_RAW=""
            echo "(statement cancelled)"
            return 2
        fi

        # When STATEMENT_RAW is still empty, we are on the first line of a statement
        if [ -z "$STATEMENT_RAW" ]; then
            if [ -z "$TRIMMED" ]; then
                continue
            fi
            # If the first line is an exit/quit command, return 1
            if handle_exit "$line"; then
                return 1
            fi
            # If the first line asks for the guide, show it and wait for a new statement
            if [ "$TRIMMED" = '\?' ] || [ "$TRIMMED" = '\?;' ]; then
                cat "$GUIDE_FILE"
                return 2
            fi
            STATEMENT_RAW="$line"
        else
            STATEMENT_RAW+=$'\n'"$line"
        fi

        if statement_is_complete "$STATEMENT_RAW"; then
            return 0
        fi

        show_prompt cont
    done
}

# Function to collapse whitespace outside single quotes into single spaces
function flatten_statement {
    local input="$1"
    local out ch i in_q prev_space
    out=""
    in_q=0
    prev_space=1    # Assuming there was space before start but it is trimmed already from beginning
    i=0

    while [ $i -lt ${#input} ]
    do
        ch="${input:$i:1}"
        if [ "$ch" = "'" ]; then
            toggle_quote
            out="$out$ch"
            prev_space=0
        # Cases for characters inside the qoute
        elif [ $in_q -eq 1 ]; then

            case "$ch" in
                "
")                      
                    REPL_ERROR="A new line inside a string is not allowed."
                    return 1
                    ;;
                *)
                    out="$out$ch"
                    ;;
            esac
        else

            case "$ch" in
                " " | "	" | "
")
                    if [ $prev_space -eq 0 ]; then
                        out="$out "            # Collapse runs of spaces, tabs, or newlines into one space
                        prev_space=1
                    fi
                    ;;
                *)
                    out="$out$ch"
                    prev_space=0
                    ;;
            esac
        fi
        ((i++))
    done

    # If still inside single quotes after the loop
    if [ $in_q -ne 0 ]; then
        REPL_ERROR="Unclosed string: missing closing quote (')."
        return 1
    fi

    trim "$out"
    FLAT_STATEMENT="$TRIMMED"
    return 0
}

# Function to verify there is one statement ending with ';'
function check_single_statement {
    local text="$1"
    local i ch in_q count
    in_q=0
    count=0

    # Reject a standalone semicolon 
    if [ "$text" = ";" ]; then
        REPL_ERROR="Empty statement."
        return 1
    fi

    i=0
    while [ $i -lt ${#text} ]
    do
        ch="${text:$i:1}"
        if [ "$ch" = "'" ]; then
            toggle_quote
        # Count semicolons that appear outside single quotes
        elif [ $in_q -eq 0 ] && [ "$ch" = ";" ]; then
            ((count++))
        fi
        ((i++))
    done

    # Verifying that statement ends with a semicolon 
    if [[ "$text" != *";" ]] || [ $count -ne 1 ]; then
        REPL_ERROR="Only one statement at a time, ending with a single ';'."
        return 1
    fi
    return 0
}

# Function for the main interactive REPL loop
function start_repl {
    local rc

    # Disable filename tab-completion 
    bind 'set disable-completion on' 2>/dev/null
    # Bind the Tab key to insert a literal tab instead of triggering completion
    bind '"\t": self-insert' 2>/dev/null
    # Disable bracketed paste mode so pasted text has no extra escape codes
    bind 'set enable-bracketed-paste off' 2>/dev/null

    # Instructions printed
    cat <<'EOF'
              _    _      _                          
             | |  | |    | |                         
             | |  | | ___| | ___ ___  _ __ ___   ___ 
             | |/\| |/ _ \ |/ __/ _ \| '_ ` _ \ / _ \
             \  /\  /  __/ | (_| (_) | | | | | |  __/
              \/  \/ \___|_|\___\___/|_| |_| |_|\___|

                             _        
                            | |       
                            | |_ ___  
                            | __/ _ \ 
                            | || (_) |
                             \__\___/ 

     ______            ___  _         _       _____  _____ _        _    
     |  _  \          / _ \| |       | |     /  ___||  _  | |      | |
     | | | |___  ___ / /_\ \ |__   __| | ___ \ `--. | | | | |      | |
     | | | / _ \/ __||  _  | '_ \ / _` |/ _ \ `--. \| | | | |      | |
     | |/ / (_) \__ \| | | | |_) | (_| | (_) /\__/ /\ \/' / |____  |_|
     |___/ \___/|___/\_| |_/_.__/ \__,_|\___/\____/  \_/\_\_____/  (_)
                                                                                                  
    
Enter your statement, end with ';' and press Enter (exit or Ctrl+D to quit, \c to cancel, \? for guide)
EOF

    # Keep running until exiting
    while true
    do
        read_statement
        rc=$?

        case "$rc" in
            # 0 means a complete statement is ready so processing is continued
            0)
                ;;
            # 2 means cancelled (\c) so skip to next iteration
            2)
                continue
                ;;
            # Any other code (such as 1 for exit/Ctrl+D) 
            *)
                echo "Bye."
                return 0
                ;;
        esac

        flatten_statement "$STATEMENT_RAW"

        if [ $? -ne 0 ]; then
            show_error "$REPL_ERROR"
            continue
        fi

        check_single_statement "$FLAT_STATEMENT"
        if [ $? -ne 0 ]; then
            show_error "$REPL_ERROR"
            continue
        fi

        trim "${FLAT_STATEMENT:0:-1}"
        
        parse_statement "$TRIMMED"      # this goes to the parser.sh file 
        if [ $? -ne 0 ]; then
            continue
        fi

        execute_statement               # this goes to the executor.sh file
    done
}