package bp

// Event represents a named occurrence in the system.
Event :: struct {
	type: string,
	data: rawptr,
}

event_equals :: proc(a, b: Event) -> bool {
	return a.type == b.type
}

// Event_Predicate is a function that tests whether an event matches some criteria.
Event_Predicate :: proc(e: Event) -> bool

// Event_Set is a tagged union describing a set of events.
Event_Set :: union {
	Event_Set_None,
	Event_Set_One,
	Event_Set_List,
	Event_Set_Pred,
	Event_Set_All,
	Event_Set_Not, // EXTENSION: complement/negation of an event set (BPjs eventSets.not)
}

Event_Set_None :: struct {}
Event_Set_One :: struct {
	event: Event,
}
Event_Set_List :: struct {
	events: []Event,
}
Event_Set_Pred :: struct {
	test: Event_Predicate,
}
Event_Set_All :: struct {}

// EXTENSION: Event_Set_Not — complement/negation of an event set (BPjs eventSets.not)
Event_Set_Not :: struct {
	inner: ^Event_Set,
}

// event_set_contains returns true if the given event is a member of the set.
event_set_contains :: proc(set: Event_Set, e: Event) -> bool {
	switch s in set {
	case Event_Set_None:
		return false
	case Event_Set_One:
		return event_equals(s.event, e)
	case Event_Set_List:
		for item in s.events {
			if event_equals(item, e) do return true
		}
		return false
	case Event_Set_Pred:
		return s.test(e)
	case Event_Set_All:
		return true
	// EXTENSION: Event_Set_Not — complement/negation
	case Event_Set_Not:
		return !event_set_contains(s.inner^, e)
	}
	return false // nil union = empty set
}

// Constructors
eset_none :: proc() -> Event_Set {
	return Event_Set_None{}
}

eset_one :: proc(e: Event) -> Event_Set {
	return Event_Set_One{e}
}

eset_list :: proc(es: []Event) -> Event_Set {
	return Event_Set_List{es}
}

eset_pred :: proc(p: Event_Predicate) -> Event_Set {
	return Event_Set_Pred{p}
}

eset_all :: proc() -> Event_Set {
	return Event_Set_All{}
}

// EXTENSION: eset_not — complement/negation constructor (BPjs eventSets.not)
eset_not :: proc(inner: ^Event_Set) -> Event_Set {
	return Event_Set_Not{inner}
}
