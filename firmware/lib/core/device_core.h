#pragma once
#include <stddef.h>
#include <stdint.h>
#include "device_clock.h"
#include "event_log.h"
#include "model.h"
#include "output_controller.h"
#include "protocol.h"
#include "rule_engine.h"

#define FW_VERSION "1.0.0"

// Everything the core needs from the outside world (BLE, NVS, buzzer).
class CoreSink {
 public:
  virtual ~CoreSink() = default;
  virtual void notifyAck(const char* json) = 0;
  virtual void notifyEvent(const char* json) = 0;
  virtual void saveRules(const Rule* rules, size_t n, uint8_t nextId) = 0;
  virtual void alarm() = 0;
  virtual bool connected() = 0;
};

// The device's behaviour, free of hardware: commands, rules, events, time.
// main.cpp feeds it BLE writes, sensor readings and the clock, and drives
// the pins from fanOn() and the Alarm.
class DeviceCore {
 public:
  DeviceCore(CoreSink& sink, uint32_t boot);
  void begin(const Rule* rules, size_t n, uint8_t nextId);

  void onCommand(const char* json, size_t len, int64_t nowMs);
  void onRulesWrite(const char* json, size_t len, int64_t nowMs);
  void onTimeSync(const char* json, size_t len, int64_t nowMs);
  void onReading(const Reading& r, int64_t nowMs);
  void tick(int64_t nowMs);
  bool fanOn() const;

  size_t readReading(char* out, size_t cap, int64_t nowMs) const;
  size_t readRules(char* out, size_t cap) const;
  size_t readEvents(char* out, size_t cap);  // takes the next unread page
  size_t readStatus(char* out, size_t cap, int64_t nowMs) const;

 private:
  void ack(const char* id, const char* err, int ruleId);
  void persist();
  void closeEvent(uint8_t ruleId, int64_t nowMs);
  void sendEvent(uint16_t seq);

  CoreSink& sink_;
  uint32_t boot_;
  RuleEngine rules_;
  EventLog log_;
  DeviceClock clock_;
  OutputController out_;
  AckCache acks_;
  Reading last_{0, 0, false};
  int64_t lastMs_ = 0;
};
