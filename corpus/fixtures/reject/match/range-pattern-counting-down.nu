# A range whose step counts down is no range: as a match pattern, which nu evaluates while
# parsing, it is an error (outside a pattern it is a warning until it runs).
match 1 { 5..4..1 => 1 }
