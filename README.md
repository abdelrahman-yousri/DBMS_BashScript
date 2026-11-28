# DBMS_BashScript
Designing the DBMS totally with bash script




# Project Skeleton

DBMS_Bashscript/
├── dbms.sh                 # entry point: sources everything, starts REPL
├── lib/
│   ├── repl.sh             # prompt loop, reads until ';', prints results
│   ├── parser.sh           # classifies statement, extracts parts
│   ├── executor.sh         # dispatches parsed command to handlers
│   ├── db_ops.sh           # create/list/use/drop database
│   ├── table_ops.sh        # create/list/drop table
│   ├── dml_ops.sh          # insert/select/update/delete
│   ├── validator.sh        # name, datatype, PK, column existence checks
│   ├── storage.sh          # low-level read/write of meta and data files
│   └── printer.sh          # formats result rows for the terminal
└── databases/              # created at runtime, relative to the script's location
    └── <db_name>/
        ├── <table>.meta
        └── <table>.data