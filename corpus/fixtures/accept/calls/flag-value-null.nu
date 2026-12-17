# `null` passes for a flag's value, whatever its type, as if the flag were left out.
def g [--x: int = 5, --s] { $x }
g --x=null
g --x null
g --s=null
