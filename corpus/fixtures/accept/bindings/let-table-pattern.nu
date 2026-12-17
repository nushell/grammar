# A table is a list of records, so a table with one row takes a record pattern in a list.
let [{$user, $host}] = "alice@example.com" | parse "{user}@{host}"; $host
