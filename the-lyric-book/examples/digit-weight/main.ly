package digits

const NORMAL: u32 = 1

func weighted(weight: u32 = NORMAL, digit: u32) -> u32 {
    return weight * digit
}

func main() {
    println(weighted(3, 7))
    println(weighted(digit: 7))
    println(weighted(digit: 7, weight: 0))
}
