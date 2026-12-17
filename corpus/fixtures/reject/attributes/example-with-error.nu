# nu-parser reports an error in an `@example` as a warning, so the command still loads;
# nu-check fails on it.
@example "broken" { 1 + }
def f [] {}
