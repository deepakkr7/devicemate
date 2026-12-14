# DeviceMate firmware (ESP32, Arduino + NimBLE)

## Layout

| Path | What |
|---|---|
| `lib/protocol` | JSON wire format (ArduinoJson) and the ack cache |
| `lib/rules` | Rule engine: up to 5 rules, hysteresis, 60 s cooldown |
| `lib/events` | RAM event log (50, paged 4 per read) |
| `lib/clock` | Epoch time from the phone's `time_sync` |
| `lib/output` | Fan state with on-device auto-off |
| `lib/core` | `DeviceCore`: commands, rule writes, events, status. Plus the alarm pattern |
| `src/` | Hardware only: BLE server (NimBLE), DHT22, NVS, pins |

Everything in `lib/` is plain C++ with unit tests that run on your PC.

## Build and flash

Requires [PlatformIO](https://platformio.org/) (CLI or the VS Code extension).

```sh
pio run -e esp32dev -t upload     # build and flash
pio device monitor                # serial log at 115200
pio test -e native                # unit tests on the PC (needs a host g++, e.g. MinGW-w64 on Windows)
```

**Windows:** if the project lives in a long path, builds can fail with "filename too long". Set a short build folder first:

```powershell
$env:PLATFORMIO_WORKSPACE_DIR = 'C:\pio-dm'
```

## Wiring

See [`../hardware/README.md`](../hardware/README.md). Pins are in `include/pins.h`.

## Testing with nRF Connect (no app needed)

1. Connect to "DeviceMate" and accept pairing.
2. Subscribe to `reading`: JSON arrives every 2 s.
3. Write `{"epoch":<now>}` to `time_sync`. `ts` becomes real time.
4. Subscribe to `command_ack`, then write `{"id":"a","op":"output","target":"fan","state":"on","duration_s":5}` to `command`. The LED turns on for 5 s, even if you disconnect.
5. Write `{"id":"r1","action":"add","rule":{"metric":"t","op":">","value":<room+1>}}` to `rules`, then warm the sensor in your hand: 3 beeps and an `events` notification.

UUIDs are in `include/gatt_uuids.h` (source: `../shared/gatt_uuids.json`).
