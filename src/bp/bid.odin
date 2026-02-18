package bp

// Bid represents a b-thread's declaration for the current round.
Bid :: struct {
	request:   Event_Set,
	wait_for:  Event_Set,
	block:     Event_Set,
	interrupt: Event_Set, // EXTENSION: interrupt — when selected event matches, b-thread terminates (BPjs bp.sync interrupt)
}

// BID_DONE signals that a b-thread has finished executing.
BID_DONE :: Bid{}

// EXTENSION: bid_is_done now checks all four fields (original only checked request + wait_for)
bid_is_done :: proc(b: Bid) -> bool {
	return b.request == nil && b.wait_for == nil && b.block == nil && b.interrupt == nil
}
