package ink

enum Kind { Name(slot: u8); Mark(ch: u32) }

func show(k: Kind) { println(k) }

func main() { show(0u8) }
