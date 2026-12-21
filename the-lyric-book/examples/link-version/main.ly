extern "C" func major_version(v: u32) -> u32

ffi func main() {
    println(major_version(3u32 * 256u32 + 7u32))
}
