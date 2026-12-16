package std.relations

// The buffer owns its backing. Each membership, not each slot, accounts
// for one reference to a counted child. Order may change on removal.
pub interface ArrayList<parent P, child C> {
    class P {
        children: [C?]

        pub func get_length(self) -> u64 {
            return len(self.children)
        }

        pub func get_at(self, index: u64) -> C {
            return self.children[index]!
        }

        pub func each(self) -> gen C {
            var index = 0u64
            while index < len(self.children) {
                yield self.children[index]!
                index += 1u64
            }
        }

        pub add func append(self, child: C) {
            prepare {
                assert(child.parent == null)
            }
            let index = len(self.children)
            self.children.resize(index + 1u64)
            self.children[index] = child
            child.index = index
            child.parent = self
        }

        pub remove func remove(self, child: C) {
            prepare {
                assert(child.parent == self)
                assert(child.index < len(self.children))
                assert(self.children[child.index] == child)
            }
            let index = child.index
            let last = len(self.children) - 1u64
            if index != last {
                let moved: C = self.children[last]!
                self.children[index] = moved
                moved.index = index
            }
            // Hide the duplicate from ordinary suffix cleanup. Keep capacity
            // for the next append, even when the list becomes empty.
            self.children[last] = null
            self.children.truncate(last)
            child.index = 0u64
            child.parent = null
        }

        partial owns destroy(self) {
            // Destruction runs the finalizer before detaching this child.
            while len(self.children) != 0u64 {
                self.children[len(self.children) - 1u64]!.destroy()
            }
        }

        partial refs destroy(self) {
            while len(self.children) != 0u64 {
                self.remove(self.children[len(self.children) - 1u64]!)
            }
        }
    }

    class C {
        parent: P?
        index: u64

        // Deprecated: read .parent directly.
        pub func get_parent(self) -> P? {
            return self.parent
        }

        // Zero means either first or detached. Test the parent for membership.
        pub func get_index(self) -> u64 {
            return self.index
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
