interface Timed<T> {
    pub func T.time(const self: T) -> u64;
}

struct Event {
    tick: u64
    message: [u8]
    pub func time(const self: Event) -> u64 { return self.tick }
}

struct Sample {
    second: u64
    reading: i32
    pub func time(const self: Sample) -> u64 { return self.second * 1000u64 }
}

func start<T: Timed>(const a: [T], tick: u64) -> u64 {
    var lo = 0u64
    var hi = len(a)
    while lo < hi {
        let m = lo + (hi - lo) / 2u64
        if a[m].time() < tick { lo = m + 1u64 } else { hi = m }
    }
    return lo
}

func replay(const events: [Event], from_tick: u64, until: u64) {
    var i = start(events, from_tick)
    let end = start(events, until)
    while i < end {
        println(events[i].message)
        i += 1u64
    }
}

func main() {
    let log = [Event(999u64, "ready"), Event(1000u64, "power off"),
               Event(1000u64, "power on"), Event(1999u64, "ready"),
               Event(2000u64, "stop")]
    replay(log, 1000u64, 2000u64)
    let samples = [Sample(1u64, 17), Sample(2u64, 23)]
    let i = start(samples, 1001u64)
    if i < len(samples) { println(samples[i].reading) }
}
