# After `not`, `if` and `match` take the rest of the expression.
not if true { false } else { true }
true and not match 1 { _ => true }
2 * 3 + if true { 1 } else { 2 }
