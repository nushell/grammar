match [] { [$a?] => $a, [_?] => 1 }
match 1 { $x? => $x }
match 1 { foo? => 1 }
