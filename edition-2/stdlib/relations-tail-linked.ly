// The tail buys constant-time append, not constant-time removal.
package std.relations

pub interface TailLinked<parent P, child C> {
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
            self.first = child
            if self.last == null {
                self.last = child
            }
            child.parent = self
        }

        pub add func append(self, child: C) {
            prepare {
                assert(child.parent == null)
            }
            if self.last == null {
                self.first = child
            } else {
                self.last!.next = child
            }
            self.last = child
            child.parent = self
        }

        // A null predecessor selects the head. Only child joins the list.
        pub add func insert_after(self, child: C, previous: C?) {
            prepare {
                assert(child.parent == null)
                if previous != null {
                    assert(previous!.parent == self)
                }
            }
            if previous == null {
                child.next = self.first
                self.first = child
            } else {
                child.next = previous!.next
                previous!.next = child
            }
            if child.next == null {
                self.last = child
            }
            child.parent = self
        }

        pub remove func remove(self, child: C) {
            prepare {
                assert(child.parent == self)
            }
            // Any removal except the head needs to find the incoming link.
            if self.first == child {
                self.first = child.next
                if self.last == child {
                    self.last = null
                }
            } else {
                var previous = self.first!
                while previous.next != child {
                    previous = previous.next!
                }
                previous.next = child.next
                if self.last == child {
                    self.last = previous
                }
            }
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
        next: C?

        // Deprecated: read .parent directly.
        pub func get_parent(self) -> P? {
            return self.parent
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
