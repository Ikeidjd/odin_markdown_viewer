package main;

import "core:unicode"
import "core:unicode/utf8"
import "core:mem"
import "core:math"
import "core:c"
import "core:strings"
import "core:fmt"
import "core:os"
import "vendor:raylib"

file_path := ""

TextType :: enum {
    Normal,
    H1,
    H2,
    H3,
    H4,
    H5,
    H6,
}

Text :: struct {
    tt: TextType,
    text: string,
}

fonts             : [len(TextType)]raylib.Font
italic_fonts      : [len(TextType)]raylib.Font
bold_fonts        : [len(TextType)]raylib.Font
italic_bold_fonts : [len(TextType)]raylib.Font

load_fonts :: proc() {
    for &font, index in fonts {
        font = raylib.LoadFontEx("./res/FiraCode-Regular.ttf", c.int(get_font_size(TextType(index))), nil, 0)
    }

    for &font, index in italic_fonts {
        font = raylib.LoadFontEx("./res/FiraCode-Regular.ttf", c.int(get_font_size(TextType(index))), nil, 0)
    }

    for &font, index in bold_fonts {
        font = raylib.LoadFontEx("./res/FiraCode-Bold.ttf", c.int(get_font_size(TextType(index))), nil, 0)
    }

    for &font, index in italic_bold_fonts {
        font = raylib.LoadFontEx("./res/FiraCode-Regular.ttf", c.int(get_font_size(TextType(index))), nil, 0)
    }
}

get_font_size :: proc(tt: TextType) -> f32 {
    switch tt {
        case .Normal:
            return 20.0
        case .H1:
            return 40.0
        case .H2:
            return 35.0
        case .H3:
            return 30.0
        case .H4:
            return 25.0
        case .H5:
            return 20.0
        case .H6:
            return 20.0
    }

    unreachable()
}

FontFlags :: bit_set[FontFlag]
FontFlag :: enum {
    Bold,
    Italic,
}

get_font :: proc(tt: TextType, flags: FontFlags = {}) -> raylib.Font {
    switch flags {
        case {}:
            return fonts[int(tt)]
        case { .Bold }:
            return bold_fonts[int(tt)]
        case { .Italic }:
            return italic_fonts[int(tt)]
        case { .Italic, .Bold }:
            return italic_bold_fonts[int(tt)]
    }

    unreachable()
}

string_surrounded :: proc(s: string, surrounder: string) -> bool {
    return len(s) > len(surrounder) * 2 && strings.starts_with(s, surrounder) && strings.ends_with(s, surrounder)
}

check_error_reading_file :: proc(err: os.Error) {
    if err != nil && err != .EOF do fmt.panicf("could not read file '{}': {}.", file_path, err)
}

Parser :: struct {
    text: string,
    text_index: int,
    sb: strings.Builder,
}

parser_make :: proc(text: string) -> Parser {
    return Parser {
        text,
        0,
        strings.builder_make(),
    }
}

// Files that don't end in a newline get stuck in an infinite loop
// To fix this, I pretend there is a newline at the end

parser_has_text :: proc(parser: ^Parser) -> bool {
    return parser.text_index <= len(parser.text)
}

parser_cur :: proc(parser: ^Parser) -> byte {
    if parser.text_index == len(parser.text) do return '\n'
    return parser_has_text(parser) ? parser.text[parser.text_index] : 0
}

parser_slice :: proc(parser: Parser, start: int, end: int = -1) -> string {
    end := end

    if end == -1 do end = parser.text_index
    if end > len(parser.text) do end = len(parser.text)

    return parser.text[start:end]
}

parser_advance :: proc(parser: ^Parser) {
    parser.text_index += 1
}

parser_has_space :: proc(parser: ^Parser) -> bool {
    return strings.is_ascii_space(rune(parser_cur(parser)))
}

parser_has_non_space :: proc(parser: ^Parser) -> bool {
    return parser_has_text(parser) && !strings.is_ascii_space(rune(parser_cur(parser)))
}

skip_whitespace_between_paragraphs :: proc(parser: ^Parser) {
    for parser_has_space(parser) {
        parser_advance(parser)
    }
}

// If we encounter two line feeds, we stop, since we changed paragraphs
skip_whitespace_in_paragraph :: proc(parser: ^Parser) -> (in_the_same_line: bool, in_the_same_paragraph: bool) {
    in_the_same_line = true

    for parser_has_space(parser) {
        if parser_cur(parser) == '\n' {
            if !in_the_same_line do return false, false
            in_the_same_line = false
        }

        parser_advance(parser)
    }

    if !parser_has_text(parser) do return false, false
    return in_the_same_line, true
}

// If we encounter a line feed, we stop, since we changed lines
skip_whitespace_in_line :: proc(parser: ^Parser) -> (on_the_same_line: bool) {
    for parser_has_space(parser) {
        if parser_cur(parser) == '\n' do return false
        parser_advance(parser)
    }

    return parser_has_text(parser)
}

parser_has :: proc(parser: ^Parser, b: byte) -> bool {
    return parser_cur(parser) == b
}

parser_get_and_skip_line :: proc(parser: ^Parser) -> string {
    start_index := parser.text_index

    for !parser_has(parser, '\r') && !parser_has(parser, '\n') {
        parser.text_index += 1
    }

    return strings.trim_space(parser_slice(parser^, start_index))
}

parser_print_char :: proc(parser: ^Parser, b: byte) {
    fmt.sbprint(&parser.sb, rune(b))
}

parser_print_chars :: proc(parser: ^Parser, s: []byte) {
    in_space := len(s) > 0 && strings.is_ascii_space(rune(s[0]))

    for b in s {
        if !strings.is_ascii_space(rune(b)) {
            parser_print(parser, b)
            in_space = false
        } else if !in_space {
            parser_print(parser, ' ')
            in_space = true
        }
    }
}

parser_print_string :: proc(parser: ^Parser, s: string) {
    parser_print_chars(parser, transmute([]byte)s)
}

// Removes unnecessary whitespace
parser_print :: proc {
    parser_print_char,
    parser_print_chars,
    parser_print_string,
}

// Removes unnecessary whitespace
parser_printf :: proc(parser: ^Parser, format: string, args: ..any) {
    sb := strings.builder_make()
    defer strings.builder_destroy(&sb)

    fmt.sbprintf(&sb, format, ..args)
    parser_print(parser, strings.to_string(sb))
}

is_header :: proc(parser: ^Parser) -> bool {
    if !parser_has(parser, '#') do return false

    start_index := parser.text_index

    header := 0
    for parser_has(parser, '#') {
        parser_advance(parser)
        header += 1

        if header >= len(TextType) {
            parser.text_index = start_index
            return false
        }

    }

    parser.text_index = start_index
    return true
}

parse_header :: proc(parser: ^Parser) -> bool {
    if !parser_has(parser, '#') do return false

    start_index := parser.text_index

    header := 0
    for parser_has(parser, '#') {
        parser_advance(parser)
        header += 1

        if header >= len(TextType) {
            parser.text_index = start_index
            return false
        }

    }

    parser_printf(parser, "<h{}>{}</h{}>", header, parser_get_and_skip_line(parser), header)
    return true
}

parse_underline_header :: proc(parser: ^Parser) -> TextType {
    start_index := parser.text_index

    line := transmute([]byte)parser_get_and_skip_line(parser)
    parser.text_index = start_index

    if len(line) == 0 do return .Normal

    initial := line[0]
    if initial != '=' && initial != '-' do return .Normal

    for c in line {
        if c != initial do return .Normal
    }

    parser_get_and_skip_line(parser)
    return initial == '=' ? .H1 : .H2
}

parse_paragraph :: proc(parser: ^Parser) -> bool {
    skip_whitespace_between_paragraphs(parser)
    if !parser_has_text(parser) do return false

    if parse_header(parser) do return true

    start_index := parser.text_index
    new_line := true

    for {
        if new_line {
            end_index := parser.text_index
            tt := parse_underline_header(parser)
            text := strings.trim_space(parser_slice(parser^, start_index, end_index))

            if tt != .Normal && len(text) > 0 {
                header := int(tt)
                parser_printf(parser, "<h{}>{}</h{}>", header, text, header)
                return true
            }
        }

        for parser_has_non_space(parser) do parser_advance(parser)

        in_the_same_line, in_the_same_paragraph := skip_whitespace_in_paragraph(parser)
        new_line = !in_the_same_line

        if !in_the_same_paragraph || is_header(parser) do break
    }

    parser_printf(parser, "<p>{}</p>", strings.trim_space(parser_slice(parser^, start_index)))
    return true
}

parse_markdown :: proc(text: string) -> strings.Builder {
    parser := parser_make(text)
    for parse_paragraph(&parser) {}
    return parser.sb
}

get_html_opening_tag :: proc(text: string) -> string {
    assert(strings.starts_with(text, "<"))

    for c, index in text {
        if c == '>' do return text[1:index]
    }

    assert(false, "unclosed tag")
    unreachable()
}

get_html_closing_tag :: proc(text: string) -> string {
    assert(strings.starts_with(text, "</"))

    for c, index in text {
        if c == '>' do return text[2:index]
    }

    assert(false, "unclosed tag")
    unreachable()
}

scroll : f32 = 0

// This function does two passes: one to limit the scroll and one to draw
// Initially, I limited the scroll after drawing
// That meant that you could see a single frame where the scroll went too high up before readjusting, which looked kind of bad
draw_html :: proc(text: string, limit_scroll: bool = true) {
    padding : f32 = 20

    x := padding
    y := scroll + padding

    i := 0
    for i < len(text) {
        assert(text[i] == '<')

        opening_tag := get_html_opening_tag(text[i:])
        i += len(opening_tag) + 2

        tt : TextType
        switch opening_tag {
            case "p":
                tt = .Normal
            case "h1":
                tt = .H1
            case "h2":
                tt = .H2
            case "h3":
                tt = .H3
            case "h4":
                tt = .H4
            case "h5":
                tt = .H5
            case "h6":
                tt = .H6
            case:
                assert(false, opening_tag)
        }

        text_color := raylib.WHITE
        if tt == .H6 {
            text_color = raylib.GRAY
        }

        font := get_font(tt)
        font_size := get_font_size(tt)

        // TODO: support nested tags
        contents_start := i
        for i < len(text) && !strings.starts_with(text[i:], "</") do i += 1
        contents := text[contents_start:i]

        closing_tag := get_html_closing_tag(text[i:])
        i += len(closing_tag) + 3
        assert(opening_tag == closing_tag)

        space_before := false
        for word in strings.split_iterator(&contents, " ") {
            if space_before {
                codepoints : c.int = ' '
                w2, _ := **raylib.MeasureTextCodepoints(font, &codepoints, 1, font_size, 0)
                x += w2
            }

            word := strings.clone_to_cstring(word)
            defer delete(word)

            w, h := **raylib.MeasureTextEx(font, word, font_size, 0)

            if x + w > f32(raylib.GetScreenWidth()) - padding {
                x = padding
                y += h
            }

            if !limit_scroll do raylib.DrawTextEx(font, word, { x, y }, font_size, 0, text_color)
            x += w

            space_before = true
        }

        x = padding
        y += font_size

        if tt == .H1 || tt == .H2 {
            y += get_font_size(.H1) * 0.25
            if !limit_scroll do raylib.DrawRectangleV({ x, y }, { f32(raylib.GetScreenWidth()) - padding * 2, 1 }, raylib.GRAY)
        }

        y += get_font_size(.H1) * 0.5
    }

    y -= f32(raylib.GetScreenHeight()) * 0.5

    // This cannot be an if-else because the second if has to be able to undo the effects of the first
    // This only matters for small files that take up less than half the screen
    if y < 0 do scroll += -y
    if scroll > 0 do scroll = 0

    if limit_scroll do draw_html(text, limit_scroll=false)
}

main :: proc() {
    if len(os.args) != 2 {
        fmt.fprintf(os.stderr, "Usage: {} <file_path>", os.args[0])
        return
    }

    file_path = os.args[1]

    buf, err3 := os.read_entire_file(file_path, context.allocator)
    check_error_reading_file(err3)
    defer delete(buf)

    text := parse_markdown(string(buf))
    defer strings.builder_destroy(&text)
    fmt.println(strings.to_string(text))

    raylib.SetConfigFlags({ .WINDOW_RESIZABLE })
    raylib.SetTraceLogLevel(.ERROR)
    raylib.InitWindow(1280, 720, "Markdown")
    load_fonts()

    data := strings.clone_to_cstring(string(buf))
    defer delete(data)

    for !raylib.WindowShouldClose() {
        _, scroll_y := **raylib.GetMouseWheelMoveV()
        scroll += scroll_y * 30

        raylib.BeginDrawing()

        raylib.ClearBackground(raylib.BLACK)
        draw_html(strings.to_string(text))

        raylib.EndDrawing()
    }

    raylib.CloseWindow()
}
