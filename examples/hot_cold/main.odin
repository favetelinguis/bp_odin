package main

import "core:fmt"
import bp "bp:bp"

HOT :: bp.Event{type = "HOT"}
COLD :: bp.Event{type = "COLD"}

// Counter_State tracks how many events a b-thread still wants to request.
Counter_State :: struct {
	remaining: int,
}

// add_hot_step requests HOT once per round until the counter runs out.
add_hot_step :: proc(state: rawptr, last_event: Maybe(bp.Event)) -> bp.Bid {
	s := cast(^Counter_State)state
	if s.remaining <= 0 do return bp.BID_DONE
	s.remaining -= 1
	return bp.Bid{request = bp.eset_one(HOT)}
}

// add_cold_step requests COLD once per round until the counter runs out.
add_cold_step :: proc(state: rawptr, last_event: Maybe(bp.Event)) -> bp.Bid {
	s := cast(^Counter_State)state
	if s.remaining <= 0 do return bp.BID_DONE
	s.remaining -= 1
	return bp.Bid{request = bp.eset_one(COLD)}
}

// Interleave_State alternates which event to block each round.
Interleave_State :: struct {
	block_hot: bool,
}

// interleave_step enforces alternation by blocking one event type and waiting for the other.
interleave_step :: proc(state: rawptr, last_event: Maybe(bp.Event)) -> bp.Bid {
	s := cast(^Interleave_State)state
	if s.block_hot {
		s.block_hot = false
		return bp.Bid{
			wait_for = bp.eset_one(COLD),
			block    = bp.eset_one(HOT),
		}
	} else {
		s.block_hot = true
		return bp.Bid{
			wait_for = bp.eset_one(HOT),
			block    = bp.eset_one(COLD),
		}
	}
}

print_event :: proc(e: bp.Event, ctx: rawptr) {
	fmt.println("Event:", e.type)
}

main :: proc() {
	program: bp.B_Program
	bp.program_init(&program)
	program.on_event = print_event

	hot_state := Counter_State{remaining = 3}
	cold_state := Counter_State{remaining = 3}
	interleave_state := Interleave_State{block_hot = false}

	bp.program_add(&program, "AddHot", 1, add_hot_step, &hot_state)
	bp.program_add(&program, "AddCold", 1, add_cold_step, &cold_state)
	bp.program_add(&program, "Interleave", 0, interleave_step, &interleave_state)

	bp.program_run(&program)
}
