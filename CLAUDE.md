# BP-Odin: Behavioral Programming Engine

## Overview

A faithful implementation of Behavioral Programming (BP) — the paradigm by Harel, Marron & Weiss (CACM 2012) — written from scratch in Odin. BP models reactive systems as a collection of **b-threads**: independent modules that each describe one behavioral scenario. A central **event arbiter** coordinates them through a synchronous, round-based protocol called the **super-step**.

## BP Theory Summary

### The Super-Step Algorithm

1. Each b-thread is called and returns a **bid**: `{request, wait_for, block, interrupt}`
2. **Event Selection**: the arbiter picks an event that is *requested by at least one b-thread* AND *not blocked by any b-thread*. Ties are broken by b-thread priority (lower number = higher priority).
3. **Propagation**: b-threads that requested or waited-for the selected event are called again with that event, producing new bids.
4. **Repeat** until no event can be selected (**quiescence**).
5. **External events** can be injected to restart the cycle.

### Computational Model

No coroutines, no threads. Each b-thread is a **step function** — a plain Odin procedure that the engine calls each round. It receives the last selected event and its own private state (via `rawptr`), and returns a bid. The engine is just a loop that collects bids and selects events. This makes the entire execution model explicit and visible.

## Architecture

```
+----------------------------------------------------------+
|                      B_Program                           |
|  +---------------------------------------------------+  |
|  |  B-Thread Array (step procs + state pointers)     |  |
|  +---------------------------------------------------+  |
|  |  External Event Queue (ring buffer)               |  |
|  +---------------------------------------------------+  |
|  |  Super-Step Loop (arbiter)                        |  |
|  |    1. Call each active b-thread -> collect bids   |  |
|  |    2. Select event (requested & not blocked)      |  |
|  |    3. Notify: re-call matching b-threads          |  |
|  |    4. Repeat until quiescence                     |  |
|  +---------------------------------------------------+  |
+----------------------------------------------------------+
```

## File Structure

```
src/bp/
  event.odin     -- Event, Event_Set (tagged union incl. Event_Set_Not), event_set_contains, constructors
  bid.odin       -- Bid struct (incl. interrupt field), BID_DONE sentinel, bid_is_done
  bthread.odin   -- B_Thread struct, Step_Proc type
  program.odin   -- B_Program, program_init, program_add, select_event, is_blocked,
                    program_run (incl. interrupt handling), program_enqueue
examples/
  hot_cold/
    main.odin    -- Canonical hot/cold interleaving example
  dining_philosophers/
    main.odin    -- Dining philosophers with fork-based mutual exclusion
  traffic_light/
    main.odin    -- Traffic light with pedestrian phase and emergency override (demonstrates eset_not)
  tic_tac_toe/
    main.odin    -- Tic-tac-toe with strategy b-threads (demonstrates interrupt and bid_is_done fix)
```

## API Reference

### Event (`event.odin`)

```odin
Event :: struct { type: string, data: rawptr }
```

- `event_equals(a, b: Event) -> bool` — compares by `type` field.

### Event_Set (`event.odin`)

A tagged union representing a set of events:

```odin
Event_Set :: union { Event_Set_None, Event_Set_One, Event_Set_List, Event_Set_Pred, Event_Set_All, Event_Set_Not }
```

| Variant          | Meaning                              |
|------------------|--------------------------------------|
| `Event_Set_None` | Empty set                            |
| `Event_Set_One`  | Exactly one event                    |
| `Event_Set_List` | A slice of events                    |
| `Event_Set_Pred` | Any event matching a predicate proc  |
| `Event_Set_All`  | All events (universal set)           |
| `Event_Set_Not`  | Complement/negation of an event set (EXTENSION) |
| `nil`            | Empty set (zero-value union)         |

- `event_set_contains(set: Event_Set, e: Event) -> bool` — membership test.
- Constructors: `eset_none()`, `eset_one(e)`, `eset_list(es)`, `eset_pred(p)`, `eset_all()`, `eset_not(inner)`.

### Bid (`bid.odin`)

```odin
Bid :: struct { request: Event_Set, wait_for: Event_Set, block: Event_Set, interrupt: Event_Set }
```

- `BID_DONE :: Bid{}` — sentinel indicating a b-thread is finished.
- `bid_is_done(b: Bid) -> bool` — true when all four fields (`request`, `wait_for`, `block`, `interrupt`) are nil.
- `interrupt` (EXTENSION): when the selected event matches this set, the b-thread is terminated without calling its step function. Equivalent to BPjs `bp.sync({interrupt: ...})`.

### B_Thread (`bthread.odin`)

```odin
Step_Proc :: proc(state: rawptr, last_event: Maybe(Event)) -> Bid
B_Thread :: struct { name: string, priority: int, step: Step_Proc, state: rawptr, current_bid: Bid, done: bool }
```

### B_Program (`program.odin`)

```odin
B_Program :: struct { ... }  // Holds up to 128 b-threads and 256 external events
```

- `program_init(bp: ^B_Program)` — zero-initializes the program.
- `program_add(bp, name, priority, step, state)` — registers a b-thread and collects its initial bid.
- `select_event(bp) -> (Event, bool)` — picks the highest-priority requested non-blocked event.
- `is_blocked(bp, e) -> bool` — checks if any b-thread blocks the event.
- `program_run(bp)` — runs the super-step loop until quiescence.
- `program_enqueue(bp, event)` — adds an external event; starts a super-step if not already running.

## How to Write a B-Thread

A b-thread is a step function with private state:

1. **Define a state struct** for any data the b-thread needs across rounds:
   ```odin
   My_State :: struct { counter: int }
   ```

2. **Write the step procedure** matching `Step_Proc`:
   ```odin
   my_step :: proc(state: rawptr, last_event: Maybe(bp.Event)) -> bp.Bid {
       s := cast(^My_State)state
       // Return BID_DONE when finished
       if s.counter <= 0 do return bp.BID_DONE
       s.counter -= 1
       // Return a bid: request, wait_for, and/or block
       return bp.Bid{ request = bp.eset_one(bp.Event{type = "MY_EVENT"}) }
   }
   ```

3. **Register it** with `program_add`:
   ```odin
   my_state := My_State{counter = 5}
   bp.program_add(&program, "MyThread", priority = 1, my_step, &my_state)
   ```

The step function is called:
- Once at registration time with `last_event = nil` (initial bid).
- Each round where its requested or waited-for event was selected, with `last_event` set to that event.

### Bid Construction Patterns

| Pattern | Bid |
|---------|-----|
| Request an event | `Bid{ request = eset_one(e) }` |
| Wait for an event | `Bid{ wait_for = eset_one(e) }` |
| Block an event | `Bid{ block = eset_one(e) }` |
| Wait and block | `Bid{ wait_for = eset_one(e), block = eset_one(other) }` |
| Interrupt on event | `Bid{ wait_for = eset_pred(p), interrupt = eset_pred(end) }` |
| Block all except one | `Bid{ request = eset_one(e), block = eset_not(&allowed) }` |
| Finished | `BID_DONE` (or `Bid{}`) |

## How to Extend the Engine

### New Event_Set Variants

1. Add a new struct (e.g. `Event_Set_Range :: struct { min, max: int }`).
2. Add it to the `Event_Set` union.
3. Add a case in `event_set_contains`.
4. Add a constructor proc.

### Custom Event Selection Strategies

Replace or wrap `select_event` in `program.odin`. The current strategy is priority-based (lowest priority number wins). Alternatives:
- Random selection among non-blocked requested events.
- Round-robin among b-threads.
- Weighted selection.

### Adding New Examples

1. Create a new directory under `examples/`.
2. Write a `main.odin` with `package main`.
3. Import the engine: `import bp "bp:bp"`.
4. Build: `odin build examples/your_example -collection:bp=src -out:your_example`.

## Build & Run

```sh
# Build the hot/cold example
odin build examples/hot_cold -collection:bp=src -out:hot_cold

# Run it
./hot_cold
```

Expected output:
```
Event: HOT
Event: COLD
Event: HOT
Event: COLD
Event: HOT
Event: COLD
```

## Hot/Cold Example Walkthrough

Three b-threads are registered:
- **AddHot** (priority 1): requests HOT three times, then finishes.
- **AddCold** (priority 1): requests COLD three times, then finishes.
- **Interleave** (priority 0): alternates blocking HOT and COLD to enforce strict alternation.

### Super-Step Trace

| Round | AddHot bid | AddCold bid | Interleave bid | Selected |
|-------|-----------|------------|----------------|----------|
| 1 | req HOT | req COLD | wait HOT, block COLD | HOT |
| 2 | req HOT | req COLD | wait COLD, block HOT | COLD |
| 3 | req HOT | req COLD | wait HOT, block COLD | HOT |
| 4 | req HOT | req COLD | wait COLD, block HOT | COLD |
| 5 | req HOT | req COLD | wait HOT, block COLD | HOT |
| 6 | done | req COLD | wait COLD, block HOT | COLD |
| 7 | done | done | (quiescence) | — |

Interleave has priority 0 (highest), so its blocking decisions always take effect. AddHot and AddCold both have priority 1. When Interleave blocks COLD, only HOT is selectable (and vice versa), producing the alternating pattern.
