# A left side that starts with `[` is a list pattern, so it must end with `]`: `[1].0` is
# unclosed.
mut x = 1; [1].0 = 2
