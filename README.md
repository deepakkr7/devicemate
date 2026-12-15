# DeviceMate

Talk to a real BLE device. Ask "what's the temperature?", say "turn on the fan for 10 seconds", or "alert me above 30 °C". A Gemini agent reads the sensor, sends commands and sets alert rules on an ESP32 through tool calling. **The rules run on the device itself**, so they keep working when the app is killed or the phone is out of range.

> Demo video: _coming soon_ · APK: see Releases

<!-- docs/demo.gif goes here -->

## Features

- **Chat or voice** with an LLM agent that calls 7 device tools (read sensor, fan on/off, list/create/delete rules, events, status).
- **Confirm before acting:** every device-changing tool shows a Confirm card first.
- **Rules enforced on the device:** the ESP32 checks every reading, beeps and logs events with hysteresis and a cooldown. Rules are stored in flash.
- **"1 alert while you were away":** on reconnect, the app syncs the device clock and reads the alerts it missed.
- **Honest state everywhere:** no guessed values. You see "Device disconnected", "Sensor read failed", "time unknown", and "Phone notifications paused — device still watching".
- **No API key in the APK:** Gemini goes through Firebase AI Logic with App Check.

## Architecture

```mermaid
flowchart LR
  subgraph Phone["Flutter app (Android)"]
    UI["Chat / Voice UI"] --> AB[AgentBloc] --> AL["Agent loop"]
    AL --> TR["Tool registry"]
    TR --> REPO[BleRepository]
    DS["Device screen"] --- DB[DeviceBloc] --> REPO
    RS["Rules screen"] --- RB[RulesBloc] --> REPO
    REPO --> Q["Command queue (1 in flight, ack + retry)"] --> T["BLE transport"]
    REPO --> ST[("Local store: events, chat")]
    MS["Foreground service + notifications"] --- REPO
  end
  AL -- "Firebase AI Logic + App Check" --> G["Gemini (free tier)"]
  T <-- "BLE GATT (JSON)" --> FW
  subgraph FW["ESP32 firmware"]
    CORE["DeviceCore"] --> RE["Rule engine (NVS)"]
    CORE --> EL["Event log"]
    CORE --> OUT["Fan auto-off"]
    S["DHT22 every 2 s"] --> CORE
    RE --> AL2["Buzzer + LED"]
  end
```

| GATT characteristic | Purpose |
|---|---|
| `reading` (read, notify) | `{"t":24.6,"h":61.2,"ts":…,"fan":false}` every 2 s |
| `command` → `command_ack` | Fan commands with an id; one ack per id |
| `rules` (read, write) | Up to 5 rules; writes are acknowledged |
| `events` (read, notify) | Live alerts; paged read of missed alerts |
| `time_sync` (write) | The phone sets the device clock on every connect |
| `status` (read) | Firmware, uptime, clock synced, rule count, unread events, boot id |

## Design decisions

See [docs/decisions.md](docs/decisions.md). In short:

1. **Rules run on the device**, because a phone-side rule can stop working silently (battery savers, BLE range).
2. **Confirm before acting.** Invalid or impossible actions are rejected before the card appears.
3. **Never claim more than is true:** every tool failure has a name, and the model may only state tool results.
4. **No API key in the app:** Firebase AI Logic and App Check.
5. **One command at a time** with acks and idempotent retries.

## Repo

```
app/        Flutter app (BLoC, flutter_blue_plus, firebase_ai, hive_ce)
firmware/   ESP32 PlatformIO project (Arduino, NimBLE, ArduinoJson)
hardware/   parts list and wiring
shared/     GATT UUIDs (single source of truth; a test checks both sides)
docs/       design spec, design decisions
```

## Setup

1. **Hardware:** an ESP32 DevKit, DHT22 and active buzzer (about ₹600). See [hardware/README.md](hardware/README.md).
2. **Firmware:** `cd firmware && pio run -e esp32dev -t upload`. See [firmware/README.md](firmware/README.md).
3. **Firebase (for the chat):**
   1. Create a Firebase project on the free **Spark** plan.
   2. In **AI Logic**, enable the **Gemini Developer API**.
   3. Add an Android app with package `dev.devicemate.devicemate` and put its `google-services.json` in `app/android/app/`. It is git-ignored: never commit it.
   4. In **App Check**, register the app with Play Integrity. For debug builds, add the debug token printed in logcat.
4. **App:** `cd app && flutter run` with an Android phone connected.

Without step 3 the app still works as a BLE monitor; the chat says the assistant is unavailable.

## Tests

```sh
cd app && flutter test              # protocol, command queue, repository, tools, agent loop, screens
cd firmware && pio test -e native   # rule engine, event log, protocol, device core
```

The agent loop is tested with a scripted fake model: confirm/decline, the 5-round cap, a disconnect before confirm, invalid arguments, and history trimming that never splits a function call from its result.

## Limitations

- Events are lost if the ESP32 loses power (rules are kept).
- One phone, one device. "Just works" pairing is demo-level security.
- Gemini free-tier rate limits.
- Android only.
- flutter_blue_plus is used under its non-profit/personal licence. Commercial use needs its commercial licence.

## Licence

MIT. Built by Deepak K R.
