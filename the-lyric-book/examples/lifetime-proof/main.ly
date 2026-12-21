package press

alias std.relations as relations

class Issue { func Issue(self) {} }
value class Draft {
    score: i32
    func Draft(self, score: i32) { self.score = score }
}
relation relations.DoublyLinkedList<Issue:pages, Draft:issue> refs

func prepare(issue: Issue) {
    let draft = Draft(3)
    issue.pages.append(draft)
}

func main() {
    let issue = Issue()
    prepare(issue)
    let proof = issue.pages.first!
    issue.pages.first!.score = 4
    println(proof.score)
    issue.pages.remove(proof)
    assert(issue.pages.first == null && proof.issue.parent == null)
    issue.destroy()
    println(proof.score)
}
