// std/parser — parser combinator library.
//
// The `Parser` trait is parameterised over the result type `T`:
//
//     trait Parser(Self, T) {
//         fn parse(self: &Self, input: *str) !(T, *str);
//         fn peek(self: &Self, input: &str) !T;
//     }
//
// `parse` takes a mutable string pointer (`*str`); on success it
// advances `input.*` past the consumed bytes and returns the matched
// value (typed `T`) together with the same `input` pointer for fluent
// chaining. Tokenisers like `Literal` and `Digit` set `T = str`
// (returning a 0-copy slice of the underlying buffer). Higher-level
// parsers can pick any `T` — e.g. a JSON value parser implements
// `Parser(JsonValue)` and returns a structured tree node.
//
// `peek` takes an *immutable* `&str` reference and never advances the
// caller's cursor. It runs the same matching logic over a local copy
// of the input and reports what would have been matched (or an error
// if the grammar would not have matched), so callers can probe a
// grammar without committing.

const { array } = @import std.collections.array;

@export error parser_err {
    unexpected_eof,
    expected_literal,
    expected_digit,
    expected_alpha,
    expected_whitespace,
    expected_one_of,
    expected_none_of,
    no_match,
    value_out_of_range,
}

// Parsers consume a byte view (`&[u8]`) cursor — `*&[u8]` lets `parse`
// advance the cursor in place. Matched spans are returned as `&[u8]`
// views into the original buffer; ownership stays with whoever owns
// the input. Parsers that need an owned representation (e.g. building
// a heap tree from the matched bytes) explicitly construct one.
@export trait Parser(
    @compile Self: type,
    @compile T: type
) {
    fn parse(const self: &Self, const input: *&[u8]) !T;
    fn peek(const self: &Self, const input: &[u8]) !T;
}

// --- tokenisers (`Parser(&[u8])`) ------------------------------------

@export struct Literal(@implements Parser(&[u8])) {
    // Borrowed bytes view — Literal doesn't own its expected bytes,
    // so it can be cheaply constructed from string literals or
    // re-borrowed from another struct's owned str without aliasing
    // the owner's heap buffer.
    expected: &[u8],

    fn Parser(&[u8]).parse(const self: &Literal, const input: *&[u8]) !&[u8] {
        if input.len < self.expected.len {
            return parser_err.expected_literal;
        }
        const candidate = input.*[0..self.expected.len];
        if candidate == self.expected {
            input.* = input.*[self.expected.len..input.len];
            return candidate;
        }
        parser_err.expected_literal
    }

    fn Parser(&[u8]).peek(const self: &Literal, const input: &[u8]) !&[u8] {
        var cursor = input;
        self.parse(&cursor)
    }
}

@export fn literal(const expected: &[u8]) Literal {
    Literal { expected: expected }
}

@export struct TakeAny(@implements Parser(&[u8])) {
    fn Parser(&[u8]).parse(const self: &TakeAny, const input: *&[u8]) !&[u8] {
        if input.len == 0 {
            return parser_err.unexpected_eof;
        }
        const matched = input.*[0..1];
        input.* = input.*[1..input.len];
        matched
    }

    fn Parser(&[u8]).peek(const self: &TakeAny, const input: &[u8]) !&[u8] {
        var cursor = input;
        self.parse(&cursor)
    }
}

@export fn take_any() TakeAny {
    TakeAny {}
}

@export struct TakeN(@implements Parser(&[u8])) {
    n: usize,

    fn Parser(&[u8]).parse(const self: &TakeN, const input: *&[u8]) !&[u8] {
        if input.len < self.n {
            return parser_err.unexpected_eof;
        }
        const matched = input.*[0..self.n];
        input.* = input.*[self.n..input.len];
        matched
    }

    fn Parser(&[u8]).peek(const self: &TakeN, const input: &[u8]) !&[u8] {
        var cursor = input;
        self.parse(&cursor)
    }
}

@export fn take_n(const n: usize) TakeN {
    TakeN { n: n }
}

@export struct TakeUntil(@implements Parser(&[u8])) {
    byte: u8,

    fn Parser(&[u8]).parse(const self: &TakeUntil, const input: *&[u8]) !&[u8] {
        const view = input.*;
        var i = view.len;
        for j in 0..view.len {
            if view.ptr[j] == self.byte { i = j; break; }
        }
        if i == 0 {  return parser_err.no_match; }
        const matched = view[0..i];
        input.* = view[i..view.len];
        matched
    }

    fn Parser(&[u8]).peek(const self: &TakeUntil, const input: &[u8]) !&[u8] {
        var cursor = input;
        self.parse(&cursor)
    }
}

@export fn take_until(const byte: u8) TakeUntil {
    TakeUntil { byte: byte }
}

// Consume bytes until the multi-byte sequence `needle` appears in the
// input — the needle itself is NOT consumed.
@export struct TakeUntilStr(@implements Parser(&[u8])) {
    needle: &[u8],

    fn Parser(&[u8]).parse(const self: &TakeUntilStr, const input: *&[u8]) !&[u8] {
        if self.needle.len == 0 {
            return parser_err.no_match;
        }
        var i: usize = 0;
        while i + self.needle.len <= input.len {
            var matched = true;
            for j in 0..self.needle.len {
                if (input.*).ptr[i + j] != self.needle.ptr[j] {
                    matched = false;
                    break;
                }
            }
            if matched {
                if i == 0 {
                    return parser_err.no_match;
                }
                const span = input.*[0..i];
                input.* = input.*[i..input.len];
                return span;
            }
            i += 1;
        }
        parser_err.no_match
    }

    fn Parser(&[u8]).peek(const self: &TakeUntilStr, const input: &[u8]) !&[u8] {
        var cursor = input;
        self.parse(&cursor)
    }
}

@export fn take_until_str(const needle: &[u8]) TakeUntilStr {
    TakeUntilStr { needle: needle }
}

// Consume bytes up to (but not including) the next `\n` or end of input.
// Always succeeds — returns an empty matched span when already at EOL/EOF.
@export struct TakeUntilEndOfLine(@implements Parser(&[u8])) {
    fn Parser(&[u8]).parse(const self: &TakeUntilEndOfLine, const input: *&[u8]) !&[u8] {
        var i = input.len;
        for j in 0..input.len {
            if (input.*).ptr[j] == '\n' { i = j; break; }
        }
        const span = input.*[0..i];
        input.* = input.*[i..input.len];
        span
    }

    fn Parser(&[u8]).peek(const self: &TakeUntilEndOfLine, const input: &[u8]) !&[u8] {
        var cursor = input;
        self.parse(&cursor)
    }
}

@export fn take_until_end_of_line() TakeUntilEndOfLine {
    TakeUntilEndOfLine {}
}

// Consume bytes up to and INCLUDING the next CRLF (`\r\n`); returns
// the content view with the terminator stripped. The canonical
// "read one HTTP-style line" helper — saves the
// `take_until_str("\r\n") + literal("\r\n")` two-step in sequences.
// Errors with `no_match` if there's no `\r\n` before EOF; empty
// lines (`\r\n` at the cursor) match and return an empty span.
@export struct TakeLine(@implements Parser(&[u8])) {
    fn Parser(&[u8]).parse(const self: &TakeLine, const input: *&[u8]) !&[u8] {
        var i: usize = 0;
        while i + 1 < input.len {
            if (input.*).ptr[i] == '\r' && (input.*).ptr[i + 1] == '\n' {
                const content = input.*[0..i];
                input.* = input.*[i + 2..input.len];
                return content;
            }
            i = i + 1;
        }
        parser_err.no_match
    }

    fn Parser(&[u8]).peek(const self: &TakeLine, const input: &[u8]) !&[u8] {
        var cursor = input;
        self.parse(&cursor)
    }
}

@export fn take_line() TakeLine {
    TakeLine {}
}

// A quoted string with backslash-escape handling. Matches
//     <quote> ( <escape> <any-byte> | <any-byte-except-quote> )* <quote>
// Returns the unquoted content (the bytes between the delimiters);
// the opening and closing quotes are consumed but not included.
@export struct EscapedString(@implements Parser(&[u8])) {
    quote: u8,
    escape: u8,

    fn Parser(&[u8]).parse(const self: &EscapedString, const input: *&[u8]) !&[u8] {
        if input.len == 0 || (input.*).ptr[0] != self.quote {
            return parser_err.no_match;
        }
        var i: usize = 1;
        while i < input.len {
            const c = (input.*).ptr[i];
            if c == self.quote {
                const content = input.*[1..i];
                input.* = input.*[i + 1..input.len];
                return content;
            }
            if c == self.escape {
                if i + 1 >= input.len {
                    return parser_err.no_match;
                }
                i += 2;
                continue;
            }
            i += 1;
        }
        parser_err.no_match
    }

    fn Parser(&[u8]).peek(const self: &EscapedString, const input: &[u8]) !&[u8] {
        var cursor = input;
        self.parse(&cursor)
    }
}

@export fn escaped_string(const quote: u8, const escape: u8) EscapedString {
    EscapedString { quote: quote, escape: escape }
}

@export struct SkipWhile(@implements Parser(&[u8])) {
    byte: u8,

    fn Parser(&[u8]).parse(const self: &SkipWhile, const input: *&[u8]) !&[u8] {
        var i = input.len;
        for j in 0..input.len {
            if (input.*).ptr[j] != self.byte { i = j; break; }
        }
        // "Skip zero or more": no leading run is a successful no-op
        // (matching `whitespace0`), not an error — callers use this to
        // tolerate optional padding.
        const matched = input.*[0..i];
        input.* = input.*[i..input.len];
        matched
    }

    fn Parser(&[u8]).peek(const self: &SkipWhile, const input: &[u8]) !&[u8] {
        var cursor = input;
        self.parse(&cursor)
    }
}

@export fn skip_while(const byte: u8) SkipWhile {
    SkipWhile { byte: byte }
}

@export struct OneOf(@implements Parser(&[u8])) {
    chars: &[u8],

    fn Parser(&[u8]).parse(const self: &OneOf, const input: *&[u8]) !&[u8] {
        if input.len == 0 {
            return parser_err.unexpected_eof;
        }
        for ch in self.chars {
            if (input.*).ptr[0] == ch {
                const matched = input.*[0..1];
                input.* = input.*[1..input.len];
                return matched;
            }
        }
        parser_err.expected_one_of
    }

    fn Parser(&[u8]).peek(const self: &OneOf, const input: &[u8]) !&[u8] {
        var cursor = input;
        self.parse(&cursor)
    }
}

@export fn one_of(const chars: &[u8]) OneOf {
    OneOf { chars: chars }
}

@export struct NoneOf(@implements Parser(&[u8])) {
    chars: &[u8],

    fn Parser(&[u8]).parse(const self: &NoneOf, const input: *&[u8]) !&[u8] {
        if input.len == 0 {
            return parser_err.unexpected_eof;
        }
        for ch in self.chars {
            if (input.*).ptr[0] == ch {
                return parser_err.expected_none_of;
            }
        }
        const matched = input.*[0..1];
        input.* = input.*[1..input.len];
        matched
    }

    fn Parser(&[u8]).peek(const self: &NoneOf, const input: &[u8]) !&[u8] {
        var cursor = input;
        self.parse(&cursor)
    }
}

@export fn none_of(const chars: &[u8]) NoneOf {
    NoneOf { chars: chars }
}

@export struct Digit(@implements Parser(&[u8])) {
    fn Parser(&[u8]).parse(const self: &Digit, const input: *&[u8]) !&[u8] {
        if input.len == 0 {
            return parser_err.unexpected_eof;
        }
        if (input.*).ptr[0] >= '0' && (input.*).ptr[0] <= '9' {
            const matched = input.*[0..1];
            input.* = input.*[1..input.len];
            return matched;
        }
        parser_err.expected_digit
    }

    fn Parser(&[u8]).peek(const self: &Digit, const input: &[u8]) !&[u8] {
        var cursor = input;
        self.parse(&cursor)
    }
}

@export fn digit() Digit {
    Digit {}
}

@export struct Alpha(@implements Parser(&[u8])) {
    fn Parser(&[u8]).parse(const self: &Alpha, const input: *&[u8]) !&[u8] {
        if input.len == 0 {
            return parser_err.unexpected_eof;
        }
        const c = (input.*).ptr[0];
        if (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') {
            const matched = input.*[0..1];
            input.* = input.*[1..input.len];
            return matched;
        }
        parser_err.expected_alpha
    }

    fn Parser(&[u8]).peek(const self: &Alpha, const input: &[u8]) !&[u8] {
        var cursor = input;
        self.parse(&cursor)
    }
}

@export fn alpha() Alpha {
    Alpha {}
}

@export struct Whitespace(@implements Parser(&[u8])) {
    fn Parser(&[u8]).parse(const self: &Whitespace, const input: *&[u8]) !&[u8] {
        if input.len == 0 {
            return parser_err.unexpected_eof;
        }
        const c = (input.*).ptr[0];
        if c == ' ' || c == '\t' || c == '\n' || c == '\r' {
            const matched = input.*[0..1];
            input.* = input.*[1..input.len];
            return matched;
        }
        parser_err.expected_whitespace
    }

    fn Parser(&[u8]).peek(const self: &Whitespace, const input: &[u8]) !&[u8] {
        var cursor = input;
        self.parse(&cursor)
    }
}

@export fn whitespace() Whitespace {
    Whitespace {}
}

// Zero or more whitespace characters. Always succeeds.
@export struct Whitespace0(@implements Parser(&[u8])) {
    fn Parser(&[u8]).parse(const self: &Whitespace0, const input: *&[u8]) !&[u8] {
        var i = input.len;
        for j in 0..input.len {
            if !is_ws_byte((input.*).ptr[j]) { i = j; break; }
        }
        const matched = input.*[0..i];
        input.* = input.*[i..input.len];
        matched
    }

    fn Parser(&[u8]).peek(const self: &Whitespace0, const input: &[u8]) !&[u8] {
        var cursor = input;
        self.parse(&cursor)
    }
}

@export fn whitespace0() Whitespace0 {
    Whitespace0 {}
}

// One or more whitespace characters. Fails when the first byte isn't whitespace.
@export struct Whitespace1(@implements Parser(&[u8])) {
    fn Parser(&[u8]).parse(const self: &Whitespace1, const input: *&[u8]) !&[u8] {
        if input.len == 0 || !is_ws_byte((input.*).ptr[0]) {
            return parser_err.expected_whitespace;
        }
        var i = input.len;
        for j in 1..input.len {
            if !is_ws_byte((input.*).ptr[j]) { i = j; break; }
        }
        const matched = input.*[0..i];
        input.* = input.*[i..input.len];
        matched
    }

    fn Parser(&[u8]).peek(const self: &Whitespace1, const input: &[u8]) !&[u8] {
        var cursor = input;
        self.parse(&cursor)
    }
}

@export fn whitespace1() Whitespace1 {
    Whitespace1 {}
}

fn is_ws_byte(const b: u8) bool {
    b == ' ' || b == '\t' || b == '\n' || b == '\r'
}

// Matches end of input.
@export struct Eof(@implements Parser(&[u8])) {
    fn Parser(&[u8]).parse(const self: &Eof, const input: *&[u8]) !&[u8] {
        if input.len > 0 {
            return parser_err.no_match;
        }
        input.*
    }

    fn Parser(&[u8]).peek(const self: &Eof, const input: &[u8]) !&[u8] {
        if input.len > 0 {
            return parser_err.no_match;
        }
        input
    }
}

@export fn eof() Eof {
    Eof {}
}

// --- combinators ------------------------------------------------------
//
// `Sequence`, `Many`, `Many1`, `OptionalParser`, and `Delimited` are
// fixed at `Parser(str)`: they operate over tokenisers and surface the
// consumed span. `Choice(T)` is the only combinator that's polymorphic
// in `T`, so callers can do `choice(.(literal("true"), literal("false")))`
// (T = str) or `choice(.(null_value(), bool_value(), …))` (T =
// JsonValue) with the same syntax.

// `Sequence(Ts, Ps)` — runs each parser in `Ps` in order, threading the
// cursor, and returns the per-parser results as a heterogeneous
// `tuple(Ts)`. Callers can destructure to grab the value(s) they care
// about and drop the rest with `_`:
//
//     const { _, value, _ } = sequence(.(
//         whitespace0(), inner_parser(), whitespace0(),
//     )).parse(input)!;
//
// On failure of any sub-parser, the error propagates and the cursor is
// left at the point of failure (no automatic rewind). Use `Choice` or
// explicit save/restore when probe-and-backtrack semantics matter.
@export struct Sequence(
    @compile Ts: [type],
    @compile Ps: [type(Parser(Ts))],
    @implements Parser(tuple(Ts)),
) {
    parsers: tuple(Ps),

    fn Parser(tuple(Ts)).parse(const self: &Sequence(Ts, Ps), const input: *&[u8]) !tuple(Ts) {
        @compile for p in self.parsers {
            p.parse(input)!
        }
    }

    fn Parser(tuple(Ts)).peek(const self: &Sequence(Ts, Ps), const input: &[u8]) !tuple(Ts) {
        var cursor = input;
        self.parse(&cursor)
    }
}

@export fn sequence(
    @compile Ts: [type],
    @compile Ps: [type(Parser(Ts))],
    const parsers: tuple(Ps),
) Sequence(Ts, Ps) {
    Sequence(Ts, Ps) { parsers: parsers }
}

// `Choice(T, Ps)` — picks the first parser in `Ps` whose `parse`
// succeeds. Polymorphic in `T`: callers can do
// `choice(.(literal("true"), literal("false")))` (T = str) or
// `choice(.(null_value(), bool_value(), …))` (T = JsonValue) with the
// same syntax — `T` and `Ps` are inferred from the runtime tuple's
// element types via the `[type(Parser(T))]` constraint.
@export struct Choice(
    @compile T: type,
    @compile Ps: [type(Parser(T))],
    @implements Parser(T),
) {
    parsers: tuple(Ps),

    fn Parser(T).parse(const self: &Choice(T, Ps), const input: *&[u8]) !T {
        @compile for p in self.parsers {
            if ok(r) = p.parse(input) { return r; }
        }
        parser_err.no_match
    }

    fn Parser(T).peek(const self: &Choice(T, Ps), const input: &[u8]) !T {
        var cursor = input;
        self.parse(&cursor)
    }
}

@export fn choice(
    @compile T: type,
    @compile Ps: [type(Parser(T))],
    const parsers: tuple(Ps),
) Choice(T, Ps) {
    Choice(T, Ps) { parsers: parsers }
}

// Match `left` then everything up to the leading byte of `right`, then
// `right`. Returns the whole matched span including delimiters.
@export struct Delimited(@implements Parser(&[u8])) {
    left: &[u8],
    right: &[u8],

    fn Parser(&[u8]).parse(const self: &Delimited, const input: *&[u8]) !&[u8] {
        const start_ptr = (input.*).ptr;
        const start_len = input.len;
        literal(self.left).parse(input)!;
        take_until(self.right.ptr[0]).parse(input)!;
        literal(self.right).parse(input)!;
        slice(u8) { ptr: start_ptr, len: start_len - input.len }
    }

    fn Parser(&[u8]).peek(const self: &Delimited, const input: &[u8]) !&[u8] {
        var cursor = input;
        self.parse(&cursor)
    }
}

@export fn delimited(const left: &[u8], const right: &[u8]) Delimited {
    Delimited { left: left, right: right }
}

// Match the inner parser between `range.start` and `range.end - 1` times
// (exclusive upper, matching range-literal convention). The first
// `range.start` matches are required — a failure there propagates as an
// error. After that, parsing greedily continues while `parser.parse`
// succeeds, stopping early if the count reaches `range.end` or the inner
// parser fails (in which case the input is rewound to before the failed
// attempt).
//
// Common forms:
//   repeat(0.., p) — zero or more (formerly `many(.(p))`)
//   repeat(1.., p) — one or more  (formerly `many1(.(p))`)
//   repeat(2..5, p) — at least 2, at most 4
//   repeat(..3, p) — at most 2 (open lower bound is 0)
@export struct Repeat(
    @compile P: type(Parser(&[u8])),
    @implements Parser(&[u8]),
) {
    parser: P,
    bounds: range,

    fn Parser(&[u8]).parse(const self: &Repeat(P), const input: *&[u8]) !&[u8] {
        const start_ptr = (input.*).ptr;
        const start_len = input.len;
        // Required minimum: any failure here propagates.
        for _ in 0..self.bounds.start {
            self.parser.parse(input)!;
        }
        // Greedy optional remainder: stop on first failure (rewind that
        // attempt) or when the total count reaches the exclusive upper
        // bound. The range convention counts ALLOWED totals — `0..3`
        // permits {0, 1, 2} matches — so the greedy loop tops out at
        // `end - 1` total, not `end`. Guard the `- 1` against the
        // degenerate `..0` range (end == 0 allows nothing extra).
        if self.bounds.end > self.bounds.start {
            for _ in self.bounds.start..self.bounds.end - 1 {
                const saved_ptr = (input.*).ptr;
                const saved_len = input.len;
                if err(_) = self.parser.parse(input) {
                    input.* = slice(u8) { ptr: saved_ptr, len: saved_len };
                    break;
                }
            }
        }
        slice(u8) { ptr: start_ptr, len: start_len - input.len }
    }

    fn Parser(&[u8]).peek(const self: &Repeat(P), const input: &[u8]) !&[u8] {
        var cursor = input;
        self.parse(&cursor)
    }
}

@export fn repeat(
    @compile P: type(Parser(&[u8])),
    const bounds: range,
    const parser: P,
) Repeat(P) {
    Repeat(P) { parser: parser, bounds: bounds }
}

// `Span(T, P)` runs `parser` and returns the consumed span as a `str`,
// discarding whatever value the inner parser actually produced. Lifts
// arbitrary `Parser(T)` combinators into `Parser(str)` when only the
// matched input bytes are interesting — most often used to wrap a
// heterogeneous `sequence(.(...))` whose elements you don't need
// individually (e.g. JSON number recognition: a few alternatives
// chained together, then the consumed slice is the number literal).
@export struct Span(
    @compile T: type,
    @compile P: type(Parser(T)),
    @implements Parser(&[u8]),
) {
    parser: P,

    fn Parser(&[u8]).parse(const self: &Span(T, P), const input: *&[u8]) !&[u8] {
        const start_ptr = (input.*).ptr;
        const start_len = input.len;
        self.parser.parse(input)!;
        const consumed = start_len - input.len;
        slice(u8) { ptr: start_ptr, len: consumed }
    }

    fn Parser(&[u8]).peek(const self: &Span(T, P), const input: &[u8]) !&[u8] {
        var cursor = input;
        self.parse(&cursor)
    }
}

@export fn span(
    @compile T: type,
    @compile P: type(Parser(T)),
    const parser: P,
) Span(T, P) {
    Span(T, P) { parser: parser }
}

// `Separated(T, U, P, S)` matches zero or more `P` elements separated
// by `S`, collecting the `P` results into an `array(T)`. The separator
// match (of type `U`) is discarded — the array contains only element
// values. `U` is left abstract so callers can use any combinator as
// the separator (commonly `sequence(.(whitespace0(), literal(","),
// whitespace0()))`, which is a `Parser(tuple(str, str, str))`).
//
// If the first element fails, returns an empty array (never errors).
// After the first element, a failed separator OR a failed element
// rewinds to before the failed step, leaving the cursor positioned so
// a closing-delimiter parser (e.g. `]` or `}`) can match cleanly.
@export struct Separated(
    @compile T: type,
    @compile U: type,
    @compile P: type(Parser(T)),
    @compile S: type(Parser(U)),
    @implements Parser(array(T)),
) {
    parser: P,
    separator: S,

    fn Parser(array(T)).parse(const self: &Separated(T, U, P, S), const input: *&[u8]) !array(T) {
        var out = array(T).new();
        if ok(v) = self.parser.parse(input) {
            out.push(v);
            var keep = true;
            while keep {
                const saved_ptr = (input.*).ptr;
                const saved_len = input.len;
                if ok(_) = self.separator.parse(input) {
                    if ok(v2) = self.parser.parse(input) {
                        out.push(v2);
                        continue;
                    }
                }
                input.* = slice(u8) { ptr: saved_ptr, len: saved_len };
                keep = false;
            }
        }
        out
    }

    fn Parser(array(T)).peek(const self: &Separated(T, U, P, S), const input: &[u8]) !array(T) {
        var cursor = input;
        self.parse(&cursor)
    }
}

@export fn separated(
    @compile T: type,
    @compile U: type,
    @compile P: type(Parser(T)),
    @compile S: type(Parser(U)),
    const parser: P,
    const separator: S,
) Separated(T, U, P, S) {
    Separated(T, U, P, S) { parser: parser, separator: separator }
}

// Match the inner sequence zero or one times. Never fails.
@export struct OptionalParser(
    @compile Ps: [type(Parser(&[u8]))],
    @implements Parser(&[u8]),
) {
    parsers: tuple(Ps),

    fn Parser(&[u8]).parse(const self: &OptionalParser(Ps), const input: *&[u8]) !&[u8] {
        const start_ptr = (input.*).ptr;
        const start_len = input.len;
        @compile for p in self.parsers {
            if err(_) = p.parse(input) {
                input.* = slice(u8) { ptr: start_ptr, len: start_len };
                return slice(u8) { ptr: start_ptr, len: 0 };
            }
        }
        slice(u8) { ptr: start_ptr, len: start_len - input.len }
    }

    fn Parser(&[u8]).peek(const self: &OptionalParser(Ps), const input: &[u8]) !&[u8] {
        var cursor = input;
        self.parse(&cursor)
    }
}

@export fn optional(
    @compile Ps: [type(Parser(&[u8]))],
    const parsers: tuple(Ps),
) OptionalParser(Ps) {
    OptionalParser(Ps) { parsers: parsers }
}

// --- decimal integer parsers -----------------------------------------
//
// A handful of byte protocols (IPv4 octets, ports, Content-Length,
// JSON numbers) all need "read N decimal digits and convert to integer
// T, erroring if the value won't fit." Each lives behind its own
// `decimal_<T>()` constructor returning a `Parser(<T>)` puzzle piece.
//
// Overflow / range failures surface as `parser_err.value_out_of_range`;
// missing or empty digit runs surface via the underlying `digit()` /
// `repeat(1.., ...)` failures (`parser_err.expected_digit` /
// `parser_err.no_match`).

// 1-3 decimal digits → u8 (0..=255).
@export struct DecimalU8(@implements Parser(u8)) {
    fn Parser(u8).parse(const self: &DecimalU8, const input: *&[u8]) !u8 {
        const digits = repeat(1..4, digit()).parse(input)!;
        var v: u32 = 0;
        for i in 0..digits.len {
            v = v * 10 + @cast(u32, digits.ptr[i] - '0');
        }
        if v > 255 { return parser_err.value_out_of_range; }
        @cast(u8, v)
    }

    fn Parser(u8).peek(const self: &DecimalU8, const input: &[u8]) !u8 {
        var cursor = input;
        self.parse(&cursor)
    }
}

@export fn decimal_u8() DecimalU8 { DecimalU8 {} }

// 1-5 decimal digits → u16 (0..=65535).
@export struct DecimalU16(@implements Parser(u16)) {
    fn Parser(u16).parse(const self: &DecimalU16, const input: *&[u8]) !u16 {
        const digits = repeat(1..6, digit()).parse(input)!;
        var v: u32 = 0;
        for i in 0..digits.len {
            v = v * 10 + @cast(u32, digits.ptr[i] - '0');
        }
        if v > 65535 { return parser_err.value_out_of_range; }
        @cast(u16, v)
    }

    fn Parser(u16).peek(const self: &DecimalU16, const input: &[u8]) !u16 {
        var cursor = input;
        self.parse(&cursor)
    }
}

@export fn decimal_u16() DecimalU16 { DecimalU16 {} }

// 1-20 decimal digits → usize. The 20-digit cap fits u64::MAX exactly
// (18446744073709551615 has 20 digits); we don't catch overflow at the
// upper bound because no real-world payload reaches that scale.
@export struct DecimalUsize(@implements Parser(usize)) {
    fn Parser(usize).parse(const self: &DecimalUsize, const input: *&[u8]) !usize {
        const digits = repeat(1..21, digit()).parse(input)!;
        var v: usize = 0;
        for i in 0..digits.len {
            v = v * 10 + @cast(usize, digits.ptr[i] - '0');
        }
        v
    }

    fn Parser(usize).peek(const self: &DecimalUsize, const input: &[u8]) !usize {
        var cursor = input;
        self.parse(&cursor)
    }
}

@export fn decimal_usize() DecimalUsize { DecimalUsize {} }
