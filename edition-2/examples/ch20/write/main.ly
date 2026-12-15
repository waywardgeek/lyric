func main() {
    let bytes: [u8] = [65u8, 0u8, 255u8]
    match write_once(-1, bytes) {
        Ok(count) => { assert(false) }
        Err(error) => {
            match error.code() {
                InvalidArgument => { }
                _ => { assert(false) }
            }
        }
    }
    match write_once(1, bytes) {
        Ok(count) => { assert(count == len(bytes)) }
        Err(error) => { assert(false) }
    }
}
