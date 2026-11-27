
## Build

### Fetch Dependencies

```bash
python3 ./fetch_repos.py
```

### Tool Chains

[ESP-IDF v5.5.4](https://docs.espressif.com/projects/esp-idf/en/v5.5.4/esp32s3/index.html)

### Build

```bash
idf.py build
```

### Host-side tests

The motion coordinate helpers can be tested without ESP-IDF hardware:

```bash
cmake -S tests -B build-host-tests
cmake --build build-host-tests
ctest --test-dir build-host-tests --output-on-failure
```

### Flash

```bash
idf.py flash
```

### Playkind: the body tells the server

During a conversation the robot reports a stroke on its head (once the hand lets go) and a
shake to the Playkind gateway, as an MCP notification
`{"jsonrpc":"2.0","method":"notifications/playkind/body","params":{"event":"pet"}}` (or
`"shake"`), at most one of each every 4 s (`main/hal/hal_events.cpp`,
`hal_bridge::report_to_server`). In idle nothing is sent: the robot is not connected then. The
robot's own reaction (hearts, the shake animation) is unchanged.

### Full-duplex test build

One robot can run a variant that cancels the speaker's echo on the robot and keeps listening
while it speaks (Playkind gateway, GPT-Live): `./build_duplex.sh`. See [DUPLEX.md](./DUPLEX.md).
