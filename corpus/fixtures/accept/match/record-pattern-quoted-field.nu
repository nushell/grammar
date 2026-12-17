# A quoted field name is unquoted, as a record key is: this arm matches the field `a`.
match {a: 1} { {"a": $x} => $x }
