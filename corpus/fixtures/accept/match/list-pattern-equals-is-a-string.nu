# In a match arm `=` in a list pattern is the string "=", not a default.
match [a = b] { [$k, =, $v] => $k, _ => 0 }
