package circuit
import "common"

pub func run() {
    match std.io.open_file("circuit.txt") {
        Err(e) => { println(f"open: {e.message()}") }
        Ok(file) => {
            let c = Circuit()
            let loaded = load(c, file)
            let closed = file.close()
            if !closed.is_ok() { println(f"close: {closed.message()}") }
            if loaded && closed.is_ok() {
                if c.nets.get(`out`) == null { println("no out") }
                else { c.report(`out`) }
            }
            c.destroy()
        }
    }
}
