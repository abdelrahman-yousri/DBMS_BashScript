#!/usr/bin/bash



PROMPT_MAIN="sql>> "      # This prints every time a new statment is entered

PROMPT_CONT="   -> "      # for continuation of statment

PROMPT=""                 # Holds the active prompt chosen by show_prompt function

STATEMENT_RAW=""          # Holds the multiline statment

FLAT_STATEMENT=""         # Holds the flattened statemnt

REPL_ERROR=""             # Hold error messages produced inside REPL functions   


# Check if show_error is not already defined as a function
if [ ! "$(type -t show_error)" = "function" ]; then
    function show_error {
        echo "ERROR: $1" >&2
    }

fi

# Function that shows the prompt whether the main or the continuation prompt 
function show_prompt {
    if [ "$1" = "cont" ]; then
        PROMPT="$PROMPT_CONT"
    else
        PROMPT="$PROMPT_MAIN"
    fi
}

# Define handle_exit to check if the first line asks to quit the REPL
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

# Define statement_is_complete to check for balanced single quotes and a trailing ';'
function statement_is_complete {
    local text="$1"
    # Declare loop index, current character, and quote-state flag
    local i ch in_q
    # Start outside single quotes (0 = outside, 1 = inside)
    in_q=0

    i=0
    while [ $i -lt ${#text} ]
    do
        ch="${text:$i:1}"
        if [ "$ch" = "'" ]; then
            # If currently outside single quotes, switch to inside
            if [ $in_q -eq 0 ]; then
                in_q=1
            # Otherwise switch back to outside 
            else
                in_q=0
            fi
        fi
        ((i++))
    done

    # If in_q is still 1, a single quote was left unclosed, so return 1 which will be error
    if [ $in_q -ne 0 ]; then
        return 1
    fi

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

        # If read hit Ctrl+D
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
            # If the line is blank after trimming, skip it and prompt again
            if [ -z "$TRIMMED" ]; then
                continue
            fi
            # If the first line is an exit/quit command, return 1 to leave
            if handle_exit "$line"; then
                return 1
            fi
        fi

        STATEMENT_RAW+="$line"$'\n' # appending lines

        # Check if the accumulated statement now ends with ';' and has closed quotes
        if statement_is_complete "$STATEMENT_RAW"; then
            return 0
        fi

        show_prompt cont
    done
}

# function to collapse whitespace outside single quotes into single spaces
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
            if [ $in_q -eq 0 ]; then
                in_q=1
            else
                in_q=0
            fi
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
+                *)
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

# Define check_single_statement to verify there is one statement ending with ';'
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
            if [ $in_q -eq 0 ]; then
                in_q=1
            else
                in_q=0
            fi
        # Count semicolons that appear outside single quotes
        elif [ $in_q -eq 0 ] && [ "$ch" = ";" ]; then
            ((count++))
        fi
        ((i++))
    done

    # Verifying that statement ends with a semicolon 
    if [[ "$text" = *";" ]]; then
        if [ $count -ne 1 ]; then
            REPL_ERROR="Only one statement at a time, ending with a single ';'."
            return 1
        fi
    else
        REPL_ERROR="Only one statement at a time, ending with a single ';'."
        return 1
    fi
    return 0
}

# function for the main interactive REPL loop
function start_repl {
    local body

    # Disable filename tab-completion 
    bind 'set disable-completion on' 2>/dev/null
    # Bind the Tab key to insert a literal tab instead of triggering completion
    bind '"\t": self-insert' 2>/dev/null
    # Disable bracketed paste mode so pasted text has no extra escape codes
    bind 'set enable-bracketed-paste off' 2>/dev/null

    # Instructions printed
    echo "Enter your statement, end with ';' and press Enter (exit or Ctrl+D to quit, \\c to cancel)"

    # keep running until exiting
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

        body="${FLAT_STATEMENT%;}"
        trim "$body"
        body="$TRIMMED"

        echo "Statement: $body"

        parse_statement "$body"      # this goes to the parser.sh file 
        if [ $? -ne 0 ]; then
            show_error "$PARSE_ERROR"
            continue
        fi

        if [ "$(type -t execute_statement)" = "function" ]; then
            execute_statement
        else
            print_parsed    # printing for testing phase but not yet.      
        fi
    done
}