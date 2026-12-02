# DBMS_BashScript
Designing the DBMS totally with bash script



## Project Structure

```text
project/
├── dbms.sh                # entry point: defines trim, sources lib/, starts the REPL
├── lib/
│   ├── repl.sh            # prompt loop, reads until ';', flattens, prints errors
│   ├── parser.sh          # classifies the statement, fills the PARSED_* variables
│   ├── executor.sh        # dispatches to the handler for PARSED_TYPE, no checks
│   ├── db_ops.sh          # create / list / use / drop database, with its checks
│   ├── table_ops.sh       # create / list / drop table, with its checks
│   ├── dml_ops.sh         # insert / select / update / delete, with their checks
│   ├── storage.sh         # low-level read/write of meta and data files
│   └── printer.sh         # zenity: --list table for SELECT results only
└── databases/             # created at runtime, in the folder you run it from
    └── <db_name>/
        ├── <table>.meta   # column names, datatypes (int, varchar), primary key
        └── <table>.data   # rows, one per line, fields separated by |
```

## Files at a Glance

| File | Responsibility |
|------|----------------|
| `dbms.sh` | Locates its own directory, sources `lib/`, starts the REPL |
| `repl.sh` | Reads input until `;`, flattens it to one line |
| `parser.sh` | Parses the text into a command type plus parameters |
| `executor.sh` | runs the matching operation |
| `db_ops.sh` | Database-level operations (folders) |
| `table_ops.sh` | Table structure (`.meta` and `.data` files) |
| `dml_ops.sh` | Row operations |
| `storage.sh` | The only file that reads or writes the disk |
| `printer.sh` | SELECT results through zenity |

> **Requirement:** `zenity` must be installed before running the program.