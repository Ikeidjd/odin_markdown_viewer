# CPP JSON
Warning: not a robust or well-maintained library. Do not use for anything serious. I just made it for fun.<br>
Include json.hpp to use.<br>
TODO: finish the parser (make it use reflection) and write documentation about it.

## json::Writer
A json::Writer accepts a std::ostream& and uses it to write its output, which allows writing to the console, to a file, to a string stream, etc.<br>
It offers some JSON related utility methods.

## json::write
A function that serializes most data types using a json::Writer&. In some cases, it uses C++26 reflection to figure out what to write.<br>
It has an overload that takes a std::ostream& instead of a json::Writer& and an overload that doesn't take either, defaulting to std::cout.<br>
You can define your own overloads for custom behavior.

### null
std::nullptr_t, std::nullopt_t and std::monostate serialize into null.
```
json::write(nullptr); // null
json::write(std::nullopt); // null
json::write(std::monostate {}); // null
```

### bool
bool serializes into true or false.
```
json::write(true); // true
json::write(false); // false
```

### number
Integral and floating point types serialize into a number.
```
json::write(0); // 0
json::write(-10.2); // -10.2
```

### string
String types serialize into a string.<br>
TODO: handle escape sequences.
```
json::write("Hello"); // "Hello"
json::write(std::string("World")); // "World"
json::write(std::string_view("Hello, world!")); // "Hello, world!"
```

### array
std::vector serializes into an array.<br>
TODO: support std::array.
```
json::write(std::vector<std::string> {}); // []
json::write(std::vector<int> { 0, 1, 2, 3 }); // [0, 1, 2, 3]
```

### object
std::map serializes into an object. The key must be a string type.<br>
TODO: support std::unordered_map.
```
json::write(std::map<std::string, int> {}); // {}
json::write(std::map<std::string, std::string> { { "name", "Jason" }, { "nickname", "Jon" } }); // {"name": "Jason", "nickname": "Jon"}
```

### enum
Enumeration types, both unscoped and scoped, serialize into a string for valid values and into a number for invalid values.
```
enum Unscoped {
    UNSCOPED_A,
};

enum class Scoped {
    A,
};

json::write(UNSCOPED_A); // "UNSCOPED_A"
json::write(Scoped::A); // "A"
json::write((Unscoped) 10); // 10
json::write((Scoped) 10); // 10
```

### class
Class types, both struct and class, serialize into an object that has all their public fields.<br>
To serialize private fields, a custom implementation of json::write is required.<br>
TODO: maybe write private fields automatically too? Can reflection do that? I haven't checked.
```
struct Person {
    std::string name;
    int age;
};

class Work {
public:
    std::string name;
    std::vector<Person> employees;
};

Work work = {
    "Software Engineering, Inc.",
    {
        { "Jason", 18 },
        { "Jon", 22 },
    },
};

json::write(work); // {"name": "Software Engineering, Inc.", "employees": [{"name": "Jason", "age": 18}, {"name": "Jon", "age": 22}]}
```

### std::optional
std::optional serializes into its value if present and into null otherwise.
```
std::optional<int> opt;
json::write(opt); // null
opt = 10;
json::write(opt); // 10
```

### std::variant
std::variant serializes into its active value.
```
std::variant<int, std::string> v = 10;
json::write(v); // 10
v = "Hello, world!";
json::write(v); // "Hello, world!"
```

### custom
Example that limits the public fields written.
```
struct Image {
    std::string file_path;
    std::vector<uint8_t> data;
};

// Custom implementation
namespace json {
    void write(Writer& writer, const Image& image) {
        writer.begin_object();
        writer.write_kv("file_path", image.file_path);
        writer.end_object();
    }
}

Image image = {
    "image.png",
    { 255, 255, 255 },
};

// Default implementation: {"file_path": "image.png", "data": [255, 255, 255]}
// Custom implementation: {"file_path": "image.png"}
json::write(image);
```
Example that writes a private field.
```
class Image {
    std::string file_path;
    std::vector<uint8_t> data;

public:
    Image(const std::string& file_path) : file_path(file_path), data { 255, 255, 255 } {}

    void write(json::Writer& writer) const {
        writer.begin_object();
        writer.write_kv("file_path", file_path);
        writer.end_object();
    }
};

// Custom implementation
// Calls a method because it can't access private fields directly
namespace json {
    void write(Writer& writer, const Image& image) {
        image.write(writer);
    }
}

Image image("image.png");

// Default implementation: {}
// Custom implementation: {"file_path": "image.png"}
json::write(image);
```
