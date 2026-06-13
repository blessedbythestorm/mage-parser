// Byte-level primitive parser tests: literal / take_any / take_n /
// take_until / take_until_str / take_until_end_of_line / skip_while /
// one_of / none_of / eof.

const { assert } = @import std.test;
const {
    literal,
    take_any,
    take_n,
    take_until,
    take_until_str,
    take_until_end_of_line,
    skip_while,
    one_of,
    none_of,
    eof,
} = @import parser.parser;

@test fn literal_matches_and_advances() !void {
    var input: &[u8] = "hello world";
    const matched = literal("hello").parse(&input)!;
    assert(matched == "hello")!;
    assert(input == " world")!;
}

@test fn literal_fails_on_mismatch() !void {
    var input: &[u8] = "abc";
    if ok(_) = literal("xyz").parse(&input) {
        assert(false)!;
    }
    // Cursor must not advance on failure.
    assert(input == "abc")!;
}

@test fn literal_fails_on_short_input() !void {
    var input: &[u8] = "ab";
    if ok(_) = literal("abc").parse(&input) {
        assert(false)!;
    }
}

@test fn take_any_consumes_one_byte() !void {
    var input: &[u8] = "ab";
    const b1 = take_any().parse(&input)!;
    assert(b1 == "a")!;
    assert(input == "b")!;
    const b2 = take_any().parse(&input)!;
    assert(b2 == "b")!;
    assert(input.len == 0)!;
}

@test fn take_any_eof() !void {
    var input: &[u8] = "";
    if ok(_) = take_any().parse(&input) {
        assert(false)!;
    }
}

@test fn take_n_consumes_exact_count() !void {
    var input: &[u8] = "abcdef";
    const matched = take_n(3).parse(&input)!;
    assert(matched == "abc")!;
    assert(input == "def")!;
}

@test fn take_n_fails_when_short() !void {
    var input: &[u8] = "ab";
    if ok(_) = take_n(5).parse(&input) {
        assert(false)!;
    }
}

@test fn take_until_finds_delimiter() !void {
    var input: &[u8] = "name=value";
    const matched = take_until('=').parse(&input)!;
    assert(matched == "name")!;
    // Delimiter itself is left for the caller to consume.
    assert(input == "=value")!;
}

@test fn take_until_fails_at_delimiter() !void {
    var input: &[u8] = "=abc";
    if ok(_) = take_until('=').parse(&input) {
        assert(false)!;
    }
}

@test fn take_until_consumes_rest_when_absent() !void {
    var input: &[u8] = "hello";
    const matched = take_until(',').parse(&input)!;
    assert(matched == "hello")!;
    assert(input.len == 0)!;
}

@test fn take_until_str_finds_multibyte() !void {
    var input: &[u8] = "abc<<DELIM>>tail";
    const matched = take_until_str("<<DELIM>>").parse(&input)!;
    assert(matched == "abc")!;
    assert(input == "<<DELIM>>tail")!;
}

@test fn take_until_end_of_line_stops_at_nl() !void {
    var input: &[u8] = "first\nsecond";
    const matched = take_until_end_of_line().parse(&input)!;
    assert(matched == "first")!;
    assert(input == "\nsecond")!;
}

@test fn take_until_end_of_line_consumes_to_eof() !void {
    var input: &[u8] = "no newline here";
    const matched = take_until_end_of_line().parse(&input)!;
    assert(matched == "no newline here")!;
    assert(input.len == 0)!;
}

@test fn skip_while_advances_runs() !void {
    var input: &[u8] = "     hi";
    skip_while(' ').parse(&input)!;
    assert(input == "hi")!;
}

@test fn skip_while_noop_when_no_match() !void {
    var input: &[u8] = "hi";
    skip_while(' ').parse(&input)!;
    assert(input == "hi")!;
}

@test fn one_of_matches_single_byte() !void {
    var input: &[u8] = "+10";
    const matched = one_of("+-").parse(&input)!;
    assert(matched == "+")!;
    assert(input == "10")!;
}

@test fn one_of_fails_when_no_byte_matches() !void {
    var input: &[u8] = "10";
    if ok(_) = one_of("+-").parse(&input) {
        assert(false)!;
    }
}

@test fn none_of_matches_any_byte_not_in_set() !void {
    var input: &[u8] = "x;";
    const matched = none_of(";,").parse(&input)!;
    assert(matched == "x")!;
    assert(input == ";")!;
}

@test fn none_of_fails_on_forbidden_byte() !void {
    var input: &[u8] = ";rest";
    if ok(_) = none_of(";,").parse(&input) {
        assert(false)!;
    }
}

@test fn eof_succeeds_at_end() !void {
    var input: &[u8] = "";
    eof().parse(&input)!;
}

@test fn eof_fails_when_input_left() !void {
    var input: &[u8] = "x";
    if ok(_) = eof().parse(&input) {
        assert(false)!;
    }
}
