# Design decisions

DeviceMate is small on purpose. These are the decisions that shape it, and what each one costs.

## 1. Alert rules run on the device, not the phone

The phone writes a rule (`temperature > 30 °C`) to the ESP32. From then on the **ESP32 checks every reading itself**. When a rule fires, it beeps 3 times, blinks the LED and logs an event. The phone shows events live when it is connected, and reads the log when it reconnects ("1 alert while you were away").

| Option | Why not |
|---|---|
| Phone enforces rules in a foreground service | Android battery savers (Xiaomi and others) kill background apps, and BLE stops working out of range. Either way the rule **silently stops working**, which is the one failure this project exists to avoid. |
| ESP32 → Wi-Fi → cloud → push | Works anywhere, but needs the paid Firebase Blaze plan and moves the project away from BLE. |

**Cost:** more firmware: rule storage in NVS, an event log, and time sync (the ESP32 has no real-time clock).

Rules use **hysteresis** (0.5 °C / 2 % RH) and a **60 s cooldown**, so a reading that hovers at the threshold doesn't flap.

## 2. Confirm before anything that changes the device

The agent may read the sensor, rules and events freely. `set_output`, `create_rule` and `delete_rule` always show a **Confirm card** first. If you decline, the model is told `{"ok":false,"reason":"user_declined"}`. Invalid arguments ("alert above 200 °C") and a disconnected device are rejected **before** the card appears, so the user is never asked to approve something that cannot happen.

## 3. Never claim more than is true

- Every tool returns structured JSON with an explicit `ok`. Failures are named (`device_disconnected`, `sensor_read_failed`, `device_timeout`, `max_rules`), never papered over.
- The system prompt forbids stating any value a tool did not return.
- When the link drops, the UI clears the last reading instead of showing a stale number. The Rules screen says "Phone notifications paused — device still watching".
- Events from before the device's clock was synced show "time unknown" rather than a made-up time.

## 4. No API key in the app

Gemini is called through **Firebase AI Logic** (Gemini Developer API, Spark plan), protected by **App Check** (Play Integrity in release, the debug provider in development). The APK contains no key, and `google-services.json` is git-ignored. Without it the app still works as a BLE monitor, and the chat says the assistant is unavailable.

Gemini 3 models attach "thought signatures" to function calls. The app keeps the model's raw reply and sends it back unchanged, instead of rebuilding it.

## 5. One command at a time, with acknowledgements

Commands and rule changes carry an `id`. The app sends one at a time and waits for the matching `command_ack` (3 s timeout, 1 retry with the **same id**). The firmware never executes an id twice. It re-sends the stored ack, so a retry after a lost ack is safe.

## Protocol details settled during the build

These fill gaps in the original spec without changing its intent.

1. Notifications carry one item (≤ 244 bytes). Reads of `rules` and `events` may be up to 512 bytes (Android does long reads).
2. Five events with the spec's field names come to 594 bytes, so **events are paged 4 at a time**.
3. Each read of `events` returns the next page of unread events, oldest first, and marks them read. Events delivered live are marked read.
4. An event is logged when a rule fires (`ended:false`) and updated when it clears (`ended:true`). Both changes are notified, and the app upserts them.
5. `seq` restarts after a reboot, so the firmware reports a random `boot` id in `status`. The app keys events by `boot:seq`.
6. The event log is in RAM. Timestamps are stored as uptime and converted to epoch time when sent, or `-1` if the clock isn't synced.
7. Rule writes are acknowledged on `command_ack` (with `rule_id` on add) and go through the same queue as commands.
8. `reading` includes `"fan"`, so the UI shows the real state after an automatic turn-off.
9. A failed sensor read is sent as `{"t":null,"h":null,...,"err":"sensor_read_failed"}`, and rules skip it.
10. Rule ids increment and are not reused. Deleting, disabling or replacing a firing rule closes its event.

## Known limitations

- **Events are lost on power loss** (the log is in RAM). Rules survive (NVS).
- **One phone, one device.** "Just works" BLE bonding is demo-level security: anyone in range during pairing can bond.
- **Gemini free tier** has rate limits: fine for a demo, not for heavy use.
- **Android only.**
- flutter_blue_plus is used under its non-profit/personal licence. Commercial use needs a commercial licence from its authors.
