# A completer belongs after the whole type: `oneof<string, int>@baz`.
def baz [] { [] }
def f [x: oneof<string@baz>] {}
