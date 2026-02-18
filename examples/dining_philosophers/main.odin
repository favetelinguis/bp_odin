package main

import "core:fmt"
import bp "bp:bp"

// 3 philosophers, 3 forks.
// Philosopher i uses left fork i and right fork (i+1)%3.
// Events: PICK_i_j (philosopher i picks fork j), PUT_i_j (puts down), EAT_i

NUM_PHILOSOPHERS :: 3
NUM_MEALS :: 2

// All events stored as package-level constants for easy reference.
// PICK events: philosopher i picks fork j
PICK_0_0 :: bp.Event{type = "PICK_0_0"}
PICK_0_1 :: bp.Event{type = "PICK_0_1"}
PICK_1_1 :: bp.Event{type = "PICK_1_1"}
PICK_1_2 :: bp.Event{type = "PICK_1_2"}
PICK_2_2 :: bp.Event{type = "PICK_2_2"}
PICK_2_0 :: bp.Event{type = "PICK_2_0"}

// PUT events: philosopher i puts fork j
PUT_0_0 :: bp.Event{type = "PUT_0_0"}
PUT_0_1 :: bp.Event{type = "PUT_0_1"}
PUT_1_1 :: bp.Event{type = "PUT_1_1"}
PUT_1_2 :: bp.Event{type = "PUT_1_2"}
PUT_2_2 :: bp.Event{type = "PUT_2_2"}
PUT_2_0 :: bp.Event{type = "PUT_2_0"}

// EAT events
EAT_0 :: bp.Event{type = "EAT_0"}
EAT_1 :: bp.Event{type = "EAT_1"}
EAT_2 :: bp.Event{type = "EAT_2"}

// Philosopher b-thread: pick left -> pick right -> eat -> put right -> put left. Repeat.
Phil_Phase :: enum {
	Pick_Left,
	Pick_Right,
	Eat,
	Put_Right,
	Put_Left,
}

Phil_State :: struct {
	id:         int,
	phase:      Phil_Phase,
	meals_left: int,
	pick_left:  bp.Event,
	pick_right: bp.Event,
	put_left:   bp.Event,
	put_right:  bp.Event,
	eat:        bp.Event,
}

philosopher_step :: proc(state: rawptr, last_event: Maybe(bp.Event)) -> bp.Bid {
	s := cast(^Phil_State)state
	switch s.phase {
	case .Pick_Left:
		if s.meals_left <= 0 do return bp.BID_DONE
		s.phase = .Pick_Right
		return bp.Bid{request = bp.eset_one(s.pick_left)}
	case .Pick_Right:
		s.phase = .Eat
		return bp.Bid{request = bp.eset_one(s.pick_right)}
	case .Eat:
		s.phase = .Put_Right
		return bp.Bid{request = bp.eset_one(s.eat)}
	case .Put_Right:
		s.phase = .Put_Left
		return bp.Bid{request = bp.eset_one(s.put_right)}
	case .Put_Left:
		s.meals_left -= 1
		s.phase = .Pick_Left
		return bp.Bid{request = bp.eset_one(s.put_left)}
	}
	return bp.BID_DONE
}

// Fork b-thread: when free, waits for either adjacent philosopher's pickup.
// When held, blocks the other philosopher's pickup and waits for putdown.
Fork_State :: struct {
	fork_id:    int,
	held:       bool,
	holder:     int, // which philosopher holds it
	// The two philosophers that can use this fork
	phil_a:     int, // lower-index philosopher
	phil_b:     int, // higher-index philosopher
	// Events for this fork
	pick_a:     bp.Event, // phil_a picks this fork
	pick_b:     bp.Event, // phil_b picks this fork
	put_a:      bp.Event, // phil_a puts this fork
	put_b:      bp.Event, // phil_b puts this fork
	// Scratch space for event lists
	wait_evts:  [2]bp.Event,
}

fork_step :: proc(state: rawptr, last_event: Maybe(bp.Event)) -> bp.Bid {
	s := cast(^Fork_State)state

	if !s.held {
		// Free: wait for either philosopher to pick up this fork
		s.wait_evts[0] = s.pick_a
		s.wait_evts[1] = s.pick_b
		return bp.Bid{wait_for = bp.eset_list(s.wait_evts[:])}
	} else {
		// Held by someone: block the other philosopher's pickup, wait for putdown
		if s.holder == s.phil_a {
			return bp.Bid{
				block    = bp.eset_one(s.pick_b),
				wait_for = bp.eset_one(s.put_a),
			}
		} else {
			return bp.Bid{
				block    = bp.eset_one(s.pick_a),
				wait_for = bp.eset_one(s.put_b),
			}
		}
	}
}

// fork_on_event is a wrapper that updates fork state when pickup/putdown events occur.
// We use the on_event callback to track fork state changes.
Fork_Tracker :: struct {
	forks: [NUM_PHILOSOPHERS]^Fork_State,
}

// We need to update fork held state. Since fork_step returns bids based on held state,
// we need to update held BEFORE the step function is called for the next round.
// The engine calls on_event before re-calling step functions, but actually it calls
// on_event then advances matching b-threads. We need fork state updated when
// the fork's wait_for matches.
// Solution: update the fork state inside the step function itself using last_event.

fork_step_v2 :: proc(state: rawptr, last_event: Maybe(bp.Event)) -> bp.Bid {
	s := cast(^Fork_State)state

	// Update state based on last event
	if e, ok := last_event.?; ok {
		if bp.event_equals(e, s.pick_a) {
			s.held = true
			s.holder = s.phil_a
		} else if bp.event_equals(e, s.pick_b) {
			s.held = true
			s.holder = s.phil_b
		} else if bp.event_equals(e, s.put_a) || bp.event_equals(e, s.put_b) {
			s.held = false
		}
	}

	if !s.held {
		// Free: wait for either philosopher to pick up this fork
		s.wait_evts[0] = s.pick_a
		s.wait_evts[1] = s.pick_b
		return bp.Bid{wait_for = bp.eset_list(s.wait_evts[:])}
	} else {
		// Held: block the other philosopher's pickup, wait for putdown
		if s.holder == s.phil_a {
			return bp.Bid{
				block    = bp.eset_one(s.pick_b),
				wait_for = bp.eset_one(s.put_a),
			}
		} else {
			return bp.Bid{
				block    = bp.eset_one(s.pick_a),
				wait_for = bp.eset_one(s.put_b),
			}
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

	// Philosopher states
	// Phil 0: left fork 0, right fork 1
	// Phil 1: left fork 1, right fork 2
	// Phil 2: left fork 2, right fork 0
	phil_states: [NUM_PHILOSOPHERS]Phil_State
	phil_states[0] = Phil_State{
		id = 0, phase = .Pick_Left, meals_left = NUM_MEALS,
		pick_left = PICK_0_0, pick_right = PICK_0_1,
		put_left = PUT_0_0, put_right = PUT_0_1,
		eat = EAT_0,
	}
	phil_states[1] = Phil_State{
		id = 1, phase = .Pick_Left, meals_left = NUM_MEALS,
		pick_left = PICK_1_1, pick_right = PICK_1_2,
		put_left = PUT_1_1, put_right = PUT_1_2,
		eat = EAT_1,
	}
	phil_states[2] = Phil_State{
		id = 2, phase = .Pick_Left, meals_left = NUM_MEALS,
		pick_left = PICK_2_2, pick_right = PICK_2_0,
		put_left = PUT_2_2, put_right = PUT_2_0,
		eat = EAT_2,
	}

	// Fork states
	// Fork 0: shared by phil 0 and phil 2
	// Fork 1: shared by phil 0 and phil 1
	// Fork 2: shared by phil 1 and phil 2
	fork_states: [NUM_PHILOSOPHERS]Fork_State
	fork_states[0] = Fork_State{
		fork_id = 0, held = false,
		phil_a = 0, phil_b = 2,
		pick_a = PICK_0_0, pick_b = PICK_2_0,
		put_a = PUT_0_0, put_b = PUT_2_0,
	}
	fork_states[1] = Fork_State{
		fork_id = 1, held = false,
		phil_a = 0, phil_b = 1,
		pick_a = PICK_0_1, pick_b = PICK_1_1,
		put_a = PUT_0_1, put_b = PUT_1_1,
	}
	fork_states[2] = Fork_State{
		fork_id = 2, held = false,
		phil_a = 1, phil_b = 2,
		pick_a = PICK_1_2, pick_b = PICK_2_2,
		put_a = PUT_1_2, put_b = PUT_2_2,
	}

	// Register fork b-threads first (priority 0 — their blocking takes effect)
	bp.program_add(&program, "Fork0", 0, fork_step_v2, &fork_states[0])
	bp.program_add(&program, "Fork1", 0, fork_step_v2, &fork_states[1])
	bp.program_add(&program, "Fork2", 0, fork_step_v2, &fork_states[2])

	// Register philosopher b-threads (priority 1)
	bp.program_add(&program, "Phil0", 1, philosopher_step, &phil_states[0])
	bp.program_add(&program, "Phil1", 1, philosopher_step, &phil_states[1])
	bp.program_add(&program, "Phil2", 1, philosopher_step, &phil_states[2])

	fmt.println("--- Dining Philosophers (3 philosophers, 2 meals each) ---")
	fmt.println("BP's deterministic selection means philosophers eat sequentially.")
	fmt.println()

	bp.program_run(&program)
}
