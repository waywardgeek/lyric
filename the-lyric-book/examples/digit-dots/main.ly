package digits

func dotted(n: u64) {
    if n >= 10 {
        dotted(n / 10)
        print(".")
    }
    print(n % 10)
}

func main() {
    dotted(0)
    println("")
    dotted(1002)
    println("")
    dotted(18_446_744_073_709_551_615)
    println("")
}
