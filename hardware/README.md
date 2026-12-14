# Hardware

## Parts (about ₹550–800)

| Part | Notes | Approx. cost |
|---|---|---|
| ESP32 DevKit (ESP32-WROOM-32) | any common 30/38-pin board | ₹350–450 |
| DHT22 (AM2302) | temperature + humidity; module version has the pull-up built in | ₹150–220 |
| 10 kΩ resistor | pull-up for a bare DHT22 (skip if using a module) | ₹1 |
| Active buzzer (3.3–5 V) | beeps when driven HIGH | ₹15–30 |
| 5 V relay module (optional) | drives a real fan/light | ₹60–90 |
| Breadboard + jumper wires | | ₹80–120 |

A DS18B20 works instead of the DHT22 if you only want temperature (swap `firmware/src/sensor.cpp`).

## Pins

| Signal | ESP32 GPIO | Connects to |
|---|---|---|
| DHT22 data | 4 | DHT22 pin 2 (+ 10 kΩ to 3V3) |
| "Fan" | 2 | onboard LED (no wiring) |
| Buzzer | 25 | buzzer + (buzzer − to GND) |
| Relay (optional) | 26 | relay module IN (VCC to 5V/VIN, GND to GND) |
| Power | 3V3 / GND | DHT22 VCC / GND |

These match `firmware/include/pins.h`.

## Wiring diagram

`wiring.png`: TODO (draw from the pin table above, e.g. in Fritzing or by hand, before the release).
