# A parameter or flag can have at most one default value.
def f [x = a = 1, --n = 1 = 2] { $x }
