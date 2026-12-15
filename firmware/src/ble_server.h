#pragma once
#include <stddef.h>
#include <stdint.h>

// What the BLE layer asks of the application. Reads are answered inside
// NimBLE's task (the app must lock shared state); writes are queued and
// handed over from loop() via BleServer::drainWrites().
class BleCallbacks {
 public:
  virtual ~BleCallbacks() = default;
  virtual void onCommand(const char* json, size_t len) = 0;
  virtual void onRulesWrite(const char* json, size_t len) = 0;
  virtual void onTimeSync(const char* json, size_t len) = 0;
  virtual size_t onReadReading(char* out, size_t cap) = 0;
  virtual size_t onReadRules(char* out, size_t cap) = 0;
  virtual size_t onReadEvents(char* out, size_t cap) = 0;
  virtual size_t onReadStatus(char* out, size_t cap) = 0;
};

class BleServer {
 public:
  void begin(BleCallbacks& cb);
  bool connected() const;
  void drainWrites();  // call from loop(): delivers queued writes to the callbacks
  void notifyReading(const char* json);
  void notifyAck(const char* json);
  void notifyEvent(const char* json);
};
