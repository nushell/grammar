# A cell path on a record passes as a `finally` handler only when its type does: `int` does
# not.
try {} finally {a: 1}.a
