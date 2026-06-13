// Character-class parser tests: digit / alpha / whitespace /
// whitespace0 / whitespace1.

const { assert } = @import std.test;
const {
    digit,
    alpha,
    whitespace,
    whitespace0,
    whitespace1,
} = @import parser.parser;

@test fn digit_matches_one_digit() !void {
    var input: &[u8] = "7rest";
    const matched = digit().parse(&input)!;
    assert(matched == "7")!;
    assert(input == "rest")!;
}

@test fn digit_fails_on_letter() !void {
    var input: &[u8] = "a";
    if ok(_) = digit().parse(&input) {
        assert(false)!;
    }
}

@test fn alpha_matches_letter() !void {
    var input: &[u8] = "Hello";
    const matched = alpha().parse(&input)!;
    assert(matched == "H")!;
    assert(input == "ello")!;
}

@test fn alpha_fails_on_digit() !void {
    var input: &[u8] = "1";
    if ok(_) = alpha().parse(&input) {
        assert(false)!;
    }
}

@test fn whitespace_matches_space() !void {
    var input: &[u8] = " x";
    const matched = whitespace().parse(&input)!;
    assert(matched == " ")!;
    assert(input == "x")!;
}

@test fn whitespace_matches_tab() !void {
    var input: &[u8] = "\tx";
    const matched = whitespace().parse(&input)!;
    assert(matched.len == 1)!;
}

@test fn whitespace_fails_on_visible() !void {
    var input: &[u8] = "x";
    if ok(_) = whitespace().parse(&input) {
        assert(false)!;
    }
}

@test fn whitespace0_consumes_run() !void {
    var input: &[u8] = "   \t\nthen";
    whitespace0().parse(&input)!;
    assert(input == "then")!;
}

@test fn whitespace0_succeeds_on_empty_run() !void {
    var input: &[u8] = "abc";
    whitespace0().parse(&input)!;
    assert(input == "abc")!;
}

@test fn whitespace1_requires_at_least_one() !void {
    var input: &[u8] = "abc";
    if ok(_) = whitespace1().parse(&input) {
        assert(false)!;
    }
}

@test fn whitespace1_consumes_run() !void {
    var input: &[u8] = "  ok";
    whitespace1().parse(&input)!;
    assert(input == "ok")!;
}
