// DeviceMate firmware: hardware I/O around DeviceCore (lib/core).
#include <Arduino.h>
#include <DHT.h>
#include <Preferences.h>
#include <esp_random.h>
#include <esp_timer.h>

#include "alarm.h"
#include "ble_server.h"
#include "device_core.h"
#include "pins.h"

namespace {

constexpr uint32_t kReadingPeriodMs = 2000;

int64_t nowMs() { return esp_timer_get_time() / 1000; }

DHT dht(PIN_DHT, DHT22);
Preferences prefs;
BleServer ble;
Alarm alarmPattern;
SemaphoreHandle_t coreLock;  // DeviceCore is used from loop() and NimBLE's read callbacks

struct Lock {
  Lock() { xSemaphoreTake(coreLock, portMAX_DELAY); }
  ~Lock() { xSemaphoreGive(coreLock); }
};

class Sink : public CoreSink {
 public:
  void notifyAck(const char* json) override { ble.notifyAck(json); }
  void notifyEvent(const char* json) override { ble.notifyEvent(json); }
  void saveRules(const Rule* rules, size_t n, uint8_t nextId) override {
    prefs.putBytes("rules", rules, n * sizeof(Rule));
    prefs.putUChar("next_id", nextId);
  }
  void alarm() override { alarmPattern.trigger(nowMs()); }
  bool connected() override { return ble.connected(); }
} sink;

DeviceCore* core = nullptr;

class Callbacks : public BleCallbacks {
 public:
  void onCommand(const char* j, size_t n) override { Lock l; core->onCommand(j, n, nowMs()); }
  void onRulesWrite(const char* j, size_t n) override { Lock l; core->onRulesWrite(j, n, nowMs()); }
  void onTimeSync(const char* j, size_t n) override { Lock l; core->onTimeSync(j, n, nowMs()); }
  size_t onReadReading(char* o, size_t c) override { Lock l; return core->readReading(o, c, nowMs()); }
  size_t onReadRules(char* o, size_t c) override { Lock l; return core->readRules(o, c); }
  size_t onReadEvents(char* o, size_t c) override { Lock l; return core->readEvents(o, c); }
  size_t onReadStatus(char* o, size_t c) override { Lock l; return core->readStatus(o, c, nowMs()); }
} callbacks;

void loadRules() {
  Rule rules[RuleEngine::kMaxRules];
  size_t bytes = prefs.getBytesLength("rules");
  size_t n = 0;
  if (bytes > 0 && bytes % sizeof(Rule) == 0 && bytes <= sizeof rules) {
    prefs.getBytes("rules", rules, bytes);
    n = bytes / sizeof(Rule);
  }
  core->begin(rules, n, prefs.getUChar("next_id", 1));
  Serial.printf("Loaded %u rule(s) from NVS\n", (unsigned)n);
}

Reading readSensor() {
  float t = dht.readTemperature();
  float h = dht.readHumidity();
  if (isnan(t) || isnan(h)) return Reading{0, 0, false};
  return Reading{t, h, true};
}

void drivePins(int64_t now) {
  bool fan = core->fanOn();
  bool alarming = alarmPattern.active(now);
  bool beep = alarmPattern.buzzerOn(now);
  digitalWrite(PIN_LED, alarming ? beep : fan);
  digitalWrite(PIN_RELAY, fan);
  digitalWrite(PIN_BUZZER, beep);
}

}  // namespace

void setup() {
  Serial.begin(115200);
  pinMode(PIN_LED, OUTPUT);
  pinMode(PIN_RELAY, OUTPUT);
  pinMode(PIN_BUZZER, OUTPUT);
  dht.begin();
  prefs.begin("dm", false);
  coreLock = xSemaphoreCreateMutex();

  uint32_t boot = esp_random();
  core = new DeviceCore(sink, boot);
  loadRules();
  ble.begin(callbacks);
  Serial.printf("DeviceMate fw %s boot=%u\n", FW_VERSION, (unsigned)boot);
}

void loop() {
  static int64_t lastReadMs = -(int64_t)kReadingPeriodMs;
  int64_t now = nowMs();

  ble.drainWrites();

  if (now - lastReadMs >= kReadingPeriodMs) {
    lastReadMs = now;
    Reading r = readSensor();
    char json[128];
    {
      Lock l;
      core->onReading(r, now);
      core->readReading(json, sizeof json, now);
    }
    ble.notifyReading(json);
  }

  {
    Lock l;
    core->tick(now);
  }
  drivePins(now);
  delay(20);
}
