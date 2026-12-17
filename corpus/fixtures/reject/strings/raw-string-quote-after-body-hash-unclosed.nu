# The closing quote of a raw string is looked for only after its body starts, so the raw part
# of this item is `r#'#a'#` and the `'#` after it opens a quote that never closes.
r#'#a'#'#
