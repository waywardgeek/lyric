package compiler

// Unicode operations are value computations over pinned immutable tables.
// XID predicates exclude underscore; identifier scanning handles it explicitly.
func xid_start(scalar: u32) -> bool
func xid_continue(scalar: u32) -> bool

// Clear and reuse both output buffers. Input must not alias either buffer.
// Input scalars are already validated Unicode scalar values.
func normalize_nfc(const input: [u32], var decomposed: [u32], var normalized: [u32])
