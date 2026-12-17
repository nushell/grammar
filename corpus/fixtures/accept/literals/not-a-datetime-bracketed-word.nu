# Brackets that hold no time zone make a glob-like string, not a datetime.
echo 2025-03-29[a-z] 2025-03-29T12:33[ab]
