# A quoted key names the field without its quotes.
match {"a b": 1} { {"a b": $x} => $x, _ => 0 }
