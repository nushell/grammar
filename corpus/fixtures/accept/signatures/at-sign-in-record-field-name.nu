# `@` inside the type parameters of a generic type is no completer: here it is part of the
# field name `a@b`.
def foo [x: record<a@b: int>] {}
