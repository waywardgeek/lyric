#!/usr/bin/env python3
"""Public built-in array iteration contracts; expected results live here."""
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'ch10'))
from tuples import main

CASES = [
    ('array-for-value-strings', '''func main() {
    var texts = ["ab", "cd"]
    for text in texts {
        var duplicate = copy text
        duplicate[0] = 120u8
        print(text)
    }
    print(texts[0])
}
''', b'abcdab'),
    ('array-for-ref-strings', '''func main() {
    var texts = ["ab", "cd"]
    for ref text in texts {
        text[0] = 120u8
    }
    print(texts[0])
    print(texts[1])
}
''', b'xbxd'),
    ('array-for-ref-scalars', '''func main() {
    var numbers = [1, 2, 3]
    for ref number in numbers { number += 1 }
    if numbers[0] == 2 && numbers[1] == 3 && numbers[2] == 4 {
        print("OK")
    }
}
''', b'OK'),
    ('array-for-evaluate-once', '''func values() -> [i32] {
    print("A")
    return [1, 2, 3]
}
func main() {
    var sum = 0
    for number in values() { sum += number }
    if sum == 6 { print("OK") }
}
''', b'AOK'),
]

# Keep the historical case IDs. Filter one element and stop before the suffix.
CASES += [
    ('array-for-continue-break', """func subtotal() -> i32 {
    var sum = 0
    for number in [1, 2, 3, 4, 5] {
        if number == 4 { return sum }
        if number != 2 { sum += number }
    }
    return sum
}
func main() {
    if subtotal() == 4 { print("OK") }
}
""", b'OK'),
    ('array-for-caller-return', """func first() -> i32 {
    for number in [7, 8] { return number }
    return 0
}
func main() { if first() == 7 { print("OK") } }
""", b'OK'),
    ('array-for-empty', """func main() {
    var numbers: [i32] = []
    for number in numbers { print("BAD") }
    for ref number in numbers { number = 1 }
    print("OK")
}
""", b'OK'),
]

# These distinguish observing original storage from a hidden array snapshot.
CASES += [
    ('array-for-observes-later-write', """func main() {
    var numbers = [1, 2, 3]
    var sum = 0
    for number in numbers {
        if number == 1 { numbers[1] = 9 }
        sum += number
    }
    if sum == 13 { print("OK") }
}
""", b'OK'),
    ('array-for-grow-then-break', """func grow_once(var numbers:[i32]) {
    for item in numbers {
        numbers.push(3)
        return
    }
}
func main() {
    var numbers = [1, 2]
    grow_once(numbers)
    if numbers[2] == 3 { print("OK") }
}
""", b'OK'),
    ('array-for-nested-references', """func main() {
    var rows = [[1, 2], [3, 4]]
    for ref row in rows {
        for ref number in row { number += 10 }
    }
    if rows[0][0] == 11 && rows[1][1] == 14 { print("OK") }
}
""", b'OK'),
]

# Never execute this source: another iteration needs the original backing storage.
NEGATIVE_CASES = [
    ('array-for-indexed-binding-unsupported', 'func main() { var numbers=[1i32]; for index, item in numbers {} }', 'LYC306'),
    ('array-for-ref-immutable', 'func change(const values:[i32]) { for ref item in values { item=2i32 } }; func main() { var owner=[1i32]; change(owner) }', 'LYC308'),
    ('array-for-ref-temporary', 'func main() { for ref item in [1i32] { item=2i32 } }', 'LYC306'),
    ('array-for-copy-immutable', 'func main() { var values=[1i32]; for item in values { item=2i32 } }', 'LYC308'),
    ('array-for-zero-iteration-assignment', 'func main() { var values:[i32]=[]; var result:i32; for item in values { result=item }; let snapshot=result }', 'LYC307'),
    ('array-for-repeated-immutable-write', 'func main() { var values=[1i32,2i32]; let result:i32; for item in values { result=item } }', 'LYC314'),
    ('array-for-enclosing-loop-immutable-write', """func first(values: [i32]) -> i32 {
    for item in values { return item }
    return 0
}
func main() {
    var values = [1i32]
    let result: i32
    var index = 0i32
    while index < 2i32 {
        result = first(values)
        index += 1i32
    }
}""", 'LYC314'),
    ('array-for-backing-invalidation', """func inspect() {
    var numbers = [1, 2, 3]
    for ref number in numbers {
        numbers.push(4)
        var saved = number
    }
}
func main() {}
""", 'LYC326'),
]

# Invalid sources stay in uncalled functions even if a regression admits them.
NEGATIVE_CASES += [
    ('array-for-copy-backedge-invalidation', """func inspect() {
    var numbers = [1, 2]
    for number in numbers { numbers.push(3) }
}
func main() {}
""", 'LYC326'),
    ('array-for-helper-backedge-invalidation', """func grow(var numbers:[i32]) {
    numbers.push(3)
}
func inspect() {
    var numbers = [1, 2]
    for number in numbers { grow(numbers) }
}
func main() {}
""", 'LYC326'),
]

# No setup owner may conceal a missing retain or premature temporary cleanup.
COUNTED = """value class Token {
    func Token(self) {}
    final func finish(self) { print("F") }
}
"""
for suffix, consumer, expected in (
    ('exhaustion', 'print("C")', b'CFE'),
    ('break', 'print("C"); return', b'CFE'),
    ('return', 'print("C"); return', b'CF'),
):
    source = COUNTED + 'func main() { for item in [Token()] { ' + consumer + ' }; print("E") }'
    if suffix == 'break':
        source = COUNTED + 'func consume() { for item in [Token()] { ' + consumer + ' }; print("BAD") }\nfunc main() { consume(); print("E") }'
    CASES.append(('array-for-counted-temporary-' + suffix, source, expected))

# The setup local dies before traversal. Two elements retain the same token;
# filtering the first visit must not prevent the second or finalize it early.
CASES.append(('array-for-counted-temporary-continue', COUNTED + """
func pair() -> [Token] {
    let token = Token()
    return [token, token]
}
func main() {
    var visits = 0
    for item in pair() {
        visits += 1
        if visits == 2 { print("C") }
    }
    print("E")
}
""", b'CFE'))

# Selecting a field must preserve its owner's lifetime without copying the array.
FIELD_OWNER = """class Buffer {
    values: [i32]
    func Buffer(self) { self.values = [1, 2] }
}
"""
CASES += [
    ('array-for-object-field', FIELD_OWNER + """func main() {
    let owner = Buffer()
    for ref item in owner.values { item += 10 }
    var total = 0
    for item in owner.values { total += item }
    if total == 23 { print("OK") }
    owner.destroy()
}
""", b'OK'),
    ('array-for-field-receiver-once', FIELD_OWNER + """func select(owner: Buffer) -> Buffer {
    print("S")
    return owner
}
func main() {
    let owner = Buffer()
    var total = 0
    for item in select(owner).values { total += item }
    if total == 3 { print("OK") }
    owner.destroy()
}
""", b'SOK'),
    ('array-for-owner-destroy-break', FIELD_OWNER + """func consume() {
    let owner = Buffer()
    for item in owner.values {
        print("C")
        owner.destroy()
        return
    }
    print("BAD")
}
func main() {
    consume()
    print("E")
}
""", b'CE'),
]

# Compile only: even accidental admission must not execute invalid owner access.
NEGATIVE_CASES += [
    ('array-for-owner-destroy-backedge', FIELD_OWNER + """func inspect() {
    let owner = Buffer()
    for item in owner.values { owner.destroy() }
}
func main() {}
""", 'LYC326'),
    ('array-for-owner-helper-backedge', FIELD_OWNER + """func remove(owner: Buffer) {
    owner.destroy()
}
func inspect() {
    let owner = Buffer()
    for item in owner.values { remove(owner) }
}
func main() {}
""", 'LYC326'),
    ('array-for-field-replacement-backedge', FIELD_OWNER + """func inspect() {
    let owner = Buffer()
    for item in owner.values { owner.values = [3, 4] }
}
func main() {}
""", 'LYC326'),
]

# Indexed iterables start below the outer descriptor, not at depth zero.
CASES += [
    ('array-for-indexed-source-break', """func grow_once(var rows:[[i32]]) {
    for item in rows[0] {
        rows[0].push(5)
        return
    }
}
func main() {
    var rows = [[1, 2], [3, 4]]
    grow_once(rows)
    if rows[0][2] == 5 { print("OK") }
}
""", b'OK'),
]
NEGATIVE_CASES += [
    ('array-for-indexed-source-invalidation', """func inspect() {
    var rows = [[1, 2], [3, 4]]
    for item in rows[0] { rows[0].push(5) }
}
func main() {}
""", 'LYC326'),
]

# A final return removes backedge protection, not the element's own last use.
for suffix, setup, source, mutate in (
    ('local', 'var values = [1, 2]', 'values', 'values.push(3)'),
    ('indexed', 'var rows = [[1, 2]]', 'rows[0]', 'rows[0].push(3)'),
):
    invalid = ('func inspect() { ' + setup + '; for ref item in ' + source
        + ' { ' + mutate + '; let saved = item; return } }\nfunc main() {}')
    NEGATIVE_CASES.append(('array-for-ref-last-use-' + suffix, invalid, 'LYC326'))

if __name__ == '__main__':
    options = []
    while len(sys.argv) > 1 and sys.argv[1] in ('--soa', '--runtime-debug'):
        flag = sys.argv.pop(1)
        options.append('--debug' if flag == '--runtime-debug' else flag)
    raise SystemExit(main(CASES, NEGATIVE_CASES,
        label='array iteration', emission_options=options))
