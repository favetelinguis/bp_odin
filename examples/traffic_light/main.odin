package main

import "core:fmt"
import bp "bp:bp"

// Events
GREEN     :: bp.Event{type = "GREEN"}
YELLOW    :: bp.Event{type = "YELLOW"}
RED       :: bp.Event{type = "RED"}
WALK      :: bp.Event{type = "WALK"}
EMERGENCY :: bp.Event{type = "EMERGENCY"}

// NormalCycle: requests GREEN -> YELLOW -> RED, repeating for a number of cycles.
Cycle_Phase :: enum {
	Green,
	Yellow,
	Red,
}

Cycle_State :: struct {
	phase:     Cycle_Phase,
	remaining: int,
}

normal_cycle_step :: proc(state: rawptr, last_event: Maybe(bp.Event)) -> bp.Bid {
	s := cast(^Cycle_State)state
	switch s.phase {
	case .Green:
		if s.remaining <= 0 do return bp.BID_DONE
		s.phase = .Yellow
		return bp.Bid{request = bp.eset_one(GREEN)}
	case .Yellow:
		s.phase = .Red
		return bp.Bid{request = bp.eset_one(YELLOW)}
	case .Red:
		s.remaining -= 1
		s.phase = .Green
		return bp.Bid{request = bp.eset_one(RED)}
	}
	return bp.BID_DONE
}

// PedestrianPhase: waits for RED, then requests WALK. Repeats.
Pedestrian_Phase :: enum {
	Waiting_For_Red,
	Requesting_Walk,
}

Pedestrian_State :: struct {
	phase:     Pedestrian_Phase,
	remaining: int,
}

pedestrian_step :: proc(state: rawptr, last_event: Maybe(bp.Event)) -> bp.Bid {
	s := cast(^Pedestrian_State)state
	switch s.phase {
	case .Waiting_For_Red:
		if s.remaining <= 0 do return bp.BID_DONE
		s.phase = .Requesting_Walk
		return bp.Bid{wait_for = bp.eset_one(RED)}
	case .Requesting_Walk:
		s.remaining -= 1
		s.phase = .Waiting_For_Red
		return bp.Bid{request = bp.eset_one(WALK)}
	}
	return bp.BID_DONE
}

// EmergencyOverride: waits for RED, then forces EMERGENCY by blocking everything except EMERGENCY.
// Demonstrates Event_Set_Not (EXTENSION: eset_not).
Emergency_Phase :: enum {
	Wait_For_Red,
	Force_Emergency,
	Done,
}

Emergency_State :: struct {
	phase:         Emergency_Phase,
	allowed_event: bp.Event_Set, // stable storage for eset_not to point to
}

emergency_step :: proc(state: rawptr, last_event: Maybe(bp.Event)) -> bp.Bid {
	s := cast(^Emergency_State)state
	switch s.phase {
	case .Wait_For_Red:
		s.phase = .Force_Emergency
		return bp.Bid{wait_for = bp.eset_one(RED)}
	case .Force_Emergency:
		s.phase = .Done
		// EXTENSION: eset_not — block everything except EMERGENCY, forcing it to be selected
		s.allowed_event = bp.eset_one(EMERGENCY)
		return bp.Bid{
			request = bp.eset_one(EMERGENCY),
			block   = bp.eset_not(&s.allowed_event),
		}
	case .Done:
		return bp.BID_DONE
	}
	return bp.BID_DONE
}

print_event :: proc(e: bp.Event, ctx: rawptr) {
	fmt.println("Event:", e.type)
}

main :: proc() {
	program: bp.B_Program
	bp.program_init(&program)
	program.on_event = print_event

	cycle_state := Cycle_State{phase = .Green, remaining = 3}
	ped_state := Pedestrian_State{phase = .Waiting_For_Red, remaining = 3}

	emergency_state := Emergency_State{phase = .Wait_For_Red}

	bp.program_add(&program, "NormalCycle", 1, normal_cycle_step, &cycle_state)
	bp.program_add(&program, "PedestrianPhase", 0, pedestrian_step, &ped_state)
	bp.program_add(&program, "EmergencyOverride", 0, emergency_step, &emergency_state)

	bp.program_run(&program)
}
