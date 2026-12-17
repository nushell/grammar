# A left side that starts with `{` is a record pattern, so it must end with `}`: `{a: 1}.a` is
# unclosed.
mut x = 1; {a: 1}.a = 2
