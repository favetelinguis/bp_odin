package main

import "core:fmt"
import bp "bp:bp"

// Events: X_rc and O_rc for each cell (r,c in 0..2), plus game-end events
X_00 :: bp.Event{type = "X(0,0)"}
X_01 :: bp.Event{type = "X(0,1)"}
X_02 :: bp.Event{type = "X(0,2)"}
X_10 :: bp.Event{type = "X(1,0)"}
X_11 :: bp.Event{type = "X(1,1)"}
X_12 :: bp.Event{type = "X(1,2)"}
X_20 :: bp.Event{type = "X(2,0)"}
X_21 :: bp.Event{type = "X(2,1)"}
X_22 :: bp.Event{type = "X(2,2)"}

O_00 :: bp.Event{type = "O(0,0)"}
O_01 :: bp.Event{type = "O(0,1)"}
O_02 :: bp.Event{type = "O(0,2)"}
O_10 :: bp.Event{type = "O(1,0)"}
O_11 :: bp.Event{type = "O(1,1)"}
O_12 :: bp.Event{type = "O(1,2)"}
O_20 :: bp.Event{type = "O(2,0)"}
O_21 :: bp.Event{type = "O(2,1)"}
O_22 :: bp.Event{type = "O(2,2)"}

X_WINS :: bp.Event{type = "X_WINS"}
O_WINS :: bp.Event{type = "O_WINS"}
DRAW   :: bp.Event{type = "DRAW"}

// Lookup tables for events by cell
x_moves := [3][3]bp.Event{
	{X_00, X_01, X_02},
	{X_10, X_11, X_12},
	{X_20, X_21, X_22},
}

o_moves := [3][3]bp.Event{
	{O_00, O_01, O_02},
	{O_10, O_11, O_12},
	{O_20, O_21, O_22},
}

// All X moves and all O moves as flat arrays
all_x_moves := [9]bp.Event{X_00, X_01, X_02, X_10, X_11, X_12, X_20, X_21, X_22}
all_o_moves := [9]bp.Event{O_00, O_01, O_02, O_10, O_11, O_12, O_20, O_21, O_22}

// Predicates for event sets
is_x_move :: proc(e: bp.Event) -> bool {
	for m in all_x_moves {
		if bp.event_equals(e, m) do return true
	}
	return false
}

is_o_move :: proc(e: bp.Event) -> bool {
	for m in all_o_moves {
		if bp.event_equals(e, m) do return true
	}
	return false
}

is_any_move :: proc(e: bp.Event) -> bool {
	return is_x_move(e) || is_o_move(e)
}

is_game_end :: proc(e: bp.Event) -> bool {
	return bp.event_equals(e, X_WINS) || bp.event_equals(e, O_WINS) || bp.event_equals(e, DRAW)
}

// SquareTaken(r,c): waits for X_rc or O_rc, then blocks both permanently.
// EXTENSION: bid_is_done fix — block-only bids now keep the b-thread alive,
// so no artificial wait_for is needed.
Square_State :: struct {
	r, c:       int,
	taken:      bool,
	both_evts:  [2]bp.Event, // X_rc, O_rc — scratch for eset_list
}

square_taken_step :: proc(state: rawptr, last_event: Maybe(bp.Event)) -> bp.Bid {
	s := cast(^Square_State)state

	if e, ok := last_event.?; ok {
		x_evt := x_moves[s.r][s.c]
		o_evt := o_moves[s.r][s.c]
		if bp.event_equals(e, x_evt) || bp.event_equals(e, o_evt) {
			s.taken = true
		}
	}

	s.both_evts[0] = x_moves[s.r][s.c]
	s.both_evts[1] = o_moves[s.r][s.c]

	if !s.taken {
		// Wait for either move on this square
		return bp.Bid{wait_for = bp.eset_list(s.both_evts[:])}
	} else {
		// EXTENSION: bid_is_done fix — block-only bid keeps b-thread alive
		return bp.Bid{
			block = bp.eset_list(s.both_evts[:]),
		}
	}
}

// EnforceTurns: alternates blocking all O-moves then all X-moves.
// X goes first.
// EXTENSION: interrupt — no manual game-end check needed, uses predicates instead of arrays.
Turns_State :: struct {
	x_turn: bool,
}

enforce_turns_step :: proc(state: rawptr, last_event: Maybe(bp.Event)) -> bp.Bid {
	s := cast(^Turns_State)state

	if s.x_turn {
		// X's turn: block all O moves
		s.x_turn = false
		return bp.Bid{
			block     = bp.eset_pred(is_o_move),
			wait_for  = bp.eset_pred(is_any_move),
			interrupt = bp.eset_pred(is_game_end), // EXTENSION: interrupt
		}
	} else {
		// O's turn: block all X moves
		s.x_turn = true
		return bp.Bid{
			block     = bp.eset_pred(is_x_move),
			wait_for  = bp.eset_pred(is_any_move),
			interrupt = bp.eset_pred(is_game_end), // EXTENSION: interrupt
		}
	}
}

// XStrategy: requests all X moves in preference order (center, corners, edges).
// select_event picks the first unblocked from the list.
// EXTENSION: interrupt — no manual game-end check needed.
X_Strategy_State :: struct {
	moves: [9]bp.Event, // preference-ordered
}

x_strategy_step :: proc(state: rawptr, last_event: Maybe(bp.Event)) -> bp.Bid {
	s := cast(^X_Strategy_State)state

	return bp.Bid{
		request   = bp.eset_list(s.moves[:]),
		wait_for  = bp.eset_pred(is_any_move),
		interrupt = bp.eset_pred(is_game_end), // EXTENSION: interrupt
	}
}

// OStrategy: same as XStrategy but for O moves.
// EXTENSION: interrupt — no manual game-end check needed.
O_Strategy_State :: struct {
	moves: [9]bp.Event, // preference-ordered
}

o_strategy_step :: proc(state: rawptr, last_event: Maybe(bp.Event)) -> bp.Bid {
	s := cast(^O_Strategy_State)state

	return bp.Bid{
		request   = bp.eset_list(s.moves[:]),
		wait_for  = bp.eset_pred(is_any_move),
		interrupt = bp.eset_pred(is_game_end), // EXTENSION: interrupt
	}
}

// GameTracker: tracks the board, detects wins and draws.
Cell :: enum {
	Empty,
	X,
	O,
}

Game_State :: struct {
	board:       [3][3]Cell,
	move_count:  int,
	game_over:   bool,
	result_evt:  bp.Event,
}

// Win lines: rows, columns, diagonals
Win_Line :: [3][2]int
WIN_LINES :: [8]Win_Line{
	{{0,0},{0,1},{0,2}}, // row 0
	{{1,0},{1,1},{1,2}}, // row 1
	{{2,0},{2,1},{2,2}}, // row 2
	{{0,0},{1,0},{2,0}}, // col 0
	{{0,1},{1,1},{2,1}}, // col 1
	{{0,2},{1,2},{2,2}}, // col 2
	{{0,0},{1,1},{2,2}}, // diagonal
	{{0,2},{1,1},{2,0}}, // anti-diagonal
}

game_tracker_step :: proc(state: rawptr, last_event: Maybe(bp.Event)) -> bp.Bid {
	s := cast(^Game_State)state

	if s.game_over do return bp.BID_DONE

	// Update board from last event
	if e, ok := last_event.?; ok {
		// Parse move from event
		for r in 0 ..< 3 {
			for c in 0 ..< 3 {
				if bp.event_equals(e, x_moves[r][c]) {
					s.board[r][c] = .X
					s.move_count += 1
				} else if bp.event_equals(e, o_moves[r][c]) {
					s.board[r][c] = .O
					s.move_count += 1
				}
			}
		}

		// Check for win
		for line in WIN_LINES {
			a := s.board[line[0][0]][line[0][1]]
			b := s.board[line[1][0]][line[1][1]]
			c := s.board[line[2][0]][line[2][1]]
			if a != .Empty && a == b && b == c {
				s.game_over = true
				s.result_evt = a == .X ? X_WINS : O_WINS
				// Request result and block all moves
				return bp.Bid{
					request = bp.eset_one(s.result_evt),
					block   = bp.eset_pred(is_any_move),
				}
			}
		}

		// Check for draw
		if s.move_count >= 9 {
			s.game_over = true
			s.result_evt = DRAW
			return bp.Bid{
				request = bp.eset_one(DRAW),
				block   = bp.eset_pred(is_any_move),
			}
		}
	}

	// Keep watching
	return bp.Bid{wait_for = bp.eset_pred(is_any_move)}
}

print_event :: proc(e: bp.Event, ctx: rawptr) {
	fmt.println("Event:", e.type)
}

main :: proc() {
	program: bp.B_Program
	bp.program_init(&program)
	program.on_event = print_event

	// SquareTaken b-threads (9 total, priority 0)
	sq_states: [9]Square_State
	idx := 0
	for r in 0 ..< 3 {
		for c in 0 ..< 3 {
			sq_states[idx] = Square_State{r = r, c = c, taken = false}
			name_buf: [20]u8
			name := fmt.bprintf(name_buf[:], "Sq({},{})", r, c)
			bp.program_add(&program, name, 0, square_taken_step, &sq_states[idx])
			idx += 1
		}
	}

	// EnforceTurns (priority 0)
	turns_state := Turns_State{x_turn = true}
	bp.program_add(&program, "EnforceTurns", 0, enforce_turns_step, &turns_state)

	// GameTracker (priority 0)
	game_state: Game_State
	bp.program_add(&program, "GameTracker", 0, game_tracker_step, &game_state)

	// XStrategy (priority 1): center, corners, edges
	x_strat: X_Strategy_State
	x_strat.moves = {
		X_11,                     // center
		X_00, X_02, X_20, X_22,  // corners
		X_01, X_10, X_12, X_21,  // edges
	}
	bp.program_add(&program, "XStrategy", 1, x_strategy_step, &x_strat)

	// OStrategy (priority 1): center, corners, edges (different corner order)
	o_strat: O_Strategy_State
	o_strat.moves = {
		O_11,                     // center
		O_00, O_02, O_20, O_22,  // corners
		O_01, O_10, O_12, O_21,  // edges
	}
	bp.program_add(&program, "OStrategy", 1, o_strategy_step, &o_strat)

	fmt.println("--- Tic-Tac-Toe ---")
	fmt.println("X and O use simple strategies: prefer center, then corners, then edges.")
	fmt.println()

	bp.program_run(&program)

	// Print final board
	fmt.println()
	fmt.println("Final board:")
	for r in 0 ..< 3 {
		for c in 0 ..< 3 {
			switch game_state.board[r][c] {
			case .Empty: fmt.print(".")
			case .X:     fmt.print("X")
			case .O:     fmt.print("O")
			}
			if c < 2 do fmt.print(" ")
		}
		fmt.println()
	}
}
