# The alias ends with a flag that takes a value, so a call to it must give that value:
# whether `--radix` takes one is in the signature of `into int`.
alias h = into int --radix
"ff" | h
