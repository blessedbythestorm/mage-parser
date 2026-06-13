// Build script for the `parser` package — Mage's parser-combinator
// library. Consumers pull it in via git:
//
//     const parser = b.git("github.com/blessedbythestorm/mage-parser");
//
// Surface: `@import parser.parser` exports the `Parser(T)` trait and a
// tower of byte-level combinators (literal/take_any/take_until,
// escaped_string, whitespace, digit, choice, repeat, separated, etc.).

const { Builder, Library, Module } = @import std.builder;

fn build(const b: *Builder) {
    b.tests("test");

    b.libraries.add(Library {
        name: "parser",
        root: Module { name: "parser", path: "src" },
        mods: none,
        deps: none,
        adds: none,
    });
}
