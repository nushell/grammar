# `1..=5` lexes as `1..`, `=`, `5` in a signature: a second default value, which is an error.
def f [x = 1..=5] { $x }
