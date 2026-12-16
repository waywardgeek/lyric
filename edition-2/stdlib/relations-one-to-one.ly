// A membership occupies both slots or neither. The binding owns any
// reference charge; the two structural slots are borrowed links.
package std.relations

pub interface OneToOne<parent P, child C> {
    class P {
        child: C?

        // Deprecated: read .child directly.
        pub func get_child(self) -> C? {
            return self.child
        }

        pub add func insert(self, child: C) {
            prepare {
                assert(self.child == null)
                assert(child.parent == null)
            }
            self.child = child
            child.parent = self
        }

        pub remove func remove(self, child: C) {
            prepare {
                assert(self.child == child)
                assert(child.parent == self)
            }
            self.child = null
            child.parent = null
        }

        partial owns destroy(self) {
            // Finalization sees the link. Child teardown detaches it;
            // user cleanup may also have attached a different child.
            while self.child != null {
                self.child!.destroy()
            }
        }

        partial refs destroy(self) {
            if self.child != null {
                self.remove(self.child!)
            }
        }
    }

    class C {
        parent: P?

        // Deprecated: read .parent directly.
        pub func get_parent(self) -> P? {
            return self.parent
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
