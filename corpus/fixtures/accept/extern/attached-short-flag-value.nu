# A known external reads a short flag's value from the rest of its word, as getopt does.
extern make [-j: int, -k]
make -j8
make -kj8
extern cargo [-Z: string, ...rest]
cargo -Zscript x
