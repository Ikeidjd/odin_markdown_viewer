package main;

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

fonts : [len(TextType)]raylib.Font

load_fonts :: proc() {
    for &font, index in fonts {
        font = raylib.LoadFontEx("./res/FiraCode-Regular.ttf", c.int(get_font_size(TextType(index))), nil, 0)
        raylib.SetTextureFilter(font.texture, raylib.TextureFilter.POINT)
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

get_font :: proc(tt: TextType) -> raylib.Font {
    return fonts[int(tt)]
}

check_error_reading_file :: proc(err: os.Error) {
    if err != nil && err != .EOF do fmt.panicf("could not read file '{}': {}.", file_path, err)
}

Parser :: struct {
    text: string,
    arena: mem.Arena,
}

parser_has_space :: proc(parser: ^Parser) -> bool {
    return len(parser.text) > 0 && strings.is_ascii_space(rune(parser.text[0]))
}

skip_whitespace_between_paragraphs :: proc(parser: ^Parser) {
    for parser_has_space(parser) {
        parser.text = parser.text[1:]
    }
}

// If we encounter two line feeds, we stop, since we changed paragraphs
skip_whitespace_in_paragraph :: proc(parser: ^Parser) -> (changed_paragraphs: bool) {
    line_feed := false

    for parser_has_space(parser) {
        if parser.text[0] == '\n' {
            if line_feed do return true
            line_feed = true
        }

        parser.text = parser.text[1:]
    }

    return len(parser.text) == 0
}

// If we encounter a line feed, we stop, since we changed lines
skip_whitespace_in_line :: proc(parser: ^Parser) -> (changed_lines: bool) {
    for parser_has_space(parser) {
        if parser.text[0] == '\n' do return true
        parser.text = parser.text[1:]
    }

    return len(parser.text) == 0
}

parser_has :: proc(parser: ^Parser, c: byte) -> bool {
    return len(parser.text) > 0 && parser.text[0] == c
}

parse_paragraph :: proc(parser: ^Parser) -> (Text, bool) {
    skip_whitespace_between_paragraphs(parser)
    if len(parser.text) == 0 do return {}, false

    tt := TextType.Normal
    if parser_has(parser, '#') {
        text := parser.text

        for parser_has(parser, '#') {
            tt += TextType(1)
            parser.text = parser.text[1:]

            if int(tt) >= len(TextType) {
                tt = .Normal
                parser.text = text
                break
            }
        }

        if tt != .Normal {
            changed_lines := skip_whitespace_in_line(parser)
            if changed_lines do return { tt, "" }, true
        }
    }

    start_arena_offset := parser.arena.offset
    new_line := true

    for {
        text := parser.text[:]
        alloc_size := 0

        is_h1 := new_line && parser_has(parser, '=')
        is_h2 := new_line && parser_has(parser, '-')

        for !parser_has_space(parser) {
            is_h1 &&= parser_has(parser, '=')
            is_h2 &&= parser_has(parser, '-')

            parser.text = parser.text[1:]
            alloc_size += 1
        }

        new_line = skip_whitespace_in_line(parser)

        // '=' or '-' must cover the full line
        // There must be some text before it
        if !new_line || start_arena_offset == parser.arena.offset {
            is_h1 = false
            is_h2 = false
        }

        switch {
            case is_h1:
                tt = .H1
            case is_h2:
                tt = .H2
        }

        if is_h1 || is_h2 {
            text = parser.text[:]
            alloc_size = 0
            break
        }

        slice, err := mem.arena_alloc_bytes(&parser.arena, alloc_size, alignment=1)
        if err != nil do fmt.panicf("{}", err)
        copy(slice, text[:alloc_size])

        should_break := false

        switch {
            case tt == .Normal:
                should_break = skip_whitespace_in_paragraph(parser)
            case:
                should_break = skip_whitespace_in_line(parser)
        }

        if should_break do break // We reached the end of the line/paragraph

        slice, err = mem.arena_alloc_bytes(&parser.arena, 1, alignment=1)
        if err != nil do fmt.panicf("{}", err)
        slice[0] = ' '
    }

    text := transmute(string)parser.arena.data[start_arena_offset:parser.arena.offset]
    return { tt, text }, true
}

// Writes to buf, so make a copy if you don't want it to be modified
parse_markdown :: proc(buf: []byte) -> [dynamic]Text {
    // This function needs to allocate a buffer, but that buffer stores persistent data, so I can't just delete it!
    // To solve this, I put the text into that buffer and allocate the persistent data into the function argument, so the caller has access to it and can delete it
    // It was either that or awkwardly returning the buffer
    text := make_dynamic_array_len([dynamic]byte, len(buf) + 1)
    defer delete(text)

    // I add a line feed at the end of the text, just in case it didn't have one already
    // This prevents a potential index out of bounds error
    copy(text[:], buf)
    text[len(text) - 1] = '\n'

    arena : mem.Arena
    mem.arena_init(&arena, buf[:])

    texts := make_dynamic_array([dynamic]Text)
    parser := Parser { string(text[:]), arena }

    for paragraph in parse_paragraph(&parser) {
        append_elem(&texts, paragraph)
    }

    fmt.print(texts)
    return texts
}

scroll : f32 = 0

// This function does two passes: one to limit the scroll and one to draw
// Initially, I limited the scroll after drawing
// That meant that you could see a single frame where the scroll went too high up before readjusting, which looked kind of bad
draw_texts :: proc(texts: []Text, limit_scroll: bool = true) {
    padding : f32 = 20

    x := padding
    y := scroll + padding

    for text in texts {
        tt, text := **text

        text_color := raylib.WHITE
        if tt == .H6 {
            text_color = raylib.GRAY
        }

        font := get_font(tt)
        font_size := get_font_size(tt)

        space_before := false
        for word in strings.split_iterator(&text, " ") {
            word := strings.clone_to_cstring(word)
            defer delete(word)

            w, h := **raylib.MeasureTextEx(font, word, font_size, 0)

            if space_before {
                codepoints : c.int = ' '
                w2, _ := **raylib.MeasureTextCodepoints(font, &codepoints, 1, font_size, 0)
                x += w2
            }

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

    if limit_scroll do draw_texts(texts, limit_scroll=false)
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

    texts := parse_markdown(buf)
    defer delete(texts)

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
        draw_texts(texts[:])

        raylib.EndDrawing()
    }

    raylib.CloseWindow()
}
