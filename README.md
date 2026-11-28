# DBMS_BashScript
Designing the DBMS totally with bash script



## Project Structure

```text
project/
├── dbms.sh                # entry point: sources everything, starts the REPL
├── lib/
│   ├── repl.sh            # prompt loop, reads until ';', flattens the statement
│   ├── parser.sh          # classifies the statement, extracts its parts
│   ├── executor.sh        # validates, then dispatches to the handlers
│   ├── db_ops.sh          # create / list / use / drop database
│   ├── table_ops.sh       # create / list / drop table
│   ├── dml_ops.sh         # insert / select / update / delete
│   ├── validator.sh       # name, datatype, PK, column existence checks
│   ├── storage.sh         # low-level read/write of meta and data files
│   └── printer.sh         # zenity: --error dialogs, --list tables
└── databases/             # created at runtime, next to the script
    └── <db_name>/
        ├── <table>.meta   # column names, datatypes, primary key
        └── <table>.data   # rows, one per line
```

## Files at a Glance

| File | Responsibility |
|------|----------------|
| `dbms.sh` | Locates its own directory, sources `lib/`, starts the REPL |
| `repl.sh` | Reads input until `;`, flattens it to one line |
| `parser.sh` | Turns the text into a command type plus parameters |
| `executor.sh` | Runs the validator, then calls the matching operation |
| `db_ops.sh` | Database-level operations (folders) |
| `table_ops.sh` | Table structure (`.meta` and `.data` files) |
| `dml_ops.sh` | Row operations |
| `validator.sh` | Answers "is this allowed?" and sets the error message |
| `storage.sh` | The only file that reads or writes the disk |
| `printer.sh` | Shows errors and SELECT results through zenity |

> **Requirement:** `zenity` must be installed before running the program.