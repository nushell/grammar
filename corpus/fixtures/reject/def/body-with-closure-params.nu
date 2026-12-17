# A def takes its parameters from its `[...]` list, so closure parameters on its body are an
# error.
def foo [] {|x| }
