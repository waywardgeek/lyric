package report

func main() {
    let label = "\u{E9}"
    println(f"[{label:4s}] [{42:+06d}] [{1000:2}]")
    println(f"{2.5:.0f} {3.5:.0f} {999.5:.3g}")
    let rate = 1000000.0
    println(f"{rate} {rate:.1e} {rate:.1f}")
}
