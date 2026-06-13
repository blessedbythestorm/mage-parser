// Combinator tests: sequence / choice / delimited / repeat / separated
// / optional / span / escaped_string.

const { assert } = @import std.test;
const {
    literal,
    digit,
    alpha,
    one_of,
    sequence,
    choice,
    delimited,
    repeat,
    separated,
    optional,
    span,
    escaped_string,
} = @import parser.parser;

@test fn sequence_returns_tuple_of_results() !void {
    var input: &[u8] = "ab";
    const { a, b } = sequence(.(literal("a"), literal("b"))).parse(&input)!;
    assert(a == "a")!;
    assert(b == "b")!;
    assert(input.len == 0)!;
}

@test fn sequence_propagates_failure() !void {
    var input: &[u8] = "ax";
    if ok(_) = sequence(.(literal("a"), literal("b"))).parse(&input) {
        assert(false)!;
    }
}

@test fn choice_picks_first_match() !void {
    var input: &[u8] = "true";
    const matched = choice(.(literal("false"), literal("true"))).parse(&input)!;
    assert(matched == "true")!;
}

@test fn choice_fails_when_none_match() !void {
    var input: &[u8] = "maybe";
    if ok(_) = choice(.(literal("true"), literal("false"))).parse(&input) {
        assert(false)!;
    }
}

@test fn delimited_captures_with_delimiters() !void {
    var input: &[u8] = "[hello]rest";
    const matched = delimited("[", "]").parse(&input)!;
    assert(matched == "[hello]")!;
    assert(input == "rest")!;
}

@test fn repeat_zero_or_more_collects() !void {
    var input: &[u8] = "1234x";
    const matched = repeat(0.., digit()).parse(&input)!;
    assert(matched == "1234")!;
    assert(input == "x")!;
}

@test fn repeat_zero_or_more_allows_empty() !void {
    var input: &[u8] = "x";
    const matched = repeat(0.., digit()).parse(&input)!;
    assert(matched.len == 0)!;
    assert(input == "x")!;
}

@test fn repeat_one_or_more_requires_first() !void {
    var input: &[u8] = "x";
    if ok(_) = repeat(1.., digit()).parse(&input) {
        assert(false)!;
    }
}

@test fn repeat_bounded_caps_match() !void {
    var input: &[u8] = "99999";
    const matched = repeat(0..3, digit()).parse(&input)!;
    // 0..3 → exclusive upper, so at most 2 matches.
    assert(matched.len == 2)!;
    assert(input == "999")!;
}

@test fn separated_collects_values_between_separator() !void {
    var input: &[u8] = "1,2,3]";
    const out = separated(digit(), literal(",")).parse(&input)!;
    assert(out.len == 3)!;
    assert(out[0]! == "1")!;
    assert(out[2]! == "3")!;
    // Trailing context (the `]`) must remain.
    assert(input == "]")!;
}

@test fn separated_yields_empty_when_no_first() !void {
    var input: &[u8] = "]rest";
    const out = separated(digit(), literal(",")).parse(&input)!;
    assert(out.len == 0)!;
    assert(input == "]rest")!;
}

@test fn optional_matches_when_present() !void {
    var input: &[u8] = "-7";
    const matched = optional(.(literal("-"))).parse(&input)!;
    assert(matched == "-")!;
    assert(input == "7")!;
}

@test fn optional_empty_when_absent() !void {
    var input: &[u8] = "7";
    const matched = optional(.(literal("-"))).parse(&input)!;
    assert(matched.len == 0)!;
    assert(input == "7")!;
}

@test fn span_returns_consumed_bytes() !void {
    var input: &[u8] = "1234abc";
    const matched = span(repeat(1.., digit())).parse(&input)!;
    assert(matched == "1234")!;
    assert(input == "abc")!;
}

@test fn escaped_string_unwraps_quotes() !void {
    var input: &[u8] = "\"hi\".";
    const matched = escaped_string('"', '\\').parse(&input)!;
    assert(matched == "hi")!;
    assert(input == ".")!;
}

@test fn escaped_string_handles_embedded_escape() !void {
    var input: &[u8] = "\"a\\\"b\"rest";
    const matched = escaped_string('"', '\\').parse(&input)!;
    // Content includes the escape pair literally.
    assert(matched == "a\\\"b")!;
    assert(input == "rest")!;
}
