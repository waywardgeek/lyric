package circuit
import "common"

pub func run() {
    let c = Circuit()
    let a = c.read(`out`, 2u64, [`left`, `right`])
    let b = c.read(`left`, 3u64, [`stem`])
    let d = c.read(`right`, 5u64, [`stem`])
    let e = c.read(`stem`, 4u64, [`start`])
    assert(a && b && d && e)
    c.report(`out`)

    let supplied = c.read(`start`, 0u64, [])
    let duplicate = c.read(`start`, 99u64, [`extra`])
    assert(supplied && !duplicate && c.nets.get(`extra`) == null)
    c.report(`out`)

    let stem = c.nets.get(`stem`)!
    let output = c.nets.get(`out`)!
    let right = c.nets.get(`right`)!.driver.child!
    let pin = right.inputs.first!
    assert(stem.loads.get_count() == 2u32)
    pin.connect(output)
    assert(stem.loads.get_count() == 1u32 && output.loads.first == pin)
    c.report(`out`)

    pin.connect(c.nets.get(`start`)!)
    assert(output.loads.first == null && right.inputs.first == pin)
    c.report(`out`)
    c.destroy()
}
