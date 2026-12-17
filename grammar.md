# The Nushell grammar, as `nu-parser` parses it

This file is a BNF description of the Nushell language **as accepted by
`nu-parser`** (nushell `main`, commit `24f1ad746`, 2026-12-16; behaviour
checked with a `nu` built from that commit). It exists so that what Nushell
accepts can be checked rule by rule instead of asserted. Every rule was derived
by reading nu-parser's source, and its `; nu:` line names the place there that
decides it. Most of those lines cite the line numbers of commit `d7cb4e589`
(2026-09-23); the rules added on 2026-09-26 cite commit `7de074cfe`, the rules
revised in October 2026 cite code as of commit `706259d6f` (2026-10-25), and the
rules revised in December 2026 cite code as of commit `24f1ad746` (where such a
revision only adds to an older rule, its citation names that commit). Every cited
file and function exists in nushell `main`.

Nushell has no official grammar; the language is whatever `nu-parser` accepts.
Much of nu-parser is *shape directed*: the syntax of an argument position is the
`SyntaxShape` of the command's signature (`if`'s `else` branch is
`Keyword("else", OneOf[Block, Expression])`). This grammar therefore has two
kinds of rules: purely syntactic ones (decidable from the text alone) and
shape-directed ones, which need a command's signature, declarations, constant
evaluation, types or files. Section 8 lists the shape-directed rules and what
nu-parser needs for each; section 9 lists inputs for which that information, not
the text, decides what nu-parser does.

The grammar is validated against nu-parser by the corpus in this repository
(section 10): nu-parser parses every input of the corpus, and its verdicts are
compared with the recorded ones.

## 0. Notation and reading the annotations

```ebnf
<name> ::= alt1 | alt2      a rule; terminals are in double quotes
[ x ]                       optional
{ x }                       zero or more
( x )                       grouping
1*x                         one or more; N*x exactly N
x - y                       x except y (ISO 14977 exception; used for name restrictions)
<words with spaces>         a class described in words, not a nonterminal
; ...                       a comment; prose describes character classes
                            and side conditions the notation cannot express
; nu: file.rs:line          where nu-parser decides the rule
                            (crates/nu-parser/src/ unless another crate is named)
```

Two facts about nu-parser shape everything below and are easy to forget:

1. **Items, not characters, are the unit.** The lexer splits source into
   *items*: maximal runs of non-whitespace text in which quotes and brackets
   balance. `[1 2 3]`, `{a: 1}`, `$x.a.0` and `foo(1 + 1)bar` are each one item.
   `1+1` is a bare word; `1 + 1` is three items and a math expression. Every
   value rule in section 5 describes the text of exactly one item. Bracketed
   items are re-lexed from their interior with construct-specific options
   (section 1.4).
2. **Speculation order is grammar.** Where nu-parser tries parsers in sequence
   (`1kb` is a filesize before it could be a string; `0x[zz]` is an error and
   never a string), the order is stated, because it decides what the text means.

## 1. Lexical layer

### 1.1 Layout

```ebnf
<source-file>     ::= [ <shebang> ] <token-stream>
; a leading "#!" line is an ordinary comment to the lexer; the lite parse (2)
; groups the token stream into <block-tokens>
; nu: lex.rs:1075 (comment at token start)
; A UTF-8 byte-order mark at the start of a whole file is skipped before the shebang is
; looked for (nu's lex_file); the file's contents keep it, so spans into the file don't move.

<whitespace>      ::= " " | "\t" | <carriage-return> | <additional-whitespace>
; <additional-whitespace> depends on the construct being lexed (1.4)
; nu: lex.rs:1100 (skipped between tokens), lex.rs:63 (terminates an item)

<carriage-return> ::= "\r"
; ignored between tokens; inside an item it terminates the item like whitespace
; nu: lex.rs:1062, lex.rs:63

<eol>             ::= "\n"
; an Eol token, unless "\n" is additional whitespace for the construct
; nu: lex.rs:1065

<comment>         ::= "#" { <any byte except "\n"> }
; At a token boundary "#" always starts a comment running to "\n" (a "\r" directly
; before the "\n" ends it too: it is not part of the comment, so a CRLF file's doc
; comments carry no "\r"). Inside an item "#" starts a comment only when
; the previous byte of the item is an ASCII byte that is whitespace for Rust's
; char::is_whitespace (space, tab, "\n", "\r", form feed and vertical tab) or there
; is none: `a#b` and `[a]#b` are not comments. A comment inside brackets ends at "\n"/"\r" and the
; item continues. Comments are dropped when the construct lexes with skip_comment.
; nu: lex.rs:1446-1480 (the "\r": 1454), 674-680
```

### 1.2 Tokens

```ebnf
<token-stream>    ::= { <token> }
<token>           ::= <item> | <pipe> | <pipe-pipe> | <semicolon> | <eol>
                    | <comment> | <assignment-op> | <redirection-op>
                    | <bashism>                      ; always an error
; nu: lex.rs:963 lex_internal, lex.rs:10 TokenContents

<pipe>            ::= "|"
; A "|" directly after an <eol> token replaces that Eol (line continuation), and
; ([Eol] Comment) pairs directly before it lose their Eol too, so `a\n# c\n| b` is
; one pipeline. Exactly ONE Eol is absorbed: `a\n\n| b` keeps an Eol (see
; <pipe-continuation>, 2).
; nu: lex.rs:1005-1031

<pipe-pipe>       ::= "||"
; an error (ShellOrOr) everywhere except as empty closure parameters
; nu: lex.rs:991-1001, lite_parser.rs:295,361

<semicolon>       ::= ";"
; ";" directly after "|" is an error
; nu: lex.rs:1047-1050

<assignment-op>   ::= "=" | "+=" | "-=" | "*=" | "/=" | "++="
; an item whose whole text is one of these
; nu: lex.rs:82, 733

<redirection-op>  ::= <out-redirect> | <err-redirect> | <out-err-redirect>
                    | <err-pipe> | <out-err-pipe>
<out-redirect>    ::= "o>" | "out>" | "o>>" | "out>>"
<err-redirect>    ::= "e>" | "err>" | "e>>" | "err>>"
<out-err-redirect> ::= "o+e>" | "e+o>" | "out+err>" | "err+out>"
                    | "o+e>>" | "e+o>>" | "out+err>>" | "err+out>>"
<err-pipe>        ::= "e>|" | "err>|"
<out-err-pipe>    ::= "o+e>|" | "e+o>|" | "out+err>|" | "err+out>|"
; an item whose whole text is one of these. The trailing "|" of the ">|" forms is
; glued on only when the text before it is one of "o>" "out>" "e>" "err>" "o+e>"
; "e+o>" "out+err>" "err+out>"; otherwise "|" ends the item.
; Inside a list or table literal, which nu lexes in list mode (1.4), none of these
; texts is a token: each is an item like any word (`[o> e>|]` holds two strings).
; nu: lex.rs:989-1062 (list mode: 989), 857, 1501

<bashism>         ::= "o>|" | "out>|" | "&&" | "2>" | "2>&1"
; items with exactly these texts are errors with a hint; nu reports the error and
; keeps parsing them as "|" / "e>" / "|". In list mode (1.4) all but "&&" are items.
; nu: lex.rs:1004, 1039-1062 (list mode: 989)
```

### 1.3 Items

```ebnf
<item>            ::= 1*<item-part>
<item-part>       ::= <plain-byte> | <quoted-run> | <interp-quoted-run> | <raw-string> | <bracketed-run>
; An item runs until, at bracket depth zero, a terminator byte is met: " " "\t"
; "\n" "\r" "|" ";" or any byte in the construct's additional whitespace or
; special tokens (1.4). Quotes and brackets suspend termination. An empty item is
; UnexpectedEof("command"). A special byte at the START of an item is an item of
; its own (":" in record keys, "." in cell paths).
; nu: lex.rs:182 lex_item, lex.rs:63, lex.rs:721

<plain-byte>      ::= any byte that is not a terminator, not "'" "\"" "`", not
                      "[" "{" "(" "]" "}" ")", not "r" followed by "#", and
                      (only in signature mode) not "<" or ">"
; "#" is a plain byte unless it starts a comment (1.1)

<quoted-run>      ::= "\"" { <dq-byte> } "\""
                    | "'"  { <byte except "'"> } "'"
                    | "`"  { <byte except "`"> } "`"
<dq-byte>         ::= "\\" <any byte> | <byte except "\"" and "\\">
; Escapes exist only inside double quotes. Newlines are ordinary bytes inside
; quotes. An unclosed quote is Unclosed. A quote may start mid-item (`foo"bar baz"`)
; and the item continues after the closing quote (`"a"b` is one item; the value
; parser rejects it later, 5.8).
; nu: lex.rs:381, 675

<interp-quoted-run> ::= "$" ( "\"" | "'" ) ... the same quote
; When the byte before the opening quote (within the item) is "$", an unescaped "("
; inside the string opens a subexpression; from there quotes and parens nest via
; interp_subexpr_step until the matching ")", and the string's own quote cannot
; close it. Backtick strings never interpolate. An unclosed "(" is Unclosed(")").
; nu: lex.rs:127 interp_subexpr_step, 417-426, 655

<raw-string>      ::= "r" <hashes> "'" { <any byte> } "'" <hashes>
<hashes>          ::= 1*"#"
; triggered by "r#" at the top state of an item (also inside brackets); the same
; number of "#" must follow the closing "'"; a missing "'" after the hashes is
; Expected("'"); a missing closer is UnexpectedEof. The closing "'" is looked for
; only from the first byte of the body on, so the body may start with "#"
; (`r#'#foo'#`, `r#'## Heading'#`), and the first "'" followed by as many "#"
; closes the raw part: in `r#'#a'#'#` it is `r#'#a'#`, and the `'#` after it opens
; a quote that never closes.
; nu: lex.rs:842, 1071 lex_raw_string (the body's start: 1107-1119)

<bracketed-run>   ::= "[" <nested> "]" | "{" <nested> "}" | "(" <nested> ")"
                    | "<" <nested> ">"          ; only in signature mode
<nested>          ::= { <plain-byte> | <whitespace> | <eol> | <comment>
                      | <quoted-run> | <raw-string> | <bracketed-run> }
; Inside brackets whitespace, newlines, "|", ";" and special tokens are ordinary
; bytes. A closer must match the innermost opener: a mismatched "]" "}" ")" is
; Unbalanced, except that "]" with an EMPTY stack is a plain byte (`a]`); "}" or
; ")" with an empty stack is Unbalanced. In signature mode ">" pops an Angle frame
; and is otherwise a plain byte. An opener still open at the end is Unclosed.
; nu: lex.rs:463-585
```

### 1.4 Re-lexing options per construct

Bracketed items are lexed again from their interior. nu-parser passes
`additional_whitespace`, `special_tokens`, `skip_comment` and `in_signature`:

| construct | additional whitespace | special tokens | comments | nu |
| --- | --- | --- | --- | --- |
| block, file | none | none | kept | parse_block |
| subexpression `( )`, `(...)` cell-path head | `\n\r` | none | kept | parse_paren_expr, parse_full_cell_path |
| list `[ ]` | `\n\r,` | none | kept | parse_list_expression |
| record `{ }` key | `\n\r,` | `:` | kept | parse_record |
| record `{ }` value | `\n\r,` | none | kept | parse_record |
| brace probe (first two tokens of `{ }`) | `\r\n\t` | `:` | skipped | parse_brace_expr |
| signature `[ ]` `( )` `\| \|` | `\n\r` | `:=,` in_signature | kept | parse_signature_helper |
| input/output types | `\n\r,` | none, in_signature | skipped | parse_input_output_types |
| generic type params `< >` | `\n\r` | `:,` | skipped | parse_type_params |
| cell path | `\n\r` | `.?!` | skipped | parse_cell_path |
| match block | ` \r\n,\|` | none | skipped | parse_match_block_expression |
| list pattern | `\n\r,` | none | skipped | parse_list_pattern (then lite-parsed) |
| record pattern | `\n\r,` | `:` | skipped | parse_record_pattern |
| binary literal | `,\r\n` | none | skipped | parse_binary_with_base |
| assignment rhs | none | none | kept | parse_assignment_expression |
| `let x: <type>` items | none | `,` | skipped | parse_var_with_opt_type |

The list and the rows of a table are lexed in *list mode*, in which the redirection
and bashism texts of 1.2 (except `&&`) are items, not tokens (`lex_once.rs:143
lex_list_items`, `lex.rs:989`, commit `24f1ad746`). Every other construct, the list
pattern included, lexes them as tokens.

## 2. Blocks, pipelines and commands (the lite parse)

```ebnf
<block-tokens>    ::= { <separator> } [ <pipeline> { 1*<separator> <pipeline> } ] { <separator> }
; the lite parse of a <token-stream> (1.2)
<separator>       ::= <eol> | <semicolon> | <comment-line>
<comment-line>    ::= <comment> <eol>
; Comment lines directly above a command (no blank line between) are its leading
; comments (a def's documentation); a blank line clears them. A comment after a
; token on the same line is a trailing comment. Empty pipelines are dropped.
; nu: lite_parser.rs:219 lite_parse, 466-487; parse_pipelines.rs:129 parse_block

<pipeline>        ::= <lite-pipeline> | <parsed-pipeline>
; the same text seen as tokens (this section) and after its items are parsed (2.1)
<lite-pipeline>   ::= [ <pipe> ] <command> { <pipe-continuation> <command> }
; A leading "|" yields an empty first command that is dropped (`( | str join)`).
; Two pipes in a row (`a | | b`) likewise drop the empty command.
; nu: lite_parser.rs:451, LitePipeline::push

<pipe-continuation> ::= <pipe> [ <eol> ] { <comment-line> }
; After "|" the next command may start on a later line: the Eol directly after the
; pipe is ignored and ([Comment]+ Eol) pairs are skipped. ONLY ONE blank line is
; tolerated: at a second consecutive Eol the pipeline closes and the next command
; starts a new pipeline (`a |\n\n b` is two pipelines, no error). Symmetrically the
; lexer makes `\n|` a continuation but `\n\n|` keeps one Eol, so `a\n\n| b` is two
; pipelines, the second beginning with a dropped leading pipe. This changes meaning:
; `$x = 5\n\n| 3` leaves `$x = 5` in nu. The two rules add up: after a "|" that ends a
; line, one blank line may stand before a "|" that starts a later one, since the
; pipe's Eol is ignored and the lexer turns the other into the leading "|", so
; `a |\n\n| b` is ONE pipeline (comment lines may stand on either side of the blank
; line), while `a |\n\n\n| b` is two.
; nu: lite_parser.rs:198, 460; lex.rs:1005-1031

; The trailing-pipe rule: a BLOCK whose last non-comment token is "|" (skipping ([Comment]+ Eol) pairs
; from the end) is UnexpectedEof("pipeline missing end"), whatever absorbed the
; pipe. So `ls |`, `ls | # c`, `ls |\n# c` (no final newline) and `alias x = ls |`
; are errors; `ls |\n`, `ls |\n\n`, `ls | # c\n` and `ls |\n# c\n` are not.
; nu: lite_parser.rs:509

<command>         ::= [ <attribute-lines> ] <command-body>
<command-body>    ::= <item> { <item> | <redirection> } [ <assignment-tail> ]
                    | <item> { <item> } <pipe-redirection>
; Items after a file redirection are still part of the command (`^echo x o> f extra`
; parses). A command with no items but a redirection is UnexpectedRedirection.
; nu: lite_parser.rs:365-450, 77, 89

<redirection>     ::= ( <out-redirect> | <err-redirect> | <out-err-redirect> ) <item>
; The target must be the very next token and must be an <item>; anything else
; (pipe, Eol, ";", another redirection, "=", "||", comment, end of input) is
; Expected("redirection target"). The target item is parsed as a value (shape Any).
; An Eol there ends nu's command but not its pipeline: an item first on the next line
; is the pipeline's next command (`ls o>\ndef f [] {}`: a `def` in a pipeline, no
; definition), which the predeclaration follows.
; Combinations: the first redirection of any kind is Single; Stdout then Stderr or
; Stderr then Stdout is Separate; any other second, or any third, is
; MultipleRedirections.
; nu: lite_parser.rs:293-358, 497, 83 try_add_redirection; parse_pipelines.rs:26

<pipe-redirection> ::= <err-pipe> | <out-err-pipe>
; ends the command like "|" (it becomes the pipe of the next element) and records a
; Pipe target for stderr or both; same combination rules (`o> a e>| next` is
; Separate{out: File, err: Pipe}). Unlike "|" it does not keep the command open
; across the end of its line: after an "e>|" that ends a line the pipeline goes on
; only through a "|" that starts a later line, after comment lines but no blank
; line (`a e>|\nb` is two pipelines, `a e>|\n# c\n| b` one)
; nu: lite_parser.rs:427-450; lex.rs:1005-1031

<assignment-tail> ::= <assignment-op> { <item> | <pipe> | <pipe-pipe> | <redirection-op> | <comment> }
; From the first <assignment-op> token to the end of the line everything, pipes and
; redirections included, belongs to the command; the line continues after a
; trailing "|" or before a leading "|" exactly as in <pipe-continuation> (one Eol).
; ";" ends the assignment. The tail is re-lexed and parsed as a block (3.3).
; nu: lite_parser.rs:259-291, 392-400

<attribute-lines> ::= 1*<attribute-line>
<attribute-line>  ::= "@" <item-rest> { <item> | <pipe> | <pipe-pipe> | <redirection-op> | <assignment-op> } ( <eol> | <semicolon> )
; An item starting with "@" enters attribute mode ONLY when the previous token is
; Eol or ";" (at the start of a pipeline, or of a line inside one); `echo 1 | @foo`
; is a call to `@foo`. Inside an attribute line every token up to the Eol/";" is
; part of the attribute: pipes and redirections are NOT lite errors, they reach the
; attribute's argument parser as words, and a "|" that starts the next line
; continues the line (the lexer turns the Eol before it into it: `@a x\n| y` gives
; `@a` the words `x`, "|" and `y`). The definition must start on the very next line
; or after the ";": a blank line or a comment line between attributes and definition
; closes the command and the attributes then lack a definition (6.7). In a pipeline
; of several commands the attribute lines are items of their element, the first of
; them its head (`ls |\n@a x\ndef f [] {}` calls `@a`).
; One blank line, then any comment lines, then a line starting with "|" is the
; exception: the lexer turns the end of line before the "|" into it, which leaves the
; attribute line ended by the Eol before the blank line, and the "|" continues the
; pipeline the attribute lines start with no command of their own (`@a x`, a blank
; line, `| y` pipes an external `@a x` into `y`). The same holds for a "|" line right
; after an attribute line ended by ";" (`@a x;`, `| y`). A comment line before the
; blank line, a second blank line, or a blank line after the ";" ends the statement.
; nu: lex.rs lex_internal (an Eol before "|" becomes it); lite_parser.rs:239-257,
;     379-383, 455-469; parse_pipelines.rs parse_pipeline_element
```

### 2.1 Which parser sees a command

```ebnf
<parsed-pipeline> ::= <single-command-pipeline> | <multi-command-pipeline>
; nu: parse_pipelines.rs:87 parse_pipeline

<single-command-pipeline> ::= <keyword-statement> | <pipeline-element>
; A pipeline with exactly one command goes through parse_builtin_commands: its first
; item (after any attribute lines) is matched against the keyword table:
;   def, extern, export, export-env, @attributes, let, const, mut, for, alias,
;   module, use, overlay, source, source-env, run, hide, where, plugin use
; Before the table, if the first item is not math-expression-like, not an
; unaliasable keyword and names an ALIAS in scope, the alias is expanded (this needs
; the alias declarations).
; if/match/while/loop/try/return/break/continue are ordinary declared commands whose
; signatures use keyword and block shapes; nu parses them with parse_call.
; nu: parse_expressions.rs:1723 parse_builtin_commands, 1729-1873

<multi-command-pipeline> ::= <pipeline-element> { <pipeline-element> }
; Every element is parsed with parse_expression (3.1); the keyword table is NOT
; consulted. Elements after the first that mention `$in` are wrapped in `collect`
; (semantic).
; nu: parse_pipelines.rs:50
```

## 3. Expressions

### 3.1 Expression dispatch (`parse_expression`)

```ebnf
<pipeline-element> ::= { <env-shorthand> } <element-body>
; nu: parse_expressions.rs:1531 parse_expression

<env-shorthand>   ::= <env-name> "=" [ <env-value> ]
<env-name>        ::= ( "_" | <ascii-letter> ) { "_" | <ascii-letter> | <ascii-digit> }
<env-value>       ::= "$" ...              ; parse_dollar_expr, shape Any
                    | <strict-string>      ; a fully single/double-quoted string
                                           ; (also $"..."), or a bare word with no
                                           ; space (`FOO=(1 + 1)`, `FOO=[1 2]`,
                                           ; a backtick string, an unclosed `r#`
                                           ; are not)
; The item is split at its FIRST "=". An item that fails these rules ends the
; shorthand prefix and starts the command. If every item is shorthand the element
; is UnknownCommand (`FOO=1` alone), and nu makes the element garbage. Becomes
; `with-env {..} { <element-body> }`.
; nu: parse_expressions.rs:96, 1540-1580; parse_literals.rs:1981 parse_string_strict

<element-body>    ::= <assignment>              ; if ANY remaining item is an <assignment-op>
                                                ; (not for a statement starting with overlay,
                                                ; source, source-env, run, hide, where or
                                                ; plugin use: nu reads those by keyword first)
                    | <math-expression>         ; if the first item is math-expression-like
                    | <statement-in-pipeline-error>
                    | <where-expr> | <run-expr>
                    | <call>
; The head classification applies to the first item after the shorthand:
;   def extern for module use source alias export export-env hide -> BuiltinCommandInPipeline
;   const mut                                    -> AssignInPipeline
;   overlay (unless the 2nd item is "list")      -> BuiltinCommandInPipeline
;   plugin (when the 2nd item is "use")          -> BuiltinCommandInPipeline
;   where                                        -> parse_where_expr (7.7)
;   run                                          -> parse_run_expr
;   anything else                                -> parse_call (4)
; parse_expression is used for (a) every element of a multi-command pipeline,
; (b) a single command whose head is not a keyword, and (c) the command after env
; shorthand, so the statement keywords are rejected in all three positions:
; `ls | hide ls`, `hide ls | length`, `FOO=1 def x [] {}`. `let` is NOT in the
; list: `ls | let x = 1` fails as an assignment (AssignmentRequiresVar) and
; `ls | let x` is a call to `let`.
; nu: parse_expressions.rs:1587-1680
; nu reports BuiltinCommandInPipeline (AssignInPipeline for const/mut) at the element's first
; item (the shorthand's when there is one) and goes on, reading the statement as a call
; (parse_call). An element with an assignment operator is an assignment (nu's assignment test
; comes first), whose left side is read so; a left side that is no variable is reported and the
; assignment kept. A `while` or `loop` in a longer pipeline is reported by parse_pipeline
; before it parses the elements.

; An item is math-expression-like when it is one of:
;   "true" | "false" | "null" | "not" | "if" | "match"
;   | "r#" ...
;   | ( "(" | "{" | "[" | "$" | "\"" | "'" | "-" ) ...
;   | <number> | <filesize> | <duration> | <datetime>
;   | <binary-literal>                 ; even one with invalid digits
;   | <range>                          ; whose bounds parse: a `$` bound names a
;                                      ; variable and a valid cell path on it, or
;                                      ; is a cell-path literal (`1..$.a`), and a
;                                      ; "next" bound is not empty, a record or raw
;                                      ; string bound has nothing after it but a cell
;                                      ; path (a raw string: nothing), and a cell path
;                                      ; after a subexpression is valid (other text
;                                      ; makes a bare interpolation, `5..(1)x`), so
;                                      ; `..$`, `..$x.c!!`, `1....5`, `5..{a: 1}b`,
;                                      ; `5..r#'a'#b` and `5..(1)!` are external commands
; the literal probes are the section 5 parsers run speculatively
; nu: parse_expressions.rs:38 is_math_expression_like
```

### 3.2 Math expressions and operators

```ebnf
<math-expression> ::= <keyword-expression>
                    | <operand> { <operator> <operand-or-keyword> }
<keyword-expression> ::= <if> | <match>                 ; (6.6)
; a leading "if"/"match" hands ALL remaining items to parse_call (6.6); alone it
; is Expected("expression")
<operand>         ::= <value>
                    | "not" <negated>
<negated>         ::= <operand-or-keyword> { <tight-operator> <operand-or-keyword> }
; "not" negates everything up to the next operator that binds looser than it
; (precedence 55: "and", "xor", "or") or the end: `not $a == $b` is
; `not ($a == $b)`, `not $a and $b` is `(not $a) and $b`. An "if" or "match" right
; after "not" takes all remaining items, as after an operator (`not if c {false} else
; {true}`). "not" may repeat; "not" with nothing after it is Expected("expression")
<tight-operator>  ::= <operator>                       ; precedence above 55
<operand-or-keyword> ::= <operand>
                    | <if> | <match>                   ; takes all remaining items
; An operator with no operand after it is IncompleteMathExpression.
; Folding: a stack that grows while precedence rises and collapses while it falls
; or stays level; "**" never collapses on equal precedence (right associative);
; every other operator is left associative. An "if" or "match" operand ends the
; expression, but the stack still collapses before it, so `2 * 3 + if c {1} else
; {2}` is `(2 * 3) + (if ...)` and `10 - 3 - if ...` is `(10 - 3) - (if ...)`.
; nu: parse_expressions.rs:1619 parse_math_expression (if/match: 1689-1697),
;     1555 parse_math_operand (1585 operand_end)

<operator>        ::= "==" | "!=" | "<" | "<=" | ">" | ">="
                    | "=~" | "like" | "!~" | "not-like"
                    | "in" | "not-in" | "has" | "not-has"
                    | "starts-with" | "not-starts-with" | "ends-with" | "not-ends-with"
                    | "older-than" | "newer-than"
                    | "+" | "-" | "*" | "/" | "//" | "mod" | "**" | "++"
                    | "bit-or" | "bit-xor" | "bit-and" | "bit-shl" | "bit-shr"
                    | "and" | "or" | "xor"
; Recognised-but-rejected with a hint (UnknownOperator): "^" "pow" "is" "==="
; "contains" "%" "&" "<<" ">>" "bits-and" "bits-xor" "bits-or" "bits-shl"
; "bits-shr"; an <assignment-op> here is Expected("a non-assignment operator").
; nu reports an unknown operator (or a non-operator item, Expected("operator")) and goes
; on with the expression.
; nu: parse_expressions.rs:1152 parse_operator
```

Precedence (nu-protocol `ast/operator.rs:256`; higher binds tighter):

| prec | operators | assoc |
| --- | --- | --- |
| 100 | `**` | right |
| 95 | `*` `/` `mod` `//` | left |
| 90 | `+` `-` | left |
| 85 | `bit-shl` `bit-shr` | left |
| 80 | `==` `!=` `<` `<=` `>` `>=` `=~` `like` `!~` `not-like` `in` `not-in` `has` `not-has` `starts-with` `not-starts-with` `ends-with` `not-ends-with` `older-than` `newer-than` `++` | left |
| 75 | `bit-and` | left |
| 70 | `bit-xor` | left |
| 60 | `bit-or` | left |
| 55 | `not` (a prefix of one operand, no operator) | n/a |
| 50 | `and` | left |
| 45 | `xor` | left |
| 40 | `or` | left |
| 10 | assignment operators (never inside a math expression) | n/a |

### 3.3 Assignment

```ebnf
<assignment>      ::= <assign-lhs> <assignment-op> <assign-rhs>
<assign-lhs>      ::= <assign-pattern>          ; ONE item starting with "[" or "{"
                    | <full-cell-path>          ; re-parsed with parse_expression; must come out a FullCellPath
<assign-pattern>  ::= ( <list-pattern> | <record-pattern> ) [ "?" ]   ; a destructuring pattern (7.6)
<assign-rhs>      ::= <block-tokens>            ; the absorbed tail (2), re-lexed and
                                                ; parsed as a block
; The operator is the FIRST assignment-op item. Empty lhs / rhs are errors.
; A left side of one item that starts with "[" or "{" is a destructuring pattern
; (`[$a, $b] = [$b, $a]`, `{$x, $y} = $point`; with a "?" it is optional:
; `[$x]? = null`): only "=" may assign to it ("Only `=` can assign to a pattern"), and
; it follows the rules of a binding pattern (7.6: no literal, each variable once), so
; `[1] = [2]` and `{a: 1} = {a: 2}` are errors and `[1].0 = 2` and `{a: 1}.a = 2`
; unclosed patterns, while `[] = []` assigns nothing.
; Each of its variables must be an existing `mut` variable (VariableNotFound,
; AssignmentRequiresMutableVar; `$env` is not one) and the value must fit the pattern:
; semantic.
; Any other lhs must parse to a FullCellPath whose head is a mutable Var or `$env`
; (semantic). Any FullCellPath is accepted syntactically (`(1) = 2`); a
; non-FullCellPath (`1 = 2`, `echo a = b`) is AssignmentRequiresVar.
; rhs: an unknown (external) command at the start of the rhs must be written with
; "^" ("External command calls must be explicit in assignments"), which nu reports,
; keeping the assignment; whether the command is unknown needs the declarations.
; nu: parse_expressions.rs:1224 parse_assignment_expression (patterns: 1273-1325, 1367;
;     "^": 1351);
;     parse_patterns.rs:63 parse_assignment_pattern, 405 parse_variable_pattern_helper
```

## 4. Calls

```ebnf
<call>            ::= <external-call> | <sigil-call> | <keyword-command> | <internal-call>
; nu: parse_calls.rs:1588 parse_call

<keyword-command> ::= <if> | <match> | <while> | <loop> | <try> | <return> | <break> | <continue>
; ordinary declared commands whose signatures use keyword and block shapes (6.6);
; nu parses them with parse_call.
; Being parse_call's, the head is the longest known name (<call-head>): a longer
; command name that starts with the keyword is called instead (`def "if ready"`
; makes `if ready { }` a call to it). `where` and the statement keywords go by
; their first word alone, and so do `run` wherever a command is read (`HeadKind::Run`)
; and `source`, `source-env`, `hide` at the start of a statement (`parse_builtin_commands`):
; `run me` runs `me` where `def "run me"` exists; after a `|` or a shorthand,
; `source-env me` calls the longer command.
; nu: nu-cmd-lang core_commands signatures; parse_calls.rs:947 parse_internal_call

<external-call>   ::= "^" <ext-head> { <ext-arg> }
                    | <unknown-head> { <ext-arg> }  ; no "^": a head that names no command
<unknown-head>    ::= <ext-string>
; a bare head that names no declaration (a built-in, keyword or prelude command, or a
; def/extern/alias in scope: <call-head> matched none), or that
; names an alias of an external call: nu's parse_call tries a leading ".." range
; and then calls parse_external_call, so every argument is an <ext-arg> and
; `git log 0b2d1f4..HEAD` is three external strings. Which heads name a declaration
; depends on the commands in scope, so telling this rule from <internal-call> needs them.
; The bare word `else` as such a head is ElseOnNewLine wherever the call is: a
; statement (an "else" on a new line or after ";" belongs to no "if":
; `if c {1}\nelse {2}`), a pipeline element, a subexpression, the right side of an
; assignment or a "let", or an alias target (`ls | else`, `echo (else)`,
; `alias x = else`). nu reports it and goes on with the external call. `^else` is an
; external command, and inside "(" ")" a newline is whitespace, so
; `(if c {1}\nelse {2})` is one `if`.
; nu: parse_calls.rs:2081 parse_call (the fall-through after find_longest_decl;
;     `else`: 2281), 2192 (an alias whose wrapped call is an ExternalCall)
<ext-head>        ::= <var-item> | <paren-item>       ; parsed as an expression
                    | <ext-string>
                    | <the empty string>              ; `^` alone parses, fails at run time
<ext-arg>         ::= "..." ( <bracket-item> | <var-item> | <paren-item> )   ; spread
                    | <var-item> | <paren-item> | <bracket-item> | <brace-item>
                    | <ext-string>
; a "[" argument goes to parse_list_expression alone, which needs the item to END
; with "]": `^cmd [a].x`, `^cmd [a].0`, `^cmd ...[a].x` are Unclosed("]"), while
; `^cmd (ls).name` and `^cmd {a: 1}.a` parse. The same holds after an <unknown-head>
; (`se [a].0`). nu goes on past the error, the argument garbage.
; nu: parse_calls.rs:375 parse_external_call, 347 parse_external_arg, 362;
;     parse_expressions.rs:115 parse_list_expression

<ext-string>      ::= <raw-string>
                    | <bare-glob>                     ; no quote, paren or backtick in it
                    | 1*<segment>
<segment>         ::= <bare-text> | "\"" ... "\"" | "'" ... "'" | "$" <quoted-run>
                    | "`" ... "`" | "(" ... ")"
; Segments are each parsed as a string (5.8) and concatenated: all-literal segments
; give one string (a GlobPattern unless the whole word is quoted), otherwise a
; (Glob)Interpolation. So `--query='a (b)'` keeps its parens literal while
; `--out=(pwd)/x` interpolates. "\" escapes only inside "...".
; nu: parse_calls.rs:125 parse_external_string

<sigil-call>      ::= "%" <builtin-head> <args>              ; `%ls`: forced built-in
                    | "%" " " <builtin-head> <args>          ; `% ls` (two items)
                    | "%" ( <var-item> | <paren-item> ) <args>   ; dynamic head
; "%" with a quoted, list, record, "^" or "%" head is "percent sigil requires a
; built-in command"; a name that is not a built-in is the same error. The
; <builtin-head> is the longest run of words naming a built-in command, visible or
; not (shadowed or hidden): `%ls foo` calls `ls` even where `def "ls foo"` exists,
; and `%my cmd` under `def "my cmd"` is the error at `my`. The <args> read as a
; call to that built-in reads them: `%any $it > 2` takes one row condition.
; After the error nu reads the items after the "%" as an external call
; (parse_external_call: the head an external name, `%^foo` the name `^foo`). After a
; lone "%" nu's head is empty: the external call's head is a point after the "%" and
; every item after it an argument.
; nu: parse_calls.rs:1600-1700 (find_longest_decl_with_command_type)

<internal-call>   ::= <call-head> <args>
<call-head>       ::= <word> { " " <word> }
; the LONGEST run of leading words naming a known declaration (`str trim`,
; `overlay use`, `attr example`); an alias head may be followed by subcommand
; words of the aliased command. A head naming no declaration is an <unknown-head>. A quoted word is never a head (`"ls" -l` is a
; math-expression error) because is_math_expression_like fires on the quote.
; When an alias's call ends with a flag that takes a value and has none (`alias h =
; into int --radix`, `alias j = to json -i`), the first item after the alias's head
; is that value, read with the flag's shape (`"ff" | h 16`); with no item there it is
; MissingFlagParam at the head, and `--help` or the help short flag there asks for
; help instead. Which flags take a value needs the aliased command's signature.
; nu: parse_calls.rs:2374 find_longest_decl_with_prefix; 1306 fill_alias_flag_value

<args>            ::= { <arg> }
<arg>             ::= <long-flag> | <short-flags> | "--" | <spread-arg> | <keyword-arg> | <positional>
; nu: parse_calls.rs:1361 parse_internal_call

<long-flag>       ::= "--" <flag-name> [ "=" <value> ]
                    | "--" <flag-name> <value>      ; when the signature says the flag takes a value
; `--flag=value` on a switch parses value as Boolean; "--" exactly is end of
; options: everything after is positional. Unknown flags are UnknownFlag. An empty value
; (`--flag=`) is nu's value parser's IncompleteParser, which nu goes on past with a
; garbage value. The word `null` is a value of any flag, a switch's too (`--x=null`,
; `--x null`, `-x null`, `--s=null`): where the flag's shape refuses it nu reads it as
; nothing, which leaves the flag unset. The flags of a known external (an `extern`)
; take no such `null`.
; nu: parse_calls.rs:514 parse_long_flag, 478 parse_flag_value, 1478

<short-flags>     ::= "-" 1*<char>
; each char must be a known short flag; only the LAST may take a value, from the next
; item. A known external (an `extern`) reads its flags as getopt does: a flag that
; takes a value may come before the end of the word, whose rest is then its value
; (`-j8`, `-Zscript`, `-kj8`); nu checks that value against the flag's shape unless it
; starts with "$" or "(" (`-jabc` for `-j: int` is "expected int", semantic) and
; passes the word on as written. `-1` / `-1.5` / `-.5` is a negative number instead
; when the current positional's shape is Int/Number/Float, and a range literal
; (`-5..-1`, `-5..`) when it is Range (or a OneOf containing one of those); for any
; other shape it is "doesn't have flag -1" (so `echo -1` and `return -1` are errors in
; nu).
; nu: parse_calls.rs:663 parse_short_flags, 637 is_negative_number_argument;
;     known externals: 1560-1610

<spread-arg>      ::= "..." ( <bracket-item> | <brace-item> | <var-item> | <paren-item> )
; a list spread needs a rest param or --wrapped; a record spread needs at least one
; named flag; a list spread may not skip a required positional (all semantic)
; nu: parse_calls.rs:1266-1400; parse_helpers.rs extract_spread_*

<positional>      ::= <value-of-shape>
; parsed with the SyntaxShape of the next positional in the signature; multi-span
; shapes (MathExpression, RowCondition, Expression, Signature, ExternalSignature,
; Keyword, VarWithOptType, OneOf of those) consume several items; where they end is
; computed from keyword positions and remaining required positionals.
; nu: parse_calls.rs:782 parse_multispan_value, 696 calculate_end_span, 720 parse_oneof

<keyword-arg>     ::= <keyword-word> <value-of-shape>
; SyntaxShape::Keyword(kw, shape): the item must equal kw exactly, then the inner
; shape follows; a missing inner value is KeywordMissingArgument
; nu: parse_calls.rs:864
```

## 5. Values and literals

Each rule describes the text of one item.

### 5.1 Dispatch

```ebnf
<value>           ::= <dollar-expr>            ; item starts with "$"      (5.11)
                    | <paren-expr>             ; item starts with "("      (5.14)
                    | <brace-expr>             ; item starts with "{"      (5.15)
                    | <bracket-expr>           ; item starts with "["      (5.16)
                    | <raw-string>             ; item starts with "r#"     (5.8)
                    | <shaped-value>           ; anything else, by expected shape
; nu: parse_expressions.rs:848 parse_value, 866-891

<bracket-expr>    ::= <list-or-table> [ <cell-path-tail> ]
; only when the expected shape is Any, List, Table, Signature, ExternalSignature,
; Filepath, String, GlobPattern or ExternalArgument; every other shape rejects "["
; nu: parse_expressions.rs:869-885, 950-955

<shaped-value>    ::= <any-value>              ; shape Any
                    | <int>                    ; Int
                    | <float>                  ; Float
                    | <int> | <float>          ; Number (int first)
                    | <duration> | <filesize> | <datetime> | <range> | <binary>
                    | <nothing>                ; Nothing
                    | <bool>                   ; Boolean
                    | <string>                 ; String, Filepath, Directory, GlobPattern:
                                               ; but NOT "true", "false" or "null"
                    | <cell-path-literal-body>  ; CellPath (members without "$.")
                    | <external-arg>           ; ExternalArgument (4)
; Block, Closure and Record shapes are satisfied only by a "{" item.
; Any, Number, Int, Float, Duration and Filesize first try a <negation>.

<negation>        ::= "-" <dollar-expr>      ; not a range: "-$x..5" is one, with a negated bound
                    | "-" <paren-expr>       ; the "(" closes at the end of the item
; the negation of a number, duration or filesize (Expr::UnaryMinus); whether the
; operand's type can be negated is a type check, which needs that type. "-(1)px" and "-(1)+(2)" are
; bare interpolations. A call's argument starting with "-" is read as a flag first, and
; an external command's stays the text it spells.
; nu: parse_expressions.rs parse_negation
; nu: parse_expressions.rs:893-1004

<any-value>       ::= <nothing> | <bool>
                    | <binary>       ; 1st: only "0x["/"0o["/"0b[" prefixes; bad digit = hard error
                    | <range>        ; 2nd: fails softly when not range-shaped
                    | <filesize>     ; 3rd: unit suffix with a bad number = hard error
                    | <duration>     ; 4th: same
                    | <datetime>     ; 5th
                    | <negation>     ; before all: "-$..." or "-(...)" (5.1)
                    | <int>          ; 6th: "0x"/"0o"/"0b" prefix with bad digits, or digits
                                     ;      too many for 64 bits = hard error
                    | <float>        ; 7th
                    | <string>       ; 8th: any remaining text
; "hard error" = not an `Expected` error, so the item is garbage, never a string
; nu: parse_expressions.rs:947-1000
```

### 5.2 Booleans, nothing, numbers

```ebnf
<bool>            ::= "true" | "false"
<nothing>         ::= "null"
; nu: parse_expressions.rs:912-920

<int>             ::= <int-text>                 ; after deleting every "_"
<int-text>        ::= [ "+" | "-" ] ( "0b" 1*<digit-2> | "0o" 1*<digit-8> | "0x" 1*<digit-16>
                                    | 1*<digit-10> )
; radix literals are parsed as u64; unsigned they are reinterpreted
; (0xffffffffffffffff = -1), signed they are a number that must fit
; (-0x8000000000000000 is i64::MIN, +0x8000000000000000 is too large). Decimal must
; fit in i64 ("+7" is fine). Digits too many for 64 bits are the hard error "number too
; large", never a float ("9223372036854775808.0" is one). "_" may appear anywhere
; ("_1", "1_", "0x_f"). A radix prefix followed by anything that is not all digits of
; that radix is the hard error "invalid digits for radix N" (at a pipeline head such a
; word is a command: `0xdump`).
; nu: parse_literals.rs read_int, decode_int, parse_int, strip_underscores

<float>           ::= <float-text>               ; after deleting every "_"
<float-text>      ::= [ "+" | "-" ] ( 1*<digit> [ "." { <digit> } ] | "." 1*<digit> )
                      [ ( "e" | "E" ) [ "+" | "-" ] 1*<digit> ]
                    | [ "+" | "-" ] ( "inf" | "nan" | "NaN" )    ; exactly these spellings
; what Rust's f64::from_str accepts, except its other special spellings ("INF",
; "Infinity", "Nan", "i_n_f"), which are words
; nu: parse_literals.rs read_float, SPECIAL_FLOAT_NAMES, parse_number
```

### 5.3 Filesize and duration

```ebnf
; a unit value is <unit-number> followed by a filesize or duration unit:
<unit-number>     ::= ( <digit> | ( "." | "-" | "+" ) <digit> ) <any-chars>
; the first two bytes gate the attempt; the text before the unit, minus "_", must
; then parse as f64 ("1e3kb", ".5kb", "-3sec", "+5sec", "1_000kb" are fine; "1..2sec"
; is the hard error "value must be a number"); a number ending in "$" is never a unit
; value. The value in bytes or nanoseconds must fit in an i64, else it is the hard
; error "too large" (LiteralTooLarge): an integer is scaled exactly
; (9223372036854775807ns fits), a fraction as an f64 through the next smaller unit.
<filesize>        ::= <unit-number> <filesize-unit>     ; never when the item starts with "0x", "-0x" or "+0x"
<filesize-unit>   ::= "KB" | "MB" | "GB" | "TB" | "PB" | "EB"
                    | "KIB" | "MIB" | "GIB" | "TIB" | "PIB" | "EIB" | "B"
; matched against the ASCII-uppercased item (case-insensitive), in this order
<duration>        ::= <unit-number> <duration-unit>
<duration-unit>   ::= "ns" | "us" | "µs" | "μs" | "ms" | "sec" | "min" | "hr" | "day" | "wk"
; U+00B5 and U+03BC both spell microseconds; units are case-sensitive
; nu: parse_literals.rs parse_unit_value, FILESIZE_UNIT_GROUPS, DURATION_UNIT_GROUPS
```

### 5.4 Datetime

```ebnf
<datetime>        ::= <date> [ <zone> ]                   ; midnight; UTC without a zone
                    | <date> <time-sep> <time> [ <offset> ] [ <zone> ]
                                                          ; UTC without an offset or a zone
<date>            ::= 4*<digit> "-" 2*<digit> "-" 2*<digit>
<time-sep>        ::= "T" | "t"
<time>            ::= 2*<digit> ":" 2*<digit> [ ":" 2*<digit> [ ( "." | "," ) 1*9<digit> ] ]
<offset>          ::= "Z" | "z"
                    | ( "+" | "-" ) 2*<digit> [ ":" 2*<digit> [ ":" 2*<digit> ]
                                              | 2*<digit> [ 2*<digit> ] ]
<zone>            ::= "[" [ "!" ] <zone-name> "]" { "[" <annotation> "]" }
<zone-name>       ::= <an IANA name with a "/", or a name the time zone database has>
                    | ( "+" | "-" ) 2*<digit> [ [ ":" ] 2*<digit> ]
<annotation>      ::= <an RFC 9557 annotation, such as "u-ca=iso8601">
; The item must first be written like a date: <date>, then nothing, "T"/"t" and
; HH ":" MM, or a "[" whose first bracket holds a <zone-name> (or "!" and one) with
; "]" ending the item; a <zone-name> is a name with a "/" (America/New_York, or a
; misspelling of one), a name the database has (UTC, EST) or a sign and two digits.
; jiff's RFC 3339 / RFC 9557 reader, as nu-protocol drives it, then decides: seconds
; and the fraction are optional; a fraction has at most 9 digits (in a list or a
; record, whose items "," separates, a "," fraction ends the item); month 1-12, a day
; valid for that month and year, hour < 24, minute < 60, second <= 60 (60 reads as
; 59); an offset is at most a day from UTC (`+24:00`, not `+24:01`), its minus is
; ASCII ("−", U+2212, makes a string) and its colons are all there or all missing
; ("+05:30:15", "+053015"; "+05:3015" and "+0530:15" make a string). A date with a
; zone is midnight there, a time without an offset the wall-clock time there, and a
; time with an offset (or "Z") that instant, shown in the zone.
; Hard errors (InvalidLiteral: the item is garbage, never a string): a word written
; like a date that names no day (`2023-02-29`, `2024-13-01`, also before a time or a
; zone: `2023-02-29T10:00`, `2024-02-30[UTC]`); a zone name with "/" the database
; lacks (`2025-03-29[Mars/Base]`); an offset that is not the zone's at that instant
; (`2025-03-29T12:33-05:00[America/New_York]`). Anything else that fails is a plain
; string: `2024-01-15T10` and `2024-01-15T1030` (no HH ":" MM), `2024-01-15T25:00`,
; `2025-03-29[a-z]` and `2025-03-29T12:33[ab]` (no zone in the brackets),
; `2024-01-15.log`, `12345-01-01`.
; nu: parse_literals.rs:1618 parse_datetime, 1561 has_date_literal_shape,
;     1585 has_zone_annotation, 1610 is_invalid_date_literal;
;     nu-protocol datetime/parse.rs parse_rfc3339, parse_rfc9557, at_most_a_day
```

### 5.5 Binary

```ebnf
<binary>          ::= <binary-prefix> { <binary-sep> } { 1*<radix-digit> { <binary-sep> } } "]"
<binary-prefix>   ::= "0x[" | "0o[" | "0b["
<binary-sep>      ::= <whitespace> | "," | <eol> | ";" | <comment>
; digit runs are concatenated, left-padded with "0" to a multiple of 2 (hex), 3
; (octal) or 8 (binary) digits, and split into bytes; a chunk that is not a byte
; ("0o[777]", "0x[zz]") is InvalidBinaryString. A "|", redirection or assignment
; token inside is "expected binary".
; nu: parse_literals.rs:26 parse_binary, 41, 118 decode_with_base
```

### 5.6 Strings

```ebnf
<string>          ::= <bare-interpolation>     ; no leading quote and contains "("  (5.7)
                    | <double-quoted> | <single-quoted> | <backtick-quoted>
                    | <raw-string>
                    | <bare-word>
; the empty item is "expected String"
; nu: parse_literals.rs:1944 parse_string, 1288 is_bare_string_interpolation

<bare-word>       ::= 1*<bare-char>
; any byte the lexer lets into an item (1.3) in the current context. Quotes inside a
; bare word are kept literally ("a"b"c" is a"b"c). The value is the text unchanged.
; nu: parse_literals.rs:1898 unescape_unquote_string; parse_helpers.rs:60 trim_quotes

<double-quoted>   ::= "\"" { <dq-char> | <escape> } "\""
; the LAST "\"" of the item must be its final byte ("a"b is ExtraTokens); earlier
; quotes are literal
<single-quoted>   ::= "'" { <byte except "'"> } "'"      ; no escapes; same last-quote rule
<backtick-quoted> ::= "`" { <byte except "`"> } "`"      ; no escapes; NOT checked for
                                                          ; trailing text: `a`b is the
                                                          ; literal string `a`b
; nu: parse_literals.rs:1921 check_string_no_trailing_tokens (only the double and the single quote)

<escape>          ::= "\" ( "\"" | "'" | "\" | "/" | "(" | ")" | "{" | "}" | "$" | "^"
                          | "#" | "|" | "~" | " " | "a" | "b" | "e" | "f" | "n" | "r" | "t" | "0" )
                    | "\x" <hex> <hex>            ; any byte 00-FF; the whole string must
                                                  ; then be valid UTF-8 ("\xC3\xA9" is "é")
                    | "\u{" 1*6<hex> "}"          ; a valid scalar (no surrogates, <= 10FFFF)
; \a=07 \b=08 \e=1b \f=0c; any other "\X" or a trailing "\" is an error
; nu: parse_literals.rs:1737 unescape_string, 1657 parse_hex_escape, 1685 parse_unicode_escape

; <raw-string> and <hashes> are defined with the lexer (1.3): the same "#" count on
; both sides; the body may contain "'" followed by fewer "#". The value is the text
; between the "'" after the opening hashes and the "'" before as many "#" at the end
; of the item, which the lexer may have run past the raw part (1.3): `r#'#foo'#` is
; the string `#foo`, and `r#'a'#'b'#`, whose raw part `r#'a'#` a quoted `'b'` and a
; "#" follow, the string `a'#'b`. An item that doesn't end in the hashes is
; Unbalanced (`r#'a'#b`).
; nu: parse_literals.rs:608 parse_raw_string (commit 24f1ad746)
```

### 5.7 Interpolation

```ebnf
<interpolation>   ::= "$" "\"" { <dq-text> | <interp-expr> } "\""   ; text parts unescaped
                    | "$" "'"  { <sq-text> | <interp-expr> } "'"    ; no escapes
                    | <bare-interpolation>
<bare-interpolation> ::= { <bare-text> | <interp-expr> }             ; the whole item
<interp-expr>     ::= "(" <block-tokens> ")"
; In $"..." a "(" preceded by an ODD number of backslashes is text ("\("); otherwise
; it opens an expression; in $'...' and bare words every "(" opens one. Inside the
; expression quotes and nested parens are tracked as in the lexer, so ")" inside a
; quoted string does not close it. The "( ... )" text is parsed as a subexpression
; head (5.14): it may span lines and hold a whole pipeline; a cell-path tail cannot
; follow it (".a" after ")" is text). The last-quote rule applies to the closer.
; nu: parse_literals.rs:634 parse_string_interpolation, 1288
```

For the Filepath, Directory and GlobPattern shapes the same text yields
`Filepath` / `Directory` / `GlobPattern` (with a `quoted` flag) or, for a bare
interpolation, `StringInterpolation` / `GlobInterpolation`. That distinction is
signature driven: it needs the command's signature
(`; nu: parse_literals.rs:1246 parse_path_like`).

### 5.8 Variables

```ebnf
<variable>        ::= "$" <var-name>
<var-name>        ::= 1*<identifier-byte>
<identifier-byte> ::= any byte except "." "[" "(" "{" "+" "-" "*" "^" "%" "/" "=" "!" "<" ">" "&" "|"
; so "$a-b" is invalid, "$a_b", "$été" and "$x?" are names (but "?" is a cell-path
; special byte and never reaches this rule). A bare "$" is "Incomplete variable".
; Reserved names with fixed ids: "$nu", "$in", "$env", "$ans". "$it" is an ordinary
; name bound implicitly by row conditions (7.7). Existence is semantic.
; nu: parse_literals.rs:796 parse_variable_expr; parse_helpers.rs:41-55
```

### 5.9 `$` items

```ebnf
<dollar-expr>     ::= <interpolation>                    ; "$\"" or "$'" prefix
                    | "$." <cell-path-literal-body>      ; cell-path literal; "$." alone is the empty path
                    | <range>                            ; if range-shaped (5.10)
                    | <full-cell-path>                   ; otherwise (5.11)
; A bare `$`, a name that is no variable name (`$foo-bar`), a modifier on the head
; (`$x?`) or a member that may not follow (`$x.a??`) nu reports with garbage and goes on
; past.
; nu: parse_literals.rs:415 parse_dollar_expr
```

### 5.10 Ranges

```ebnf
<range>           ::= [ <bound> ] [ ".." <bound> ] <range-op> [ <bound> ]
                    ; not both first and last bound absent (".." alone is `cd ..`)
<range-op>        ::= ".." | "..<" | "..="
<bound>           ::= <int> | <float>                              ; shape Number
                    | <variable> [ <cell-path-tail> ]              ; "$x", "$x.a"
                    | "(" <block-tokens> ")" [ <cell-path-tail> ]  ; "(1 + 1)", "(ls).0"
; A cell-path literal ("$.a"), a raw string, or a "{" item that nu's value parser
; reads as a value (a record, "{}", a closure, or a cell path on a record, told from
; the first two tokens of the text between its first and last character as 5.13
; probes them) is a bound too: it commits the item to a range, and the range's type
; check refuses a bound that is no number (`5..{a: 1}`, `5..{|| 1}`, `5..r#'a'#`,
; `1..$.a`: OperatorUnsupportedType, semantic). A block bound (`5..{ls}`), a
; "[" or a bare-word bound fails, and the whole item falls through to the next
; shape (it becomes a string); so does a subexpression bound followed by a broken
; cell path (`echo 5..(1)!`, `echo 5..(1).(2)`, `echo 1..(1)!..5`; at a command
; head such an item is an external command, 3.1). On the text of the item, before
; parsing bounds:
; an item starting with "..." is never a range (spread); the ".." occurrences
; counted are those at parenthesis depth 0 (quotes are not considered); exactly one
; or two must exist; with two, the first is the "next" operator, and an empty
; "next" (`1....5`) is nu's IncompleteParser (semantic); "..<" may only be the range operator; "..=" is
; recognised only at the range-operator position; an item that ends with its
; operator has no "to" (`1...` is `1..`, `1..3...` is `1..3..`); "1...5" is the
; range 1 .. 0.5.
; Ranges count up. A range of number literals that counts down, by its step
; (`5..4..1`) or by an end below its start (`10..1`), parses with a warning
; (RangeCountsDown), not an error; an int range whose end is negative and whose start
; is not (`1..-1`, which a slice reads from the back) gets none. A range whose step
; counts down is no range when it runs, so as a match pattern, which nu evaluates
; while parsing, it is an error (7.6); `10..1` as a pattern only warns.
; nu: parse_literals.rs:231 parse_range; type_check.rs check_range_types;
;     parse_literals.rs:537 warn_if_range_counts_down (commit 24f1ad746)
```

### 5.11 Cell paths

```ebnf
<cell-path-literal-body> ::= [ <member> { <member-sep> <member> } ]     ; after "$."
<full-cell-path>  ::= <cell-path-head> <cell-path-tail>
<cell-path-head>  ::= <variable>
                    | "(" <block-tokens> ")"
                    | "[" <list-or-table-body> "]"
                    | "{" <record-body> "}"
                    | <bare-word>          ; ONLY with an implicit head (row conditions):
                                           ; the bare word is the first member, no "."
<cell-path-tail>  ::= { <member-sep> <member> } [ "." ]                 ; trailing "." accepted
<member-sep>      ::= "." | "?" "." | "!" "." | "?" "!" "." | "!" "?" "."
; "?" makes the PRECEDING member optional, "!" case-insensitive; at most one of
; each, either order; they may also end the path ("$x.a?", "$x.a!?")
<member>          ::= <int>                ; non-negative after "_" removal; "-1" is
                                           ; "negative index is not supported"
                    | <string>             ; bare word, "...", '...', `...`; a member
                                           ; containing "(" (bare interpolation) is an error
; The item is lexed with "." "?" "!" special, so "a.b" splits but "a\"b.c\"" does not;
; newlines inside are whitespace. A "(...)" head is parsed as a block (a whole
; pipeline list, so `(ls | length).0` works).
; nu: parse_literals.rs:885 parse_cell_path, 1033, 1059 parse_full_cell_path
```

### 5.12 Parenthesised items

```ebnf
<paren-expr>      ::= <range>                                  ; when range-shaped: "(1)..(3)"
                    | "(" <params> ")"                         ; shape Signature only (7.1)
                    | "(" <block-tokens> ")" <cell-path-tail>  ; subexpression; newlines
                                                               ; are whitespace inside
                    | <bare-interpolation>                     ; when the "(" group closes
                                                               ; before the item ends: "(pwd)/x"
; nu: parse_literals.rs:497 parse_paren_expr
```

### 5.13 Brace items: record, closure, block

```ebnf
<brace-expr>      ::= <record> | <closure> | <block> | <match-block> | <full-cell-path>
; Decided from the expected shape and the first two tokens of the body (1.4 brace probe):
;   body empty           : Closure -> closure; Block -> block; MatchBlock -> match block;
;                          CellPath -> TypeMismatch (`{}` is no cell path, so a OneOf
;                          goes on: `oneof<cell-path, closure>` takes it as a closure);
;                          any other shape -> empty record
;   first token "|"/"||" : Block -> "expected block, found closure"; else closure
;   second token ":"     : record (parsed as a full cell path: "{a: 1}.a" works)
;   otherwise            : Closure -> closure; Block -> block; MatchBlock -> match block;
;                          item not ending in "}" -> full cell path ("{}.foo?");
;                          first token "...$x"/"...{"/"...(" -> record (spread first);
;                          Any -> closure; any other shape -> "non-block value"
; So a record where a Block is required (`if true {a: 1}`) is a type mismatch.
; nu: parse_literals.rs:763 classify_brace_expr, 820 dispatch_brace_expr,
;     839 parse_brace_expr

<closure>         ::= "{" [ <closure-params> ] <block-tokens> "}"
<closure-params>  ::= "|" <params> "|" | "||"      ; may be preceded by newlines (7.1)
; a closure's parameter may be a destructuring pattern (7.1 <pattern-param>)
; nu: parse_expressions.rs:804 parse_closure_expression

<block>           ::= "{" <block-tokens> "}"       ; a leading "|" is "expected block but found closure"
; where a keyword wants a <block> or a closure (if, while, loop, for, try, catch,
; finally) nu also takes a <variable>, a subexpression, and a "{" item whose second
; token (probed as in 5.13, a tail such as `.a` included) is ":": a record or a
; cell path on one, when its type passes: any, or a closure (`if true {a: {||
; 1}}.a`). A record whose keys are all plain strings (not raw) is typed record, and a
; cell path on such a record (or on a variable whose type nu knows) has the type of
; the member it names, an option (`cell-path-types`) that is on by default. So
; `if true {a: 1}` and `try {a: 1}.a` (an int) are type errors, while `if true {
; $env.A:b }`, `if true {a: 1}.b` (a member the record lacks is any) and `if true
; {r#'a'#: 1}.a` parse. nu reports the type mismatch with garbage over the argument,
; over `catch {a: 1}` as a whole for a handler. Closure parameters where a keyword
; wants its block (`if $c { |x| $x }`) are nu's Mismatch with garbage in the block's
; place.
; nu: parse_expressions.rs:515 parse_block_expression; parse_literals.rs:839
;     parse_brace_expr, 1306 parse_full_cell_path (its type); parse_expressions.rs:2216
;     parse_record (its type); nu-experimental options/cell_path_types.rs
```

### 5.14 Lists and tables

```ebnf
<list-or-table>   ::= <table> | <list>
<list>            ::= "[" { <list-sep> } { <list-item> { <list-sep> } } "]"
<list-sep>        ::= <whitespace> | "," | <eol> | "|" | <comment>
; "|" splits the body into pipeline elements whose items are all list items; a
; trailing "|" is "Unexpected end of code"; "||" is ShellOrOr; ";" is "Unexpected
; semicolon in list"; "&&" is the bashism error (1.2). The body is lexed in list mode
; (1.4), so a redirection text is an item like any word: `[a o> b]` is ["a", "o>",
; "b"], `[e>| 2>&1]` two strings. An assignment-op item ("=") is a bare word and, as
; in every lite parse, everything after it is one (`[a = b | c]` has five).
; A "]" in the body that closes no "[" there is Unbalanced: it would close the list
; early (`[1 2]]`); outside a list such a "]" is text (1.3).
<list-item>       ::= <value> | <spread>
<spread>          ::= "..." ( "[" <list-body> "]" | <variable> [ <cell-path-tail> ] | "(" <block-tokens> ")" )
; "...x" with any other first byte is the bare word "...x"
; nu: parse_expressions.rs:150 parse_list_expression_lexed; lex_once.rs:143
;     lex_list_items; lex.rs:989 (list mode); parse_helpers.rs

<table>           ::= "[" <list> ";" <list> { <list-sep> <list> } "]"
; The item is a table iff its body's first token starts with "[" and its second is
; ";". Then: no row after ";" is "expected table row"; every row token must start
; with "[" (a second ";" is an error); no spreads in header or rows; each row must
; have exactly as many items as the header (MissingColumns / ExtraColumns); each
; header item is a name, read as a record key (5.15), so `[[1 true]; [a b]]` has the
; columns "1" and "true", and every header item must be a string or it is "Table
; column name not string". A column named twice is ColumnDefinedTwice. The header
; and the rows are lexed in list mode as a list is, so `[[o> e>]; [out> err>]]` is a
; table of strings.
; nu: parse_expressions.rs:301 parse_table_expression, 277 parse_table_row,
;     452 parse_field_name, 463 check_duplicate_name
```

### 5.15 Records

```ebnf
<record>          ::= "{" { <record-sep> } { <record-entry> { <record-sep> } } "}"
<record-sep>      ::= <whitespace> | "," | <eol> | <comment>
<record-entry>    ::= <record-key> ":" <record-value>
                    | <record-spread>
<record-key>      ::= <value> with shape String, lexed with ":" special (so "a:1" splits):
                      <bare-word> (no ":"; "true", "false", "null", "1" and
                      "2023-02-29" are the names they spell; a "(" makes it an
                      interpolation whose literal parts may not contain ":"),
                      <double-quoted> | <single-quoted> | <backtick-quoted> | <raw-string>,
                      <variable> [ <cell-path-tail> ], "(" <block-tokens> ")" [ <cell-path-tail> ],
                      "[" ... "]" [ <cell-path-tail> ], "$\"...\""
                      ; a "{" key is "non-block value" unless it is itself "{k: v}"
<record-value>    ::= <value> with shape Any, lexed with NO special bytes ("http://x" is
                      one item), but a bare word or bare interpolation containing ":" is
                      "colon in bare word specifying record value"
<record-spread>   ::= "..." ( "{" <record-body> "}" | <variable> [ <cell-path-tail> ] | "(" <block-tokens> ")" )
; Key, ":" and value are lexed one token at a time in that order; the ":" must be
; its own token ("a:1", "a: 1", "a : 1" all work). A key, ":" or value token that is
; not an item ("|", "||", ";", "=", "+=", "o>") is "Unexpected token in record";
; a key with no ":" is "Incomplete record field"; ":" then nothing is an error. A key
; written twice (as a word or a quoted or raw string) is ColumnDefinedTwice; a key known
; only when the record runs (`$k`, a spread) is checked then.
; nu: parse_expressions.rs parse_record, parse_field_name, check_duplicate_name,
;     check_record_key_or_value
```

## 6. Statements

Vocabulary: `<expression>` is a `<pipeline-element>` (3.1); `<block>` is a
`{ ... }` block without parameters (5.13); `<closure>` is a closure literal;
`<string>` is 5.6; `<var-decl>` is 7.4; `<params>` and `<io-types>` are 7.1-7.3;
`<pattern>` is 7.6.

### 6.1 Keyword table and pipeline restrictions

```ebnf
<keyword-statement> ::= <def> | <extern> | <export> | <export-env> | <attribute-block>
                    | <let> | <const> | <mut> | <for> | <alias> | <type-alias> | <module> | <use>
                    | <overlay-stmt> | <source> | <source-env> | <run> | <hide>
                    | <where> | <plugin-use>
; only for a single-command pipeline (2.1)
; nu: parse_expressions.rs:1770-1830

; Every keyword is a command with a fixed signature, so at the start of each of its
; positional arguments nu looks for flags (any number of them): "--help"/"-h"
; there makes the whole statement an ordinary call (`def foo [] --help`, `for x
; --help in [] {}`, `alias alias --help`), the first "--" is consumed and dropped,
; and any other "-x" is "doesn't have flag" (`return -1`, `match -1 {}`, `if -1 >
; 0 {}`, `where -1 > 0`), an UnknownFlag, semantic: the statement is then nu's call
; (as for "--help"), whatever it reads after the flag, since everything before it
; parsed. So is a statement with an item after its last positional, nu's
; ExtraPositional (`break x`, `loop {} y`, `return 1 2`). (`alias` and `use` still
; refuse an unknown flag.) Where a positional spans several items (a condition, a
; signature, an alias target) only its first item is such a boundary: `if true --foo
; {}` is the condition's "expected operator".
; A positional missing at the end of the statement is a MissingPositional, semantic:
; the statement is nu's call too (`loop`, `if true`, `while true --`, `def foo [x]`,
; `use`, `[1] | where`); `if` or `match` alone is "expected expression" (a math
; expression missing its operand), with garbage.
; After "--help" nu goes on parsing the positionals that follow and only forgives
; the MISSING ones: `match 1 --help :{}` has no match block, `return --help 1 2`
; and `loop --help {} y` have an extra positional, `def foo [] {} {} --help` has no
; colon, but `for x --help in []` still lacks the argument of `in` (6.6). After "--" no
; flag is looked for at all: a second "--" is a positional (`try {} -- catch {}
; --` has one too many), `return -- --help` returns a string.
; "--help=value" is the help flag too: nu shows help whatever the value, which it
; reads as the switch's Boolean (`if --help=false true {}` shows help, `if --help=1
; ...` is "expected bool", semantic); `alias` and `type` drop the
; errors of the call they parse to look for help (`type t --help=1 = int`). `-h=x` is the batch
; "h", "=", "x", an unknown flag. A def or extern reads its own flags among help flags
; (`def --help --env f`), an `if` whose else branch is one block leaves the flags after
; it to `if` (`if c {} else {} --help`, `... else {} --`), and `export-env`, which nu
; hands only the item after the keyword, drops everything after a help flag
; (`export-env --help x {}`).
; The statements nu parses by position never see "--": `alias -- x = ls`, `alias x
; -- = ls`, `module -- x {}`, `module x -- {}`, `let -- x = 1`, `export-env -- {}`
; are errors ("missing sign", "expected block", "not a valid variable name"). An
; alias help call must be the whole statement: `alias --help x = ls` and `alias x
; --help extra` are "missing sign" (which nu reports with garbage over the item).
; `export --help x` has an extra positional (semantic: nu's call).
; nu: parse_calls.rs:1067-1213 (parse_long_flag, parse_short_flags per positional,
;     `end_of_options`), 30 check_call; parse_alias.rs:20 check_alias_name;
;     parse_type_alias.rs (help call errors dropped); parse_module.rs parse_export_env

<pipeline-forbidden-head> ::= "def" | "extern" | "for" | "module" | "type" | "use" | "source"
                    | "alias" | "export" | "export-env" | "hide" | "const" | "mut"
                    | "overlay" (unless followed by "list") | "plugin" "use"
                    | "while" | "loop"
; refused with "statement used in pipeline" at ANY position of a multi-element
; pipeline, including the first, and after env shorthand (3.1). `let` is not in
; the list, but `ls | let x = 1` fails because the "=" routes it to assignment.
; `while` and `loop` (statements without output, like `for`) are refused by the
; pipeline itself, at the first item after any env shorthand of each element.
; nu: parse_expressions.rs parse_expression (HeadKind::Builtin), parse_pipelines.rs
;     parse_pipeline

; Redirections are refused on: def, extern, alias, type, use, module, for, source,
; source-env, run, hide, overlay* (by the word "overlay" alone, before its
; arguments), plugin use, export*, those keywords' calls for help included (`def
; --help o> f`). A redirection on these is RedirectingBuiltinCommand. On export-env
; and on a const without a value (or asking for help) it is dropped without a look
; (`parse_const` reads the command's parts alone). A lone let or mut without a value
; reads the redirection's items as its own arguments, an error (`let x o> f` has no
; "=" where it wants one); in a longer pipeline let is an ordinary call, redirected as
; any (`let x e>| length`, `[1] | let x o> f`). `let x = ls o> f` is not an error
; because the redirection is absorbed into the rhs pipeline. Only a pipeline of one
; command is refused (nu's parse functions read those); in a longer one each command
; is read where a command is, which refuses none (`run null e>| ls`). nu reports the
; error and makes the statement garbage.
; nu: redirecting_builtin_error call sites in parse_def.rs, parse_alias.rs,
;     parse_module.rs, parse_source.rs, parse_expressions.rs:1801,1817; parse_let and
;     parse_mut over parts_including_redirection, parse_const over parts

<parser-keyword>  ::= "if" | "match" | "try" | "overlay" | "overlay hide"
                    | "overlay new" | "overlay use"                    ; aliasable
                    | "alias" | "const" | "def" | "extern" | "module" | "type" | "use"
                    | "export" | "export alias" | "export const" | "export def"
                    | "export extern" | "export module" | "export type" | "export use"
                    | "for" | "loop" | "while"
                    | "return" | "break" | "continue" | "let" | "mut" | "hide"
                    | "export-env" | "source-env" | "source" | "run" | "where"
                    | "plugin use"                                     ; unaliasable
; a def/extern/alias NAME equal to any entry (after quote removal) is NameIsKeyword;
; the multi-word entries match quoted names (`def "export def"`)
; nu: parse_keywords.rs:9-46, 95 reject_parser_keyword_name

<bad-definition-name> ::= a name containing "#" | "^" | "%"
                    | a name parsing as a filesize ("1kb") or f64 ("5", "1.5", "inf")
; nu: parse_def.rs:89, parse_alias.rs:144
; a def/extern NAME refused either way (or with whitespace other than single spaces) is
; an error that nu's predeclaration and parse_def/parse_extern report (CommandDefNotValid,
; NameIsKeyword) and go on past

; Predeclaration: before a block is parsed, every single-command pipeline of the form
; [ "export" ] ( "def" | "extern" ) { "--flag" } <name> ... "[" | "(" declares <name>,
; so calls to commands defined later in the file resolve; the same name declared
; twice this way in one block is DuplicateCommandDef (an alias is not predeclared,
; so `def foo` plus `alias foo` is fine, and so is a nested block). <name> must read
; as a string and is declared unquoted as parse_string unquotes it (`def "a"b [] {}`
; declares nothing), and must not be a name parse_def_predecl refuses (a parser
; keyword or a <bad-definition-name>; `def if [] {}` declares nothing). A dropped "|" (a blank line or the end of the block after it,
; or the end of the line after an "e>|") does not join the def to another command,
; so the def is still a single-command pipeline; a def after an attribute line
; inside a pipeline is not.
; A `type` statement with a name and "=" after the keyword is recorded too, its name and
; span only, so that a use of the alias above it (or inside it) can be told from an
; unknown type; the alias itself is defined when the statement is parsed.
; nu: parse_def.rs parse_def_predecl (add_type_predecl)
```

### 6.2 let, mut, const

```ebnf
<let>             ::= "let"   <var-decl> [ "=" <rhs-pipeline> ]   ; <var-decl> may be a pattern (7.4)
<mut>             ::= "mut"   <var-decl> [ "=" <rhs-pipeline> ]
<const>           ::= "const" <var-decl> [ "=" <rhs-pipeline> ]
<rhs-pipeline>    ::= <assignment-tail> body parsed as <block-tokens>   ; (2) everything to
                                                                        ; the end of the line
; nu reads a binding only with four items or more and a plain "=" after the name with a
; value after it; any other statement is its call to the keyword: `let = 1` misses the
; name (MissingPositional, semantic), `let x =` the value (KeywordMissingArgument) and
; `let x += 1` the "=" (ExpectedKeyword), both syntax errors nu goes on past. In a
; binding a flag is no name (`let --help x = 1` is an error). In a binding nu
; reports what an untyped name leaves before "=" (ExtraTokens: `let a int = 1`,
; `let a : int = 1`, and `let a): int = 1`, whose unbalanced closer ends the name's item
; before the ":"), a name with a space or quote (VariableNotValid) or no variable name
; (Expected, a garbage variable, over the next-to-last item of `name: type...`, after
; the type's errors), a typed name without its type (MissingType: `let a: = 1`), and
; goes on with the binding.
; without "=" nu parses the statement as a call, where "--" before the name ends the
; options: `let x` is allowed (initial_value is optional in let's signature), the
; missing value of `mut x` and `const x` is MissingPositional (semantic: signature).
; A typed `mut x: int` / `const x: int` without a value is MissingType: of the two
; required positionals the variable gets only the `x:` item; nu goes on with its call,
; which the statement then is, as for `for y: int` without `in`. A redirection or "|" in the rhs is
; part of the rhs pipeline. nu lexes the rhs again from its text, as a block: inside
; "(" ")", whose newlines are whitespace, a newline between its items still ends a
; pipeline (`(let x = 1\n2)` gives `x` a block of two). Type checks and
; const-evaluability: semantic.
; nu: parse_bindings.rs:22 parse_let, 371 parse_mut, 156 parse_const;
;     nu-cmd-lang core_commands/{let_,mut_,const_}.rs signatures
```

### 6.3 def, extern

```ebnf
<def>             ::= "def" { <def-flag> } <def-name> { <def-flag> } <full-signature> <def-body>
                    | "def" <definition-call>
<def-flag>        ::= ( "--env" | "--wrapped" ) [ "=" <value> ]
<definition-call> ::= { <item> }   ; an unknown or short flag before the signature, a flag
                                   ; or "--" as the last item: nu's call, read by def's signature
; the flags are ordinary named arguments, so they parse anywhere in principle, but a
; flag between the signature and the body breaks the multi-span signature (an error)
; and one after the body leaves the body missing. nu's parse_def reads the statement
; with parse_internal_call and finishes any call it gets, so an unknown
; flag (`def --foo f`, `def -e f`, `def -1 f`), a flag in the body's place (`def f []
; {} --env`, a MissingPositional), a flag value that is no bool (`--env=1`), a
; `--wrapped` without a string rest and a command's own `--help` flag are semantic: the
; command is still defined (or the call becomes garbage when a flag's value does not
; evaluate). A call form reads its items by the shapes of def's signature, input/output
; types included (`def --help f []: nothing -> int {}` parses and shows help).
; A flag with a value is set when the value, evaluated as a constant, is true
; (`def --env=false f`); the first of a repeated flag decides (`--env=false --env`
; is not set). The predeclaration looks for the item `--wrapped` as written, so a
; `--wrapped=true` command takes external arguments only once it is defined. A value
; that is not `true` or `false` needs constant evaluation, and so do the `--wrapped`
; checks that depend on it (9).
; nu: parse_def.rs:321 parse_def (via parse_internal_call), 613 `has_flag_const`;
;     nu-protocol Call::has_flag_const

<def-name>        ::= <string> - <reserved-definition-name>   ; bare or quoted (multi-word)
<reserved-definition-name> ::= <parser-keyword> | <bad-definition-name>
; must be a string item: `def $x` and `def $"x"` are "expected string", nu's call's error for
; its `string` positional (VariableNotFound, UnknownState); a bare interpolation
; (`def $"a(1)"`) predeclares nothing; a name with
; "(" or "[" anywhere in its text, quoted or not (`def (foo)`, `def [foo]`,
; `def "a(b"`, `def foo[]`), is "no space between name and parameters", which nu reports
; and makes the statement garbage (in the definition's scope, which it leaves open)
; nu: parse_def.rs:958 detect_params_in_name; SyntaxShape::String

<full-signature>  ::= <signature-item>
                    | <signature-item> <brace-item>         ; the brace item is DROPPED (never parsed):
                                                            ; `def f [] {} {}`, `extern f [] {}`
                    | <signature-item> ":" <io-types>       ; "[]" ":" "int -> string"
                    | <signature-item> ":"                  ; colon and nothing after it
                    | <signature-item-colon> <io-types>     ; "[]:" glued colon
<signature-item>  ::= "[" <params> "]" | "(" <params> ")"
<signature-item-colon> ::= <signature-item> ":"
; The signature argument of def/extern receives every item up to (def) or including
; (extern) the last one: one item is the signature; two of which the second starts
; with "{" is the signature and an item nu drops on the floor; otherwise the io
; types are the items after a ":" (glued or alone), concatenated and re-lexed with
; "," as whitespace (7.3), possibly none; items there without a ":" are the error
; "colon (:) before type signature". `[]:` with nothing after it is Unclosed.
; A body glued to the signature (`def f [p]{ }`, `def f (p){}`, `extern f [p]{}`,
; `def f [x = "]"]{ }`) is one item; where the signature's real closer (quotes and
; nesting counted) is followed by "{", nu reports
; MissingSpaceBeforeBlock and reads the signature up to that closer (`def f [p]x` is
; still Unclosed).
; nu: parse_signatures.rs:390 parse_full_signature, 544 parse_signature;
;     parse_calls.rs:655 calculate_end_span; the glued body: parse_signatures.rs:616-629
;     (commit 24f1ad746)
; A signature error is nu's call argument error: nu goes on to define the command.

<def-body>        ::= <closure>
; def and export def both go through the `def` declaration (SyntaxShape::Closure):
; the body is parsed as a closure before its shape is looked at, so `{a: 1}` is code
; (a call to `a:`). Closure parameters on the body (`{|x| }`, `{|| }`, also after `export` or
; with `--wrapped`) are IncorrectValue "unexpected closure parameters": the command's
; parameters are the signature's. Because the signature takes every item but the
; last, `def foo [] {} extra` fails on `extra` as the body while `def foo [] {} {}`
; drops the first `{}`.
; `--wrapped` needs a `...rest` param that is untyped or typed `string`
; (parse_def's check). An untyped
; one gets the shape external_arg: the rest param is the signature's (the first
; item of the brackets in a param's place that starts with "...", not a word in a
; comment or a default value), and it is typed when some `...name` in the text,
; comments included, is followed by a `:`. A call to the command then takes
; <ext-arg>s: `f 'x'$` and `f 0b2` parse, from the predeclaration on and through an
; alias of the command. nu gives the positionals before the rest their own shapes, which
; needs the command's signature (9).
; nu: parse_calls.rs:1424-1449, 1467; parse_def.rs:25 rest_param_is_type_annotated,
;     52 parse_def_predecl, 585-628; parse_calls.rs:111 parse_unknown_arg;
;     nu-cmd-lang def.rs:21; the closure parameters: parse_def.rs:509,
;     parse_expressions.rs:898 (commit 24f1ad746)

<extern>          ::= "extern" { <extern-flag> } <def-name> { <extern-flag> } <full-signature>
                    | "extern" <definition-call>    ; an unknown or short flag before
                                                    ; the signature (6.3 def)
<extern-flag>     ::= "--strict" [ "=" <value> ]
; The signature argument takes every remaining item, so a body (the former
; `extern-wrapped`, still in nu's signature) never reaches it: `extern foo [] {}`
; drops the `{}` unparsed, the body positional in parse_extern_inner is dead code,
; and `extern foo [] {} {}` is "colon (:) before type signature". For the same
; reason `--strict`, like the flags of a def, comes before or after the name only:
; `extern foo [] --strict` is "colon (:) before type signature". For extern
; signatures a default-value token is not parsed at all (`extern foo [x = 0x]`
; parses; nu ignores the token).
; `--strict=value` is strict when the value, evaluated as a constant, is true (6.3 def).
; `--strict` makes a call with a flag the signature doesn't declare an unknown flag
; (this needs the command's signature, 9), except `--help`, a count (`-10`) and a
; flag spelled at run time (`-$x`, `--(expr)`).
; nu: parse_def.rs:388 parse_extern, 722 parse_extern_inner, 790 (`strict`), 841;
;     parse_calls.rs:135 strict_extern_forwards, 1151; parse_calls.rs:655
```

### 6.4 alias, type

```ebnf
<alias>           ::= "alias" <def-name> "=" <alias-target>
; with fewer than three items after `alias` (`alias x=y`, `alias x`, `alias x =`, after
; `export` too) nu keeps the call, declaring nothing, and reports IncorrectValue
; (semantic); `alias = x` is a misplaced item (AssignmentMismatch)
<alias-target>    ::= <call> over ALL remaining items, pipes and redirections included,
                      as bare words (assignment mode)
; refused: a `|` or a redirection at the top level of the target (`alias x = ls | length`,
; `alias x = ls o> y`; a quoted one or one inside `( )` is part of a word) =>
; CantAliasExpression, after the check for an expression below and before the one for a
; keyword (nu keeps the call to `alias`, the target read as words, and declares none)
; refused: a target whose first item is math-expression-like (`1 + 1`, `$x`, `(ls)`,
; `[1]`, `{ }`, `not ...`, `"ls"`, `-1`) => CantAliasExpression, except `if` and
; `match` (nu keeps the call to `alias` and declares none); a target that is an
; unaliasable keyword (`alias d = def`, `alias l = let`,
; `alias e = export def`) => CantAliasKeyword; aliasable keywords and any external
; call (`^ls -l`, and `FOO=1 ls`, which parses as the external `FOO=1`) are fine.
; nu reads an unaliasable keyword's target as a call and declares no alias, the alias
; call kept.
; nu reads an `if`, `match` or `try` target as a call, through the keyword's signature
; (parse_call), not as a statement, so the signature's errors are the target's
; (`alias i = try {} -- catch` lacks the argument of `catch`). When the first error in
; the target is a MissingPositional, anywhere in it, nu drops all of the target's errors
; (`alias x = overlay new`, `alias i = if if x y`, `alias i = if (if x) {}`). A `%(...)`
; target is CantAliasKeyword (9).
; A target may end with a flag that takes a value and has none (`alias h = into int
; --radix`): a call to the alias then takes the value from its first item (4).
; nu: parse_alias.rs:63 parse_alias, 186-250, 300-306; the flag's value:
;     parse_calls.rs:1306 fill_alias_flag_value (commit 24f1ad746)

<type-alias>      ::= [ "export" ] "type" <type-alias-name> "=" <type-alias-type>
<type-alias-name> ::= ( <a letter of any script> | "_" )
                      { <a letter of any script> | <digit-10> | "_" | "-" }
                      ; not a built-in type name (`int`, `list`, `record`, ...)
<type-alias-type> ::= one or more items that, joined and lexed again as a type
                      (1.4, `<` and `>` nest, "," special), are exactly one <type> (7.2)
; A help flag among the first two items after the keyword makes the statement a call
; (`type --help`). Then, in nu's order: no name is MissingPositional; "=" first is
; "missing name"; one item is "put spaces around '='" when it holds a "=" (`type T=int`)
; and TypeAliasMissingEquals otherwise (`type ls`, with a hint to use `which`); a second
; item that is not "=" is TypeAliasMissingEquals; a built-in name is
; TypeAliasShadowsBuiltin; any other name that is not a <type-alias-name> is
; TypeAliasNameNotValid; nothing after "=" is MissingType; two types are ExtraTokens.
; nu goes on past each: an item out of place gives garbage over the statement, a refused
; name garbage, and a missing type or two types an alias of `any` (its type spans the
; type's items, or is a point after "=" when there are none);
; a "@completer" in the type is an error (a completer belongs to a parameter,
; `c: Color@[red green]`). What the alias names, where it may be used and `hide` need
; the declarations in scope: it is defined in order, as `alias` and `const` are, and the
; predeclaration (6.1) records where it is.
; nu: parse_type_alias.rs parse_type_alias, is_valid_type_alias_name;
;     parse_shape_specs.rs BUILTIN_TYPE_NAMES
```

### 6.5 Modules

```ebnf
<use>             ::= "use" <module-ref> <import-pattern-tail>        ; (7.5)
<module-ref>      ::= <string> | "null" | <variable> | "(" <block-tokens> ")"   ; const-evaluated
; nu: parse_module.rs:1084 parse_use; parse_signatures.rs:20 parse_import_pattern

<module>          ::= "module" <module-name> [ "{" <module-body> "}" [ "--" ] ]
                    | "module" <module-call>
<module-name>     ::= <string>                 ; a literal
<module-call>     ::= { <item> }               ; anything else
; nu reads `module` as a call first (ArgumentParsingLevel::FirstK { k: 1 }): flags up
; to a "--", a spread, the first positional by its shape (a <string>), every later
; positional garbage, never parsed (`module x {ls} --help` and `module x --help {}#`
; parse). A call for help or one missing its name is the statement. Any other call goes
; on with the item after the name as the body, whatever it is: `module x {} --foo` adds
; the module, `module x --foo {}` and `module x -- {}` are "expected block". The call's
; errors (UnknownFlag, ExtraPositional, UnexpectedSpreadArg, a name that is no string
; literal, the block mismatch) are semantic
; nu: parse_module.rs:904 parse_module; parse_calls.rs:1474 FirstK

<module-body>     ::= { <module-item> }         ; lexed as it is, with no brace probe (5.13):
                                               ; `module m { |def x [] {} }` has a leading pipe
<module-item>     ::= <def> | <extern> | <export> | <attribute-block>
                    | <const> | <alias> | <use> | <module> | <export-env>
; a call for help of one of these keywords is an item too (`def --help`, `const x
; --help`): the keyword's parse function gives the call back as the statement;
; anything else (`let`, `mut`, a call, `if`, a pipeline of > 1 command) is
; ExpectedKeyword "def, const, extern, alias, use, module, export or export-env", which nu
; reports at the statement's first item, reading nothing of it, and goes on with the
; statement as garbage
; nu: parse_module.rs:466 parse_module_block

<export>          ::= "export" ( <def> | <extern> | <alias> | <use> | <module> | <const> )
; anything else after "export" (nothing, `let`, `mut`) is an error, which nu reports after
; reading the statement as its call to `export` (UnexpectedKeyword, garbage) and goes on
; past; `export def --env` works (the flags belong to the def)
; nu: parse_module.rs:72 parse_export_in_block, 159 parse_export_in_module

<export-env>      ::= "export-env" <block> { <item> }
; only the first argument is looked at: `export-env {} extra`, `export-env {} {}` and
; a redirection on it parse in nu, the rest dropped. A closure (`{|x| }`) or a record
; body is refused.
; nu: parse_module.rs:367 parse_export_env

<hide>            ::= "hide" <string> [ <member> ]             ; module or single decl
; hide-env [--ignore-errors | -i] { <string> } is an ordinary command
<source>          ::= "source" ( <filepath> | "null" )
<source-env>      ::= "source-env" ( <string> | "null" )
<run>             ::= "run" ( <filepath> | "null" ) { <value> } [ "--full-reparse" | "-f" ]
<overlay-stmt>    ::= "overlay" "list"
                    | "overlay" "new" <string> [ "--reload" | "-r" ]
                    | "overlay" "use" ( <string> | "null" ) [ "as" <string> ]
                                      { "--prefix" | "-p" | "--reload" | "-r" }
                    | "overlay" "hide" [ <string> ] { "--keep-custom" | "-k"
                                      | ( "--keep-env" | "-e" ) <list> }
<plugin-use>      ::= "plugin" "use" <string> [ "--plugin-config" <filepath> ]
; source/source-env take exactly one positional, which must const-evaluate; `overlay`
; alone or `overlay foo` are errors; `as` without a name is KeywordMissingArgument, a
; word in its place ExpectedKeyword, both errors nu goes on past with its call;
; module, overlay and file names are const-evaluated and resolved against the file
; system or the module table. A switch written with a value takes a Boolean
; (`overlay use --prefix=false o`; `--prefix=1` is "expected bool"); a batch of short
; flags is one flag per letter (`overlay use -pr o`, `-hp` asks for help), of which only
; the last may take a value (`overlay hide -ek o` is an error). "--help" or "-h" forgives
; a missing positional and nothing else: unknown flags, extra positionals, a missing
; flag value and a missing argument to `as` stay errors (`overlay use --help --bogus
; x`, `hide --help a b c`), and `hide --help` does not read its members (`hide --help
; foo null` shows help).
; nu: parse_module.rs:1349 parse_hide, 1529/1572/1806 overlay_*; parse_source.rs:60
;     parse_source, 219 parse_run, 546 parse_plugin_use; nu-cmd-lang signatures
```

### 6.6 Control flow

```ebnf
<for>             ::= "for" <var-decl> "in" <value> <block>
; the <var-decl> may be a pattern (7.4): `for {$name, $size} in (ls) {}`, `for [$k,
; $v] in $pairs {}`, `for {$a}: record<a: int> in $rows {}`
; the iterable is ONE item of shape Any (a bare word is a string); the body is a
; Block (no params, no record); no flags (`--numbered` was removed); nothing may
; follow the block. The last item is reserved for the block before the keyword's
; argument is read, so `for x in []` and `for x --help in []` are
; KeywordMissingArgument("in") (a help flag forgives nothing there), and a word in
; the place of "in" is ExpectedKeyword: errors nu goes on past with its call (after a
; keyword without its argument nu's call skips the next item); the type of
; a `x:` variable is every item before "in" (7.4). No item there (`for x: in [] {}`) is
; MissingType and a name nu refuses (`for x.y: in [] {}`) is Expected: nu goes on past
; those too, with its call.
; nu: parse_def.rs:166 parse_for; nu-cmd-lang for_.rs; parse_calls.rs:680, 876; the
;     pattern: parse_def.rs:175 parse_for, 269 (commit 24f1ad746)

<while>           ::= "while" <math-expression> <block>
<loop>            ::= "loop" <block>
; the condition is every item before the last; a record body is a type error
; unless nu types it any (5.13 <block>)
; nu: nu-cmd-lang while_.rs, loop_.rs (parsed by parse_call)

<if>              ::= "if" <math-expression> <block> [ "else" <else-body> ]
<else-body>       ::= <block> | <expression>         ; OneOf(Block, Expression)
; the condition is every item before the then-block, which is the item before
; "else" or the last item; "else" takes ALL remaining items as one expression, so
; `else if ...`, `else 5`, `else ls` and `else {|x| }` (Block fails, Expression gives
; a closure) parse, except after a "{" item without parameters, which Block takes
; alone: what follows it is an extra argument of `if` (`else {} * 3`, `else {} else
; {}` are errors) or a flag; a record then-block is a type error. An error in the
; condition or the then-block nu's call reports and goes on past (and so for `while`)
; "else" must be an item of the `if` call: one at the head of any other call (a
; statement after a newline or ";", a pipeline element, a subexpression, an
; assignment's right side, an alias target) is ElseOnNewLine (4 <unknown-head>).
; nu: nu-cmd-lang if_.rs; parse_calls.rs:782 (Keyword + OneOf); ElseOnNewLine:
;     parse_calls.rs:2281 (commit 24f1ad746)

<match>           ::= "match" <value> <match-block>
                    | "match" <value> ( <closure> | <record> | <variable> | "(" <block-tokens> ")" )
; The second form is what nu makes of a `{|x| ..}`, `{a: 1}`, `$x` or `(..)` where
; the arms should be: the MatchBlock shape lets the brace probe (5.13) and the "$"/"("
; dispatch through, the value type-checks as Any, and the match fails at run time.
; `match 1 [a]` and `match 1 foo` are errors, and so is an error in the arms; nu goes on
; past both.
<match-block>     ::= "{" { <arm-sep> } { <match-arm> { <arm-sep> } } "}"
<arm-sep>         ::= <whitespace> | "," | <eol> | "|" | <comment>
<match-arm>       ::= <pattern> { "|" <pattern> } [ "if" <math-expression> ] "=>" <arm-body>
<arm-body>        ::= <block> | <expression-of-one-item>     ; OneOf(Block, Expression)
; the guard is every token between "if" and the next "=>"; the body is exactly ONE
; item (`=> ls -l` makes `-l` the next arm's pattern); `{a: 1}` and `{|x| ..}` bodies
; parse (record / closure); a scrutinee bare word is a string. "|" between arms is
; whitespace to the lexer (so `1 => 2 | 3 => 4` fails only type checking). The
; patterns are 7.6, with the arm's own rules: a value pattern, an "=" item in a list
; pattern as the string "=", or-patterns sharing their variables.
; nu: parse_expressions.rs:472 parse_match_block_expression, 848 parse_value;
;     nu-cmd-lang match_.rs

<try>             ::= "try" <block> [ <handler> ] [ <handler> ]
<handler>         ::= ( "catch" | "finally" ) <closure-value>
<closure-value>   ::= <closure> | <variable> | "(" <block-tokens> ")"   ; must be a closure (type)
; both optional slots accept either keyword: `finally {} catch {}` and even
; `catch {} catch {}` parse; a third handler is ExtraPositional (semantic: the statement
; is nu's call); an item that is neither keyword, a keyword without a value, a bare word
; or a record whose keys are all plain strings (5.13 <block>) is an error of nu's call,
; which goes on past it
; nu: nu-cmd-lang try_.rs (OneOf(Keyword catch, Keyword finally) twice)

<return>          ::= "return" [ <value> ]
<break>           ::= "break"
<continue>        ::= "continue"
; `return` takes ONE item of shape Any (`return 1 2`, `return 1 + 1` are extra
; positionals; `return -1` is "doesn't have flag -1"); break/continue take nothing;
; both errors are the call's (semantic): the statement is nu's call
; nu: nu-cmd-lang return_.rs, break_.rs, continue_.rs

<where>           ::= "where" <row-condition>                 ; (7.7)
; nu: parse_source.rs:527 parse_where, 472 parse_where_expr

; collect [<closure>] [--keep-env] is an ordinary command; nu marks it a keyword only for `$in` handling
```

### 6.7 Attributes

```ebnf
<attribute-block> ::= 1*<attribute> <annotated>
<attribute>       ::= "@" <attr-name> <args> ( <eol> | ";" )        ; lite rules in 2
<attr-name>       ::= <word> { " " <word> }      ; resolved as the command `attr <name>`
<annotated>       ::= <def> | <extern> | "export" ( <def> | <extern> )
; `@` alone or `@ name` gives an empty name (UnknownCommand); the name must resolve to a
; declaration `attr <name>`, which needs the declarations in scope (a `use`d module may
; bring it); the definition must be on the very next line;
; anything else (`export alias`, `export const`, `export module`, `export use`,
; `let`, a call) is AttributeRequiresDefinition, which nu reports at the last attribute,
; keeping the command (or the point after the last attribute) as garbage (before an
; `export` of no definition too, which nu's `warp_export_call` then reports); a blank
; line after the attributes ends the
; command there, while after a comment line (which nu gives the next command) the error
; stays
; The code of an `@example` is documentation: an error in it (`@example "x" { 1 + }`)
; is the parse warning InvalidExample, and the command still loads. `nu-check` fails
; on such a warning as on an error, and so does this repository's verdict. Errors in
; the attribute itself (no description) stay errors, and so does an error in code the
; lexer of the whole file already rejects (an unbalanced delimiter). In a module the
; example's code sees the module's own commands, as if it were imported.
; nu: parse_calls.rs:2022 parse_attribute; parse_def.rs:278 parse_attribute_block;
;     parse_module.rs:110, 203; the example: parse_calls.rs:2615 parse_example_call;
;     nu-command nu_check.rs:231 first_parse_failure (commit 24f1ad746)
```

## 7. Signatures, types, patterns, import patterns, row conditions

### 7.1 Signatures

```ebnf
<params>          ::= { <param-separator> } { <param> { <param-separator> } }
; lexed with "\n\r" as whitespace, ":" "=" "," special and in_signature, comments kept
; nu: parse_signatures.rs:640 parse_signature_helper, 665 parse_signature_inner

<param-separator> ::= "," | <eol> | "|" | "||" | ";" | <redirection-op>
; every non-item token is ignored; "," twice, or "," followed by ":" / "=" / "(-x)",
; is "expected parameter or flag"
; nu: parse_signatures.rs:801-822, 1404

<param>           ::= <param-head> [ ":" <param-type> ] [ "=" <default> ] { <description-comment> }
; mode machine Arg -> (":") Type -> AfterType -> ("=") DefaultValue -> AfterDefaultValue
; -> Arg. ":" or "=" as the LAST token is "expected type" / "expected default value",
; but a comment counts as a token, so `[x: # c\n]` is fine (no type) and `[x = # c\n
; y]` gives x the default `y`. A second "=" after a default is "A positional parameter
; or flag can have at most one default value." (`[x = a = 1]`, and `[x = 1..=5]`,
; which lexes as `x = 1.. = 5`), and a ":" after a default is "expected type"; nu
; skips the item after either as its value. A ":" after a type is "expected parameter
; or flag" and the item after it is read as a parameter (`[x: int: string]` declares
; `string`). "=" before any parameter (`[= 1]`) is "expected parameter or flag" and
; its value is skipped; after a "," (`[x, = 1]`) it is the same error, but the item
; after it is a parameter. A ":" before any parameter (`[: int]`) is still silently
; skipped with its type.
; nu: parse_signatures.rs:665 parse_signature_inner (":": 735-758, "=": 760-799)

<param-head>      ::= <positional-param> | <optional-param> | <rest-param>
                    | <long-flag-param> | <short-flag-param> | <short-alias>
                    | <pattern-param>
<pattern-param>   ::= ( <list-pattern> | <record-pattern> ) [ "?" ]   ; an item starting "[" or "{"
; Only a closure's parameter may be a destructuring pattern (`{|acc, {$name, $size}|
; ...}`), with the rules of a binding pattern (7.6). It is a positional parameter of
; shape any, optional when the pattern is (`{$a}?`); a type or a default after it
; applies to the whole value (`{|{$c}: record<c: int>| $c}`, `{|{$b} = {b: 1}| $b}`).
; A pattern as a parameter of a `def` is "A command's parameter can't be a pattern";
; an `extern` reads it as a positional name, "expected valid variable name".
; nu: parse_signatures.rs:654 parse_closure_signature, 1021-1058
<positional-param> ::= <decl-name>
<optional-param>  ::= <decl-name> "?"                  ; checked before <rest-param>: "...x?" is invalid
<rest-param>      ::= "..." <decl-name>                 ; empty name: RestNeedsName; a second rest:
                                                        ; MultipleRestParams; a default: error
<long-flag-param> ::= "--" <flag-name> [ "(-" <short-char> ")" ]
; split on "("; the part after must be "-" <one char> ")"; the variable name is
; <flag-name> with "-" -> "_" and must be an identifier. "--" alone is NOT a long
; flag (it falls through to <short-flag-param> with the invalid name "-").
<short-flag-param> ::= "-" <short-char>                 ; the char must be an identifier byte
<short-alias>     ::= "(-" <short-char> ")"             ; a separate item after a flag: `--long (-l)`;
                                                        ; errors after ",", when the flag already has
                                                        ; a short form, or with no preceding flag
<flag-name>       ::= 1*( <identifier-byte> | "-" )
<decl-name>       ::= [ "$" ] 1*<identifier-byte>       ; digits, "?", ":", "@", "#" are allowed
; nu: parse_signatures.rs parse_signature_helper; parse_helpers.rs is_variable

<param-type>      ::= <shape> [ "@" <completer> ]
; split at the first "@" outside "<" ">", quotes and comments, found with the
; signature lexer: `list<string>@baz` and `oneof<string, int>@baz` have the completer
; `baz`, and `record<a@b: int>` has a field named `a@b`. An "@" inside a type parameter
; where a type is read (`oneof<string@baz>`, `list<string@baz>`) is "Unexpected custom
; completer in type spec" with UnknownType. An empty shape before "@" is UnknownType;
; "bool" on a flag is "Type annotations are not allowed for boolean switches"; a rest
; param's type becomes list<shape>
; nu: parse_signatures.rs:1155-1175; parse_shape_specs.rs:109 completer_position,
;     51 parse_shape_name (the error: 86-94)
<completer>       ::= <value>
; parsed with OneOf(list<string>, string) and const-evaluated: a string must name an
; existing command, a list is a static list; a "(..)" or "{..}" is an error
; nu: parse_shape_specs.rs:169 parse_completer
<default>         ::= <value>
; parsed with the DECLARED shape (`x: int = abc`, `x: int = "a"`, `x: bool = 1`,
; `x: list<int> = 1` are parse errors; `x: string = 1` is the string "1"), then
; const-evaluated; an untyped flag with a default takes the default's type
; nu: parse_signatures.rs:1246-1330; parse_expressions.rs:1029 parse_value
<description-comment> ::= <comment>
; attaches to the most recent parameter; several are joined with "\n". A comment
; alone on its line whose text (after "#", trimmed) is "--", "-" or "..." followed by
; a letter, "$" or "_" is a commented-out parameter (`# --verbose`, `# ...$rest`) and
; describes nothing.
; nu: parse_signatures.rs:1348-1400 (commented out: 1369-1377)
```

Post-parse checks nu applies in `parse_signature_helper`: RequiredAfterOptional and
MultipleRestParams; outside an `extern`, which only describes another program's
arguments, a positional parameter after the rest parameter (PositionalAfterRest) and
two parameters or flags with one variable name (`a` and `$a`, `foo_bar` and
`--foo-bar`, `-x` and `x`) or two flags with one short letter (DuplicateParameter; a
positional `_` may repeat); the reserved names `in`, `nu`, `env`, `ans` (skipped for
`extern`; `parse_signatures::ensure_not_reserved_variable_name`); and the
boolean-switch type rule. NonConstantDefaultValue needs constant evaluation. A
`--help` flag of a `def` that is not `--wrapped` is refused by `parse_def` ("The
`--help` flag is reserved"), which needs the value of `--wrapped` (6.3). Closure
parameters (5.13) get the same checks as a `def`'s.

### 7.2 Type annotations (shapes)

```ebnf
<shape>           ::= "any" | "binary" | "bool" | "cell-path" | "closure" | "datetime"
                    | "directory" | "duration" | "error" | "external_arg" | "float"
                    | "filesize" | "glob" | "int" | "nothing" | "number" | "path"
                    | "range" | "string"
                    | "list"   [ "<" <shape-list> ">" ]
                    | "record" [ "<" <named-shapes> ">" ]
                    | "table"  [ "<" <named-shapes> ">" ]
                    | "oneof"  [ "<" <shape-list> ">" ]
                    | <type-alias-name>                         ; (6.4)
; "block" is the explicit error "Use 'closure' instead of 'block'"; a generic is one
; of the four names before any "<" ("listing" is no list); any other word names a type
; alias, which nu looks up in scope (an unknown one is UnknownType, one used above
; its `type` statement TypeAliasUsedBeforeDefinition, one with "<...>"
; TypeAliasWithParams, one with "@" "Unexpected custom completer in type spec"
; (7.1), then UnknownType: semantic errors,
; after which nu goes on with `any`). Types: path/directory -> string, glob -> glob, datetime -> date,
; external_arg -> any.
; nu: parse_shape_specs.rs parse_shape_name, type_name, expand_type_alias, parse_type

; The "<" ... ">" of a generic type is split at the FIRST "<"; the token must END with ">" (a ">" elsewhere is "Extra
; characters", none is Unclosed ">")
; nu: parse_shape_specs.rs:209 split_generic_params

<shape-list>      ::= { "," } [ <shape> { { "," } <shape> } { "," } ]
; "," tokens are skipped wherever they occur; list<> with more than one shape is
; "expected a single type parameter"; `list` / `list<>` is list<any>
; nu: parse_shape_specs.rs:331 parse_type_params

<named-shapes>    ::= { "," } { <named-shape> { "," } }
<named-shape>     ::= <field-name> [ ":" <shape> ]      ; no ":" means any
<field-name>      ::= <string>                          ; bare, quoted, numbers are fine
; "," tokens are skipped anywhere (",," and a leading "," are fine); ":" as the last
; token is "expected type after colon"
; nu: parse_shape_specs.rs:246 parse_named_type_params, 283
```

### 7.3 Input/output types

```ebnf
<io-types>        ::= <io-pair> { "," <io-pair> }
                    | "[" { <io-pair> [ "," ] } "]"
<io-pair>         ::= <shape> "->" <shape>
; a leading "[" and a trailing "]" are stripped independently; the rest is lexed with
; "\n\r," as whitespace, comments skipped, in_signature; an empty list is fine;
; a missing "->" is Expected "arrow (->)"; a missing output shape is MissingType
; nu: parse_signatures.rs:324 parse_input_output_types, 353-384
```

### 7.4 Variable declarations with an optional type

```ebnf
<var-decl>        ::= <decl-name>
                    | <decl-name> ":" <type-items>
                    | <binding-pattern> [ ":" <type-items> ]
<binding-pattern> ::= ( <list-pattern> | <record-pattern> ) [ "?" ]   ; an item starting "[" or "{" (7.6)
<type-items>      ::= <shape>
; the ":" must be GLUED to the name or the pattern: `let x : int` and `let {$x} :
; record<x: int>` are ExtraTokens, and `x:int` (no space) is a variable called "x:int"
; since ":" is an identifier byte. A name with a space or quote is VariableNotValid;
; "x:" as the last item before "=" is MissingType.
; Every item between "x:" and "=" (for `let`/`mut`/`const`) or "in" (for `for`, where
; the positional ends at the keyword) is concatenated and re-lexed as one
; signature-mode span (so `record<a: int, b: string>` with spaces works); only the
; first token is the type, so `for x: int --help in [] {}` and `let x: int --help =
; 1` are UnknownType("int --help"). Reserved names are NameIsBuiltinVar.
; A <binding-pattern> destructures the value: `let {$name, size: $bytes} = $file`,
; `mut [$a, $b] = [1 2]`, `for [$k, $v] in $pairs {}`. With a "?" it is optional
; (`let {$a}? = null` binds `$a` to nothing). Its variables are new (mutable for
; `mut`), and it follows the binding rules of 7.6. A type after it covers the
; whole value, and its variables take their types from that type (`let {$x}:
; record<x: int> = $r`); without one they take theirs from the value's type. A value
; whose type can't fit the pattern (`let [$x] = 5`, `let {$a} = 5`) is a type error
; (semantic). For `const` nu evaluates the value and binds each variable; a value the
; pattern doesn't fit (`const {$a} = {b: 1}`) is "Pattern doesn't fit the value".
; nu: parse_signatures.rs:197 parse_var_with_opt_type (patterns: 206-236), 175
;     parse_annotation, 329 ensure_not_reserved_variable_name; parse_bindings.rs:81,
;     333 bind_const_pattern; parse_patterns.rs:50 parse_binding_pattern, 178
;     check_binding_type; parse_calls.rs:768 calculate_end_span
```

### 7.5 Import patterns

```ebnf
<import-pattern-tail> ::= { <member-name> } [ <glob> | <member-list> ]
<member-name>     ::= <string>                ; several names form a path through submodules
<glob>            ::= "*"                     ; only last
<member-list>     ::= "[" { <string> } "]"    ; only last; non-string items are silently
                                              ; dropped; a spread is WrongImportPattern
; a member that is not a string, "*" or a list (`null`, `5`, `{..}`) is
; WrongImportPattern; a `$var` member is SILENTLY IGNORED; anything after "*" or
; "[..]" is "... member can be only at the end of an import pattern"; a cell path
; on a list member (`[math].x`) is ignored
; nu reports each of these errors and goes on with the import (a wrong member
; dropped, the pattern ending before a misplaced one)
; After `use null` (a no-op) the members are parsed and then never looked at.
; Flags are looked for up to the first "--"; every item after it is a member.
; A spread as a member (`use m ...[a]`, `use m ...$names`, `export use m ...[a]`) is
; WrongImportPattern "cannot spread in an import pattern", and nu imports nothing.
; nu: parse_signatures.rs:25 parse_import_pattern, 74, 119; parse_module.rs:1337
;     parse_use (spread: 1414-1437), 1439
```

### 7.6 Patterns: match arms, bindings, assignments

```ebnf
<pattern>         ::= "_"
                    | <variable-pattern>
                    | <record-pattern>
                    | <list-pattern>
                    | <optional-pattern>
                    | <value-pattern>
<optional-pattern> ::= ( "_" | <variable-pattern> | <record-pattern> | <list-pattern> ) "?"
; an item of two bytes or more that ends in "?" and starts with "$", "{" or "[", or
; the word "_?", is optional: it also matches a missing field or item, binding its
; variables to nothing (`{a: $x?}`, `[$a, $b?]`, `{$a}?`). A bare word with "?"
; (`foo?`) is a string. Otherwise the first byte ("$", "{", "[") or the exact word
; "_" decides.
; The same patterns serve a `match` arm, a binding (`let`, `mut`, `const`, `for`, a
; closure's parameter: 7.1, 7.4) and the left side of an assignment (3.3). A
; binding or an assignment pattern may hold no <value-pattern>: a bare word is "A bare
; word in a pattern is a string, not a variable", any other literal (`1`, `"a"`,
; `(1)`, `null`) or a range "A destructuring pattern can't hold a literal"; and each
; variable may appear once ("`x` is bound twice in this pattern", `..$name` included).
; nu reports a pattern's errors and gives a pattern still.
; nu: parse_patterns.rs:40 parse_pattern, 50 parse_binding_pattern, 63
;     parse_assignment_pattern, 288 parse_pattern_in, 94 check_binding_pattern

<variable-pattern> ::= "$" 1*<identifier-byte>       ; reserved names are NameIsBuiltinVar
; in a match arm a variable already declared in the arm is reused, so both sides of
; an or-pattern bind the same one; in a binding every variable is new; in an
; assignment it is an existing `mut` variable (3.3)
; nu: parse_patterns.rs:405 parse_variable_pattern_helper

<value-pattern>   ::= <value>
; parse_value(Any) then eval_constant: literals, ranges, lists and records of
; constants, "(const subexpression)"; a non-constant is a PARSE error. "..foo" is a
; plain string value pattern. A range matches the numbers between its ends, so one
; with a step of its own (`1..3..9`, not `1..2..9`, whose step is the default) is "A
; range with a step isn't an interval"; one whose step counts down (`5..4..1`) is no
; range and fails to evaluate; one without a start (`..0`) starts at 0 and gets the
; warning RangePatternWithoutStart.
; nu: parse_patterns.rs:337 parse_value_pattern, 387; nu-protocol Range::check_interval

<pattern-default> ::= "=" <value>
; `pattern = default` makes the pattern optional, using the default for a missing
; field or item. The default is a <value-pattern> (a constant: `[$a, $b = x]` gives
; the string "x", `[$x = $y]` is an error) and must fit the pattern; a pattern with
; both "?" and a default is "A pattern can have `?` or a default, not both"; an "="
; with nothing after it is Expected("default value").
; nu: parse_patterns.rs:459 parse_default

<list-pattern>    ::= "[" { <list-pattern-item> } "]"
; lexed with "\n\r," as whitespace, then LITE-PARSED: ";" is an explicit error, "|"
; splits the items into commands and is dropped silently
<list-pattern-item> ::= ".."                  ; IgnoreRest
                    | "..$" 1*<identifier-byte>   ; Rest(var)
                    | <pattern> [ <pattern-default> ]    ; default: not in a match arm
; like a Rust slice pattern, a list pattern holds at most ONE ".." or "..$name", at
; any position; a second one is a PARSE error ("`..` can only be used once per list
; pattern"); a nested list has its own. Optional items (with "?" or a default) come
; last ("A required item can't follow an optional one") and not with a rest ("A list
; pattern can't have both `..` and optional items").
; In a match arm an "=" item is the string "=" (`[$k, =, $v]`) and takes no default.
; a redirection token is dropped (a list pattern lexes in code mode, not list mode:
; 1.4); an assignment-op item is a string pattern and, as in every lite parse, so is
; everything after it
; nu: parse_patterns.rs:515 parse_list_pattern, 499 parse_rest_pattern

<record-pattern>  ::= "{" { <record-pattern-item> } "}"
<record-pattern-item> ::= "$" 1*<identifier-byte> [ "?" ] [ <pattern-default> ]
                                                     ; shorthand: field bound to $name
                    | <field-token> ":" <pattern> [ <pattern-default> ]
                    | "..$" 1*<identifier-byte>      ; the other fields, as a record
; lexed with "\n\r," as whitespace and ":" special; every other token is a field
; token, and the one after it must be ":" (so `{a: 1; b: 2}` is "expected record"
; because the field ";" is followed by `b`, while `{; : 1}` parses). The field name
; is unquoted and unescaped as a record key is (`{"a b": $x}` matches the field `a
; b`). One "..$name" at most ("`..$name` can only be used once per record
; pattern"); a bare ".." is "A record pattern already ignores the fields it doesn't
; name". A default is allowed in a match arm too.
; nu: parse_patterns.rs:637 parse_record_pattern
```

### 7.7 Row conditions

```ebnf
<row-condition>   ::= <closure>
                    | <math-expression>
; the whole span is first tried as a closure (`{|x| ..}`, `{ .. }`, `{}`); otherwise,
; as for a brace item with a tail (`{}.a`, `{a: 1}.a`, 5.13), it is a math expression with a fresh `$it` in scope in which every bare-string
; left operand, and right operand of "and", "xor" and "or", also under `not`, becomes a
; cell path on `$it` (`size` -> `$it.size`, `a and not b`); the right operand of any
; other operator stays a value (`name == foo`).
; A plain `$var` or a cell path on another variable is returned as-is (a closure at
; run time); anything else must be bool-typed (TypeMismatch otherwise). `where` is
; parsed through its command signature, so `where` alone is MissingPositional and
; flags are flags.
; nu: parse_signatures.rs parse_row_condition, expand_to_cell_path;
;     parse_expressions.rs expand_row_condition_operands; nu-command filters/where_.rs
```

## 8. Shape-directed rules

The rules in this table are decided by nu-parser with information the text does
not carry. The keyword commands (6) have fixed signatures, which their rules spell
out, so the table concerns ordinary commands and what needs more than a signature.
Checks marked semantic in the rules above (types, mutability, existence) need such
information too.

| shape-directed rule | what nu-parser needs |
| --- | --- |
| positional argument shapes (`<positional>`) of ordinary commands | the command's signature |
| `--flag value` binding, unknown flags, short-flag batches, `-1` as flag or number, `null` as a flag value, values attached to a known external's short flags (`-j8`), for ordinary commands | the command's signature |
| the value an alias ending with a flag takes from its call (4) | the aliased command's signature |
| spread validity (rest param, named flags) | the command's signature |
| glob vs string vs filepath for bare words (5.7) | the command's signature |
| the arguments of a `--wrapped` command (6.3) | the command's signature |
| alias expansion and alias-subcommand heads (2.1, 4) | the alias declarations in scope |
| whether a head is an external call (`<unknown-head>`, 4); `^` required before an unknown command in an assignment rhs (3.3); `%name` must name a built-in | the declarations in scope and the built-in commands |
| type alias names (7.2) | the type aliases in scope |
| constant-ness of default values, completers, match value patterns and pattern defaults, `use` heads, `source` paths; the value of a `def` or `extern` flag; whether a `const` pattern fits its value; whether a completer's or attribute's command exists | constant evaluation, declarations |
| `where` bool typing, `try` handler types, column-name types, negation operand types, the type of an assignment or a typed `let`, the value a destructuring pattern takes, the type of a cell path on a typed value (5.13) | types |
| module, file, overlay and plugin resolution; variable existence and mutability (an assignment pattern's variables, 3.3) | files, the module table, the scope |
| the commands a `use`d module brings into scope (`use std/log; log info`) | module resolution |

## 9. What the text alone does not decide

nu-parser accepts or rejects the inputs below depending on information the text
does not carry: a command's signature, the declarations in scope, constant
evaluation, types or files. The grammar's syntactic rules do not decide them;
each entry says what nu does and what it needs. All were verified with `nu`
0.115.2 and again with a `nu` built from commit `24f1ad746`, and nu rejects each
example unless noted. Some of these nu reports as
syntax errors although the decision needs more than the text: after inline
`module spam { export const foo = 3 }` and `module eggs { export use spam foo }`,
`use eggs foo    foo` is WrongImportPattern (`foo` is a constant, not a
submodule), and `2 | skip 0x[01 23 45 67]` is InvalidLiteral (`skip` takes an
`int`).

- Positional counts and shapes of ordinary commands (the signature): `str foo`,
  `collect 1`, `def f [x] {}; f 1 2`, `f 1.0` for an `int` parameter, `f true` /
  `f null` for a `string` one, `f 0x[ff]`, `f 1..2`, `f $.a` for `int`,
  `2b | last 0x[01 23 45]`. nu accepts `f 0xzz` and `f [a]]` for a `string`
  parameter and `ls []]*` (a glob): a string or glob shape never tries the int or
  list parser, while as values of shape any the first is a number with invalid
  digits (5.2) and the others are lists with a `]` that closes nothing (5.14).
- Type aliases (the type aliases in scope): what a type name means. nu reports an
  unknown one as UnknownType (`def f [x: Pointt]`), one used above its `type`
  statement as TypeAliasUsedBeforeDefinition, one inside its own definition as
  TypeAliasSelfReference, and `Point<int>` for an alias as TypeAliasWithParams. A
  name no alias has is still a type when some command declares it as an input or
  output type: a custom value type such as `semver` or a plugin's
  `polars_dataframe` (`find_custom_type`).
- Negating a value that holds no number (types): `let s = 'a'; -$s` is
  OperatorUnsupportedType (5.1).
- Flags of ordinary commands (the signature): unknown long or short flags
  (`foo --unknown`, `ls -lx`, `ls ---all`, `ls --=a`), also those of an
  `extern --strict` command (6.3); `--flag` without its value; `--switch=5`;
  `--switch 1`; a non-last short flag taking a value.
- Negative numbers (the signature): `echo -1`, `echo -.5`, `echo -1kb`,
  `echo -..3`, `ls -1`, `f -1` for a `string`/`any` parameter are "doesn't have
  flag"; `f -1` for an `int`/`number` parameter is a number, which nu accepts.
  After a keyword (`return -1`) it is an error (6.1).
- Spreads (the signature, the scope): a spread without a rest parameter or named
  flags; `...$x` with an undefined `$x`; any undefined variable.
- Constant evaluation: non-constant defaults (`[x = (random int)]`) and completers
  (`x: string@(1 + 1)`), non-constant match value patterns (`match 1 { (random int)
  => 1 }`), non-constant `use`/`source` arguments (`use $x`, `source $x`), `const x
  = ls`. A flag of `def` or `extern` whose value is not `true` or `false` (`def
  --wrapped=$c`, `--env=(1 == 1)`): nu evaluates it, and the checks of the rest
  parameter's type and of a `--help` flag depend on the value of `--wrapped` (6.3,
  7.1): `const c = true; def --wrapped=$c f [...r: int] {}` is a type error.
- Existence (the declarations): a completer's command (`x: string@"unknown cmd"`)
  and an attribute's `attr <name>` command (`@nonexistent 1`), both of which may
  come from a `use`d module.
- Type checks (types): `where 5`, `where [1]`, `where 1 + 1`, `where -- 1`;
  `let x: int = "a"`; `$x ++= [1]` on an int; io-type mismatches;
  `try {} catch (ls)`; a column name that is a variable of the wrong type;
  `ls | overlay list`; `module -- {}`; the value of a keyword command's flag
  (`overlay hide --keep-env=1 o`, `overlay hide -ke o`, where `o` is the value) and
  a record where a Boolean is wanted (`def f [] {} --help={a: 1}`).
- Module, file, overlay and plugin resolution (files): `module m` with no file,
  `use ''`, `use std a *` where `a` is not a submodule, `use eggs foo foo` where
  `foo` is not a module, `use -- x`, `hide std *`, `overlay hide zero`,
  `plugin use x` with no such plugin, `source x.nu` with no such file. nu opens and
  parses the file a `use` names, whatever it is, and reports the errors inside it
  (`use ~/.cargo/bin/nu_plugin_query` reads a binary).
- The commands in scope (the declarations and the built-in commands): whether a
  head is an external command (4), with what follows from it (`^` required in an
  assignment rhs, external arguments, `cmd [a].0` unclosed), and whether `%name`
  is a built-in. An `else` at the head of a call is ElseOnNewLine only when no
  command `else` is in scope: nu accepts `def else [] {}; else`.
- The commands a `use`d module brings into scope (module resolution): after
  `use std/log` or `module m { export def f [] {} }; use m`, nu resolves
  `log info` and `m f` as calls (without the `use` they are external commands)
  and checks their arguments by signature: `use std/log; log info "x"=`,
  `use std/assert; assert equal 'a'"a"`. Import patterns that need the module's
  contents: `use eggs foo foo` after inline modules, `use std/math PI PI`,
  `use m "sub cmd" "sub cmd"`.
- Variable existence (the scope) decides a leading range: nu reads `..$x` as a
  range when `$x` exists and as an external command when it does not, so it
  accepts `..$$ a` and `..$x# a` as external commands when the variable does not
  exist. The same decides an alias target: `alias zz = 0..$x.len` names an
  external command when `$x` does not exist and is CantAliasExpression when it
  does. And an env shorthand: `FOO=$1` alone is an external command when `$1`
  does not exist.
- Words that a glob or string shape takes (the signature): a positional of an
  ordinary command whose signature wants a glob or a string takes any word, so nu
  accepts `ls 0b2` and `ls [a-d]:1` (`echo 0b2` and `echo [a-d]:1`, whose
  positional is `any`, are rejected), and likewise `glob "[!cCbMs]*"#`,
  `glob "**/*.txt": --follow-symlinks`, `glob "[A-Z]*"..`, `bytes split 0x$[20]`,
  `bytes split 0x[$20]` and `run-external "echo"..`. The other way round, nu
  rejects what an int shape refuses (`skip`, `first`, `last`, `take`, `drop`,
  `chunks` with `0x[..]`, `bytes add --index 0x[AA BB]`, `bits shr 0x[4f f4]`,
  `bytes at ..-4 ..-4`) and what a cell-path shape refuses (`get home!] path!`,
  `group-by foo?$`). The same goes
  for custom commands of the file: `def f [x: int] {}; f "a"`, `f {a: 1}` where a
  string is wanted, an extra positional, and a positional before the rest of a
  wrapped command (`def --wrapped f [x = "a", ...r] {}; f 'x'$`, where nu parses
  `'x'$` with the shape of `x`; in `[...r string]` the `string` is such a
  positional). `do {a: 1}` is the built-in form of this: a record where a closure
  is wanted.
- A `%` alias target with a computed name (the engine's declarations):
  `alias zz = %(1 + 1)`, `alias zz = % ('echo') x`. nu makes a dynamic `%` call a
  placeholder call to declaration 0, which in `nu`'s engine is `alias`, so
  `parse_alias` reports CantAliasKeyword for an alias of `alias`. nu accepts
  `alias zz = %ls`.
- A record spread whose variable nu has typed as a record (types) keeps the
  record's type, so `let r = {b: 2}; if true { a: 1, ...$r }` is a type error
  (5.13 <block>).
- A cell path on a value whose type nu knows has the type of the member it names
  (types; the option `cell-path-types`, on by default): `if true {a: 1}.a`, `let r =
  {a: 1}; if true $r.a` and `try {a: 1}.a` are type errors, and so is `(ls).0..5`,
  a range whose bound is a record (OperatorUnsupportedType).
- Destructuring (types, the scope, constant evaluation): a value whose type can't fit
  the pattern (`let [$x] = 5`, `let x: int = 1; let {$a} = $x`); a `const` value the
  pattern doesn't fit (`const {$a} = {b: 1}`, "Pattern doesn't fit the value"); an
  assignment pattern whose variable doesn't exist (`[$a] = [1]`) or isn't `mut` (`let
  a = 1; [$a] = [2]`).
- The arguments of a command's declared parameters (the signature): `def f [x:
  cell-path] {}; f {}` is a type error, `{}` being no cell path (5.13); `extern make
  [-j: int]; make -jabc` is "expected int", and so is `null` for a known external's
  flag (`extern make [--x: int]; make --x null`, 4); `alias h = into int --radix; h`
  is MissingFlagParam.

### 9.1 Cross-check against two independent grammars

The pest grammar in this repository (`pest/nushell.pest`) and the tree-sitter
grammar (`grammar.js` of `nushell/tree-sitter-nu`) were read as a second opinion
on what constructs exist. Every construct they define that nu-parser actually
accepts is covered above. Constructs they define that nu-parser does **not**
accept (verified with 0.115.2): pest's `def-env`, `let-env`, `d"..."` dates,
`[expr]` indexing, `||`/`&&` operators, `\uXXXX` escapes, `zb`/`month`/`yr`/`dec`
units and `foo(1, 2)` calls; tree-sitter's twelve extra type names (`decimal`,
`cond`, `expr`, `one-of`, ...), `1...` ranges, `\uXXXX`, an optional `:` before
return types, `-x=v` short flags with values and completers inside `list<...>`.
tree-sitter's compact `±hhmm` offsets, which 0.115.2 refused, nu accepts since its
datetime reader moved to jiff (5.4). Constructs nu has that both grammars lack: `%`
sigil calls, `..=`, `has`/`not-has`, raw strings, the `external_arg` type,
`@attributes`, `export-env` and spreads (pest).

## 10. Keeping this file true

The corpus in this repository checks the grammar against nu-parser:

- `corpus/` holds Nushell inputs. `corpus/fixtures/{accept,reject}/<area>/<name>.nu`
  are small inputs: an accept fixture is one the grammar's syntactic rules
  accept, a reject fixture one they do not. `corpus/files/` holds real files
  (std modules, the default config, `kitchen_sink.nu`, ...), `corpus/snippets/`
  the command examples and the book's code blocks (regenerated by
  `tools/extract-corpus.nu`), and `corpus/generated/` generated input sets (flag
  values, alias targets, range bounds). `corpus/expected/` records nu-parser's
  verdict for every input.
- `harness/` is a Rust crate pinned to a nushell git rev in `harness/Cargo.toml`.
  `cargo test` in `harness/` parses every corpus input with nu-parser, in the `nu`
  binary's engine, and compares the verdicts with `corpus/expected/`;
  `UPDATE_EXPECTED=1 cargo test` rewrites the expectations.

To keep this file true:

- Re-verify a single rule by writing an input to a file and running
  `open --raw f | nu-check`.
- When nushell moves, bump the rev in `harness/Cargo.toml`, run the harness and
  review every changed verdict. Update the affected rules and their `; nu:` lines,
  and the commit and date in the first paragraph of this file, from which the
  generated files take theirs.
- Add a corpus input for each new construct and each fixed behaviour.
- After changing this file, regenerate the derived files: `nu tools/gen-grammar.nu`
  writes `grammar.bnf` and `grammar.ebnf`, `ebnf2railroad --lint grammar.ebnf
  --no-target` checks the EBNF, and `ebnf2railroad --title "Nushell Grammar"
  grammar.ebnf -o grammar.html` renders the diagrams. `nu tools/gen-grammar.nu
  --check` tells whether the generated files are stale.

## Appendix A. Character classes and shared vocabulary

Names used by several sections, defined once here (after the grammar so that
`<source-file>` is the first rule, the start symbol, in the derived files). Nushell source is bytes;
"byte" means one byte of UTF-8.

```ebnf
<digit>           ::= "0" | "1" | "2" | "3" | "4" | "5" | "6" | "7" | "8" | "9"
<ascii-digit>     ::= <digit>
<ascii-letter>    ::= <a byte in "A".."Z" or "a".."z">
<digit-2>         ::= "0" | "1"
<digit-8>         ::= <digit-2> | "2" | "3" | "4" | "5" | "6" | "7"
<digit-10>        ::= <digit>
<digit-16>        ::= <digit> | "a" | "b" | "c" | "d" | "e" | "f" | "A" | "B" | "C" | "D" | "E" | "F"
<hex>             ::= <digit-16>
<radix-digit>     ::= <digit-2> | <digit-8> | <digit-16>      ; the digits of the literal's own radix
<char>            ::= <one UTF-8 encoded character>
<short-char>      ::= <char>                 ; for <short-flag-param> it must also be an <identifier-byte>
<any-chars>       ::= { <any byte> }
<additional-whitespace> ::= <the bytes the construct being lexed treats as whitespace (1.4)>
<bare-char>       ::= <any byte the lexer lets into an item in the current context (1.3)>
<dq-char>         ::= <any byte except "\">
<dq-text>         ::= { <dq-char> | <escape> }                ; text between the "(...)" parts of $"..."
<sq-text>         ::= { <any byte except "'"> }
<bare-text>       ::= { <bare-char> }                         ; text between the "(...)" parts of a bare word
<bare-glob>       ::= 1*<bare-char>                           ; an external word with no quote, paren or backtick
<shebang>         ::= "#!" { <any byte except "\n"> }
<word>            ::= <bare-word>                             ; one unquoted item (5.6)

; Kinds of item, named by their first byte (each is one <item>, 1.3).
<var-item>        ::= <dollar-expr>                           ; starts with "$" (5.9)
<paren-item>      ::= <paren-expr>                            ; starts with "(" (5.12)
<bracket-item>    ::= <bracket-expr>                          ; starts with "[" (5.1)
<brace-item>      ::= <brace-expr>                            ; starts with "{" (5.13)
<item-rest>       ::= <the text of an item after its first byte>

; Bodies of bracketed items (the text between the delimiters).
<list-body>       ::= { <list-sep> } { <list-item> { <list-sep> } }
<list-or-table-body> ::= <the interior of a list-or-table item (5.14)>
<record-body>     ::= { <record-sep> } { <record-entry> { <record-sep> } }

; Names used across sections.
<expression>      ::= <pipeline-element>                      ; parse_expression (3.1)
<expression-of-one-item> ::= <expression>                     ; restricted to exactly one item
<value-of-shape>  ::= <value>                                 ; parsed with the SyntaxShape of its argument position (needs the signature)
<external-arg>    ::= <ext-arg>                               ; (4)
<keyword-word>    ::= <the keyword a SyntaxShape::Keyword names: "in", "else", "catch", "finally", "as">
<builtin-head>    ::= <call-head>                             ; must name a built-in command
<filepath>        ::= <string>                                ; a file path (semantic)
<field-token>     ::= <bare-word> | <double-quoted> | <single-quoted> | <backtick-quoted>   ; unquoted as a record key (7.6)
<where-expr>      ::= <where>                                 ; (6.6, 7.7)
<run-expr>        ::= <call>                                  ; "run" parsed as an ordinary call
<statement-in-pipeline-error> ::= <pipeline-forbidden-head>        ; (6.1)
```
