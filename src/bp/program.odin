package bp

MAX_BTHREADS :: 128
MAX_EXT_EVENTS :: 256

// B_Program is the central coordinator that runs the super-step loop.
B_Program :: struct {
	bthreads:      [MAX_BTHREADS]B_Thread,
	bthread_count: int,

	// External event queue (ring buffer)
	ext_queue: [MAX_EXT_EVENTS]Event,
	eq_head:   int,
	eq_tail:   int,
	eq_count:  int,

	// Callback after each event selection
	on_event:     proc(e: Event, ctx: rawptr),
	on_event_ctx: rawptr,

	running: bool,
}

// program_init zero-initializes a B_Program.
program_init :: proc(bp: ^B_Program) {
	bp^ = {}
}

// program_add registers a new b-thread and collects its initial bid.
program_add :: proc(bp: ^B_Program, name: string, priority: int, step: Step_Proc, state: rawptr) {
	assert(bp.bthread_count < MAX_BTHREADS)
	bt := &bp.bthreads[bp.bthread_count]
	bp.bthread_count += 1

	bt.name = name
	bt.priority = priority
	bt.step = step
	bt.state = state
	bt.current_bid = step(state, nil)
	bt.done = bid_is_done(bt.current_bid)
}

// is_blocked returns true if any active b-thread blocks the given event.
is_blocked :: proc(bp: ^B_Program, e: Event) -> bool {
	for i in 0 ..< bp.bthread_count {
		bt := &bp.bthreads[i]
		if bt.done do continue
		if event_set_contains(bt.current_bid.block, e) do return true
	}
	return false
}

// select_event picks the highest-priority requested event that is not blocked.
select_event :: proc(bp: ^B_Program) -> (Event, bool) {
	best_event: Event
	best_priority := max(int)
	found := false

	for i in 0 ..< bp.bthread_count {
		bt := &bp.bthreads[i]
		if bt.done do continue

		req := bt.current_bid.request
		switch r in req {
		case Event_Set_One:
			if !is_blocked(bp, r.event) && bt.priority < best_priority {
				best_event = r.event
				best_priority = bt.priority
				found = true
			}
		case Event_Set_List:
			for e in r.events {
				if !is_blocked(bp, e) && bt.priority < best_priority {
					best_event = e
					best_priority = bt.priority
					found = true
					break
				}
			}
		case Event_Set_None, Event_Set_Pred, Event_Set_All, Event_Set_Not:
		// Skip — cannot enumerate concrete events from these
		}
	}
	return best_event, found
}

// program_run executes the super-step loop until quiescence.
program_run :: proc(bp: ^B_Program) {
	bp.running = true
	defer bp.running = false

	for {
		// 1. Try internal event selection
		event, ok := select_event(bp)
		if !ok {
			// 2. Try external event queue
			if bp.eq_count > 0 {
				event = bp.ext_queue[bp.eq_head]
				bp.eq_head = (bp.eq_head + 1) % MAX_EXT_EVENTS
				bp.eq_count -= 1
			} else {
				break // 3. Quiescence
			}
		}

		// Notify listener
		if bp.on_event != nil {
			bp.on_event(event, bp.on_event_ctx)
		}

		// Advance matching b-threads
		for i in 0 ..< bp.bthread_count {
			bt := &bp.bthreads[i]
			if bt.done do continue

			// EXTENSION: interrupt — if the selected event matches interrupt, kill this b-thread
			// without calling its step function. Interrupt takes precedence over request/wait_for.
			if event_set_contains(bt.current_bid.interrupt, event) {
				bt.done = true
				continue
			}

			requested := event_set_contains(bt.current_bid.request, event)
			waited := event_set_contains(bt.current_bid.wait_for, event)

			if requested || waited {
				bt.current_bid = bt.step(bt.state, event)
				bt.done = bid_is_done(bt.current_bid)
			}
		}
	}
}

// program_enqueue adds an external event. If the engine is not running, starts a super-step.
program_enqueue :: proc(bp: ^B_Program, event: Event) {
	assert(bp.eq_count < MAX_EXT_EVENTS)
	bp.ext_queue[bp.eq_tail] = event
	bp.eq_tail = (bp.eq_tail + 1) % MAX_EXT_EVENTS
	bp.eq_count += 1

	if !bp.running {
		program_run(bp)
	}
}
