// Store both neighbors so a known child can leave without a scan.
package std.relations

pub interface DoublyLinkedList<parent P, child C> {
    class P {
        first: C?
        last: C?

        pub func each(self) -> gen C {
            // The consumer borrows the current child. Keep membership stable.
            var current = self.first
            while current != null {
                yield current!
                current = current!.next
            }
        }

        // Deprecated: read .first directly.
        pub func get_first(self) -> C? {
            return self.first
        }

        // Deprecated: read .last directly.
        pub func get_last(self) -> C? {
            return self.last
        }

        pub func get_count(self) -> u32 {
            var count = 0u32
            var current = self.first
            while current != null {
                count += 1u32
                current = current!.next
            }
            return count
        }

        pub func get_at(self, index: u32) -> C {
            var current = self.first
            var position = 0u32
            while position < index {
                assert(current != null)
                current = current!.next
                position += 1u32
            }
            assert(current != null)
            return current!
        }

        pub add func prepend(self, child: C) {
            prepare {
                assert(child.parent == null)
            }
            child.next = self.first
            if self.first == null {
                self.last = child
            } else {
                self.first!.previous = child
            }
            self.first = child
            child.parent = self
        }

        pub add func append(self, child: C) {
            prepare {
                assert(child.parent == null)
            }
            child.previous = self.last
            if self.last == null {
                self.first = child
            } else {
                self.last!.next = child
            }
            self.last = child
            child.parent = self
        }

        // Null means before the head. Only child gains a membership.
        pub add func insert_after(self, child: C, previous: C?) {
            prepare {
                assert(child.parent == null)
                if previous != null {
                    assert(previous!.parent == self)
                }
            }
            child.previous = previous
            if previous == null {
                child.next = self.first
                self.first = child
            } else {
                child.next = previous!.next
                previous!.next = child
            }
            if child.next == null {
                self.last = child
            } else {
                child.next!.previous = child
            }
            child.parent = self
        }

        // Mirror insert_after: null means after the tail.
        pub add func insert_before(self, child: C, next: C?) {
            prepare {
                assert(child.parent == null)
                if next != null {
                    assert(next!.parent == self)
                }
            }
            child.next = next
            if next == null {
                child.previous = self.last
                self.last = child
            } else {
                child.previous = next!.previous
                next!.previous = child
            }
            if child.previous == null {
                self.first = child
            } else {
                child.previous!.next = child
            }
            child.parent = self
        }

        pub remove func remove(self, child: C) {
            prepare {
                assert(child.parent == self)
            }
            if child.previous == null {
                self.first = child.next
            } else {
                child.previous!.next = child.next
            }
            if child.next == null {
                self.last = child.previous
            } else {
                child.next!.previous = child.previous
            }
            // Restore the detached invariant before a counted release can run.
            child.previous = null
            child.next = null
            child.parent = null
        }

        partial owns destroy(self) {
            // Finalizers can change the chain. Never cache a successor here.
            while self.first != null {
                self.first!.destroy()
            }
        }

        partial refs destroy(self) {
            while self.first != null {
                self.remove(self.first!)
            }
        }
    }

    class C {
        parent: P?
        previous: C?
        next: C?

        // Deprecated: read .parent directly.
        pub func get_parent(self) -> P? {
            return self.parent
        }

        // Deprecated: read .previous directly.
        pub func get_previous(self) -> C? {
            return self.previous
        }

        // Deprecated: read .next directly.
        pub func get_next(self) -> C? {
            return self.next
        }

        partial owns destroy(self) {
            if self.parent != null {
                self.parent!.remove(self)
            }
        }

        partial refs destroy(self) {
            if self.parent != null {
                self.parent!.remove(self)
            }
        }
    }
}
