struct Stamp {
    day: i32
    tick: i32

    pub func less(self, other: Stamp) -> bool {
        if self.day != other.day { return self.day < other.day }
        return self.tick < other.tick
    }
    pub func equals(self, other: Stamp) -> bool {
        return self.day == other.day && self.tick == other.tick
    }
}

func lower<T: Comparable>(a: [T], key: T) -> u64 {
    var lo = 0u64
    var hi = len(a)
    while lo < hi {
        let m = lo + (hi - lo) / 2u64
        if a[m].less(key) { lo = m + 1u64 } else { hi = m }
    }
    return lo
}

func main() {
    let times = [Stamp(1, 90), Stamp(2, 0), Stamp(2, 0),
                 Stamp(2, 0), Stamp(2, 7)]
    println(lower(times, Stamp(2, 0)))
    println(lower(times, Stamp(2, 1)))
    println(lower(times, Stamp(2, 8)))
    println(lower([3, 5, 5, 8], 5))
    let empty: [i32] = []
    println(lower<i32>(empty, 5))
}
