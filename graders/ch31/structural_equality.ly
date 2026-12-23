// Run with the native compiler under both --soa and --aos.
value class Author {
    func Author(self) {}
}
struct Document {
    title: [u8]
    author: Author
}
enum Choice { Empty; Text(text: [u8]) }
struct Key {
    x: i32
    // Deliberately disagree with structural equality to test dispatch.
    func equals(self, other: Key) -> bool { return true }
}
func same<T>(a: T, b: T) -> bool where T: Equatable {
    return a.equals(b)
}
func main() {
    let author = Author()
    let a = Document("Bill", author)
    var b = copy a
    assert(a == b)
    assert(same(a, b))
    assert(a != Document("Bill", Author()))
    b.title[0] = 'J'
    assert(a.title == "Bill")
    assert(a != b)
    assert(!same(a, b))
    assert(same(Key(1), Key(2)))
    assert(Key(1) != Key(2))
    let pair = (1, ["Bill", "hello"])
    let duplicate = copy pair
    assert(pair == duplicate)
    assert(Choice.Text("Bill") == Choice.Text("Bill"))
    assert(Choice.Text("Bill") != Choice.Text("Jill"))
    assert(Choice.Text("Bill") != Choice.Empty)
    let one: i32 | bool = 1
    let another: i32 | bool = 1
    let truth: i32 | bool = true
    assert(one == another)
    assert(one != truth)
    let zero = 0.0
    let n = [zero / zero]
    assert(n != n)
    println("structural equality passed")
}
