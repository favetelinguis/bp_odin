# Build and run the hot/cold example
hot_cold:
    odin build examples/hot_cold -collection:bp=src -out:hot_cold
    ./hot_cold

# Build and run the traffic light example
traffic_light:
    odin build examples/traffic_light -collection:bp=src -out:traffic_light
    ./traffic_light

# Build and run the tic-tac-toe example
tic_tac_toe:
    odin build examples/tic_tac_toe -collection:bp=src -out:tic_tac_toe
    ./tic_tac_toe

# Build and run the dining philosophers example
dining_philosophers:
    odin build examples/dining_philosophers -collection:bp=src -out:dining_philosophers
    ./dining_philosophers

# Build and run all examples
all: hot_cold traffic_light tic_tac_toe dining_philosophers

# Clean built binaries
clean:
    rm -f hot_cold traffic_light tic_tac_toe dining_philosophers
