struct Stamp {
    day: i32
    tick: i32
    pub func less(self, other: Stamp) -> bool {
        if self.day != other.day { return self.day < other.day }
        return self.tick < other.tick
    }
}

func earlier<T: Comparable>(a: T, b: T) -> bool {
    return a.less(b)
}

func main() {
    println(earlier(Stamp(1, 90), Stamp(2, 0)))
}
