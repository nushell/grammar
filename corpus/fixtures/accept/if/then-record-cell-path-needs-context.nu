# `{a: 1}.a` where a block belongs is a cell path on a record. nu types it from the record
# (`int`), so this is a type error; a member the record does not name (`{a: 1}.b`) is `any`.
if true {a: 1}.a
