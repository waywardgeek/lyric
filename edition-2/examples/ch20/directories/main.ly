package main

func main() {
    let status = walk_directory("tree", 32u64)
    if !status.is_ok() {
        println(status.message())
    }
}
