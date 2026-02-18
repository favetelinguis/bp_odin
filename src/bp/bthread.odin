package bp

// Step_Proc is the signature for a b-thread step function.
// state:      pointer to the b-thread's private state struct
// last_event: the event that triggered this call, or nil on the first call
// returns:    a Bid, or BID_DONE to signal completion
Step_Proc :: proc(state: rawptr, last_event: Maybe(Event)) -> Bid

// B_Thread represents a single behavioral thread managed by the engine.
B_Thread :: struct {
	name:        string,
	priority:    int, // Lower = higher priority
	step:        Step_Proc,
	state:       rawptr,
	current_bid: Bid,
	done:        bool,
}
