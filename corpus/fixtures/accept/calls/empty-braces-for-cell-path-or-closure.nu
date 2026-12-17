# `{}` is no cell path, so `oneof<cell-path, closure>` takes it as an empty closure.
def foo [--baz: oneof<cell-path, closure>] {}
foo --baz {}
