# DeviceMate — Design

**Date:** 2026-12-14
**Owner:** Deepak K R
**Status:** Draft, awaiting approval

## 1. Intent and why

DeviceMate is a Flutter (Android) app where you talk, by chat or voice, to a real BLE device. An AI agent reads the device's sensors, sends it commands, and sets up alert rules.

It is a **portfolio project** for Deepak's resume and GitHub. It shows, in one finished and documented app, the combination few Flutter developers can show: **LLM agents with tool calling + BLE + real hardware**. It is entirely Deepak's own work.

**Success looks like:**
- A 60–90 second demo video:
  1. Connect to the ESP32.
  2. Ask "what's the temperature?"
  3. Say "turn on the fan for 10 seconds", confirm, and the LED/relay turns on.
  4. Say "alert me above 30°C".
  5. Kill the app and warm the sensor; the device buzzes.
  6. Reopen the app; it shows "1 alert while you were away".
- A GitHub repo with a clear README (architecture diagram, design decisions, demo GIF, APK release).
- A resume line Deepak can defend in an interview.

## 2. Goals
- Natural-language control and monitoring of one BLE device through LLM tool calling.
- Alert rules that are **enforced on the device**, so they keep working when the app is killed or the phone is out of range.
- Honest system state everywhere: the UI and the agent never claim more than is true. Examples: "Phone notifications paused, device still watching", and "Device disconnected" rather than a guessed value.
- A confirmation step before any action that changes the device.
- Free to run: Gemini Developer API free tier on the Firebase Spark plan. No API key inside the app.
- Buildable in about 7 days alongside a job search.

## 3. Non-goals (v1)
- iOS. Android only.
- Multiple devices at once. One device, one phone.
- Cloud sync, accounts, or remote access over Wi-Fi.
- Offline on-device LLM (Gemma). Planned for v2.
- A generic device platform or plugin system.

## 4. Anti-goals (a failure even if it "works")
- **A rule that silently stops working.** This is the reason for the device-side design.
- The agent sending a device command without the user confirming it.
- The agent inventing sensor values when the device is disconnected or a read fails.
- An API key or secret shipped in the APK or committed to the repo.
- An unfinished project. A polished small v1 beats a half-built big one.

## 5. Constraints
- Android background limits: OEM battery savers (Xiaomi and others) kill background apps, and BLE only works within range.
- The ESP32 has no real-time clock. Time must come from the phone.
- Gemini free-tier rate limits. Fine for a demo, not for heavy use.
- Hardware budget about ₹500–800.
- Time: about 7 working sessions.

## 6. Approaches considered (for alert rules)

| # | Approach | Trade-off | Decision |
|---|---|---|---|
| 1 | **Device enforces rules.** The phone writes the rule to the ESP32. The ESP32 checks every reading, signals locally (LED/buzzer), and logs events. The phone shows them live when connected, or reads the log after reconnecting. | Rules never silently stop. Mirrors real cold-chain loggers. Costs extra firmware work (rule storage, event log, time sync). | **Chosen** |
| 2 | Phone enforces rules, kept alive by an Android foreground service. | No firmware work, but OEM battery savers and leaving BLE range still stop it silently. | Used only as a light layer for live phone notifications |
| 3 | ESP32 → Wi-Fi → cloud function → push notification. | Works anywhere, but needs the paid Firebase Blaze plan and moves the focus away from BLE. | Rejected |

**Picked:** 1, with a light version of 2. Chosen by Deepak, 2026-12-14.

## 7. System overview

```
┌────────────── Flutter app (Android) ──────────────┐
│  Chat/Voice UI ──► AgentBloc ──► Agent loop       │
│                               │  (Gemini, tools)  │
│                               ▼                   │
│                         Tool registry             │
│                               │                   │
│  Device screen ◄── DeviceBloc ◄── BleRepository ──┼──BLE──► ESP32
│  Rules screen  ◄── RulesBloc  ◄──┘                │        sensor, LED/relay,
│  Foreground service (live notifications)          │        buzzer, rules, event log
└───────────────────────────────────────────────────┘
        │
        └── Firebase AI Logic → Gemini Developer API (free tier, Spark plan)
```

## 8. Hardware

- **Board:** ESP32 DevKit (any common ESP32-WROOM-32 board).
- **Sensor:** DHT22 (temperature and humidity). *Builder's call:* a DS18B20 is fine if temperature-only is preferred.
- **Actuator for the demo:** the onboard LED as the "fan/light". An optional 5V relay module or a small DC fan via a transistor.
- **Local alarm:** an active buzzer, plus the LED blinking pattern.
- **Wiring diagram** goes in the repo (`hardware/`).

## 9. BLE interface (GATT)

One custom service. UUIDs are generated once and kept in a shared constants file (firmware and app).

| Characteristic | Props | Format | Purpose |
|---|---|---|---|
| `reading` | Read, Notify | JSON `{"t":24.6,"h":61.2,"ts":<epoch or -1>}` | Latest sensor reading. Notifies every 2s while connected. |
| `command` | Write | JSON `{"id":"<uuid>","op":"output","target":"fan","state":"on","duration_s":10}` | Actuator commands. |
| `command_ack` | Notify | JSON `{"id":"<uuid>","ok":true,"err":null}` | One acknowledgement per command ID. |
| `rules` | Read, Write | JSON list. Write = add/replace/delete op. Read = current rules. | Rule storage. Max **5 rules**. |
| `events` | Read, Notify | JSON page `{"events":[...],"more":bool}` | Event log. Live notify on a new event; paged read after reconnect. |
| `time_sync` | Write | `{"epoch": <unix seconds>}` | The phone sets device time on every connect. |
| `status` | Read | `{"fw":"1.0.0","uptime_s":...,"time_synced":true,"rules":2,"unread_events":1}` | Device health. |

**Command handling (prevents overlap):** the app sends **one command at a time**. It waits for the `command_ack` with the matching ID (timeout 3s, then 1 retry) before sending the next. The firmware ignores a duplicate ID.

**Payload size:** request an MTU of 247 on connect. Keep each JSON under about 200 bytes. Events are paged 5 at a time.

## 10. Firmware (ESP32, Arduino + NimBLE-Arduino)

- Sensor read every 2s.
- **Rules:** `{id, metric: "t"|"h", op: ">"|"<", value, enabled}`. Stored in **NVS**, so they survive power loss.
- **Rule evaluation** on every reading, with **hysteresis** (default 0.5°C/2% RH) and a **60s cooldown** per rule, so the alert doesn't flap.
- **When a rule fires:**
  - Buzzer beeps 3 times and the LED blinks.
  - An event is appended: `{seq, rule_id, metric, value_peak, ts_start, ts_end}`.
  - A notification goes out if the phone is connected.
- **Event log:** a ring buffer of 50 events in RAM, with `unread` tracking. *Builder's call:* events are lost on power loss in v1; the README says so honestly.
- **Time:** before the first sync, `ts` is stored as `-1` with uptime milliseconds. On `time_sync`, the firmware converts any unsynced events using the offset. Events from before a reboot that were never synced keep `ts=-1`, and the app shows them as "time unknown".
- **Commands with `duration_s`** auto-revert on the device, so a "fan for 10s" still turns off even if the phone disconnects.
- **Pairing:** BLE "just works" bonding, one phone. *Builder's call:* document that this is a demo-level security choice.

## 11. App

**Stack:** Flutter (Android), **BLoC**, `flutter_blue_plus`, `firebase_ai` (Gemini Developer API provider), `flutter_local_notifications`, a foreground service package (e.g. `flutter_foreground_task`), `speech_to_text`, and a local store for chat history and settings (e.g. Hive or Drift; builder's call).

### Screens

**1. Device:** scan → connect → live card.
```
┌ DeviceMate ─────────────── ● Connected ┐
│  🌡 24.6 °C      💧 61 %               │
│  Fan  [ OFF ]                          │
│  Rules: 2 active · enforced on device ✓│
│  ⚠ 1 alert while you were away  >      │
└────────────────────────────────────────┘
```

**2. Chat:** a message list, a mic button, and a tool chip per call ("🔧 read_sensor"). A **confirm card** appears for any device-changing tool:
```
┌ Turn ON fan for 10 seconds? ───────┐
│        [ Cancel ]   [ Confirm ]    │
└────────────────────────────────────┘
```

**3. Rules & events:** a list of rules (enabled toggle, delete) and an event history with times. It shows "Phone notifications paused — device still watching" when disconnected.

### Agent loop
1. Send the user message, recent history (last ~10 turns), the system prompt, and the tool declarations to Gemini.
2. If the model returns function calls, run each through the **tool registry**:
   - **Read-only tools** run immediately.
   - **Device-changing tools** (`set_output`, `create_rule`, `delete_rule`) pause and show a confirm card. A declined confirm returns `{"ok":false,"reason":"user_declined"}` to the model.
3. Return the results to the model. Loop until it gives a text answer. **Max 5 tool rounds** per user message, then stop with an apology.
4. Every tool returns structured JSON. Errors are explicit, e.g. `{"ok":false,"reason":"device_disconnected"}`.

### Tools (v1)

| Tool | Args | Changes device? |
|---|---|---|
| `get_device_status` | — | No |
| `read_sensor` | `metric?: "t"\|"h"` | No |
| `set_output` | `target:"fan"`, `state:"on"\|"off"`, `duration_s?: int (1–3600)` | **Yes → confirm** |
| `list_rules` | — | No |
| `create_rule` | `metric`, `op`, `value` | **Yes → confirm** |
| `delete_rule` | `rule_id` | **Yes → confirm** |
| `get_events` | `since?: ISO time`, `limit?: int` | No |

### System prompt (key rules)
- Only state values returned by tools. Never guess readings.
- If the device is disconnected, say so and suggest reconnecting.
- When creating a rule, tell the user it is **enforced on the device**, and that phone notifications only arrive while the app is connected.
- Keep answers short.

### Notifications
- A foreground service runs while connected: a persistent "DeviceMate is monitoring" notification. Alert notifications fire from `events` notifications.
- On app start or reconnect: sync time, read unread events, and show "N alerts while you were away".
- Ask the user to exclude the app from battery optimisation, with a short explanation. Not required for rules to work.

### Security and cost
- Firebase project on the **Spark** plan, **Gemini Developer API** provider, a **stable Flash model** (not preview).
- **App Check** with Play Integrity, plus the debug provider for development.
- No secrets in the repo. `google-services.json` follows the standard Firebase handling; the README explains how to use your own project.

## 12. Testing
- **Unit:** tool argument validation, the agent loop (mocked LLM returning scripted function calls), the confirm/decline path, the 5-round cap, the command-ack timeout and retry, and event-time conversion.
- **Widget:** the confirm card, the disconnected states, and the "while you were away" banner.
- **Firmware:** rule evaluation with hysteresis and cooldown as plain C++ functions tested on desktop. *Builder's call:* if desktop tests slow things down, test manually with the serial monitor.
- **Manual demo script** (this exact flow must pass before release):
  1. Connect and read the sensor.
  2. Command the fan with confirm.
  3. Create a rule.
  4. Kill the app, trigger the rule, and check the device buzzes.
  5. Reopen and check the event shows.
  6. Disconnect and check the agent says "device disconnected".

## 13. Repo and deliverables

```
devicemate/
  app/            Flutter app
  firmware/       ESP32 Arduino/PlatformIO project
  hardware/       wiring diagram, parts list
  docs/           this spec, architecture diagram, decisions
  README.md       demo GIF, features, architecture, design decisions, setup, limitations
```
- A GitHub Release with the APK and firmware build instructions.
- A **"Design decisions"** section in the README: why rules run on the device, why confirm before acting, why no API key in the app, and the known limitations (events lost on power loss, single phone).

## 14. Rough 7-day plan *(detailed plan comes next)*

| Day | Work |
|---|---|
| 1 | Firmware: sensor, BLE service, `reading` notify, `command` + ack, `time_sync` |
| 2 | Firmware: rules in NVS, evaluation with hysteresis, buzzer, event log |
| 3 | App: BLE repository, device screen, live readings, commands with ack |
| 4 | App: agent loop with Gemini function calling, tool registry, chat UI, confirm cards |
| 5 | App: rules/events screen, foreground service, notifications, reconnect + "while you were away" |
| 6 | Voice input, tests, honest-state polish |
| 7 | README, diagram, demo video/GIF, APK release |

## 15. Left to the builder
- Exact package versions, and the local store (Hive vs Drift).
- DHT22 vs DS18B20.
- UI styling, as long as it matches the sketches' content.
- Prompt wording beyond the rules in §11.
