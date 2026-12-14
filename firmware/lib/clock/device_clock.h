#pragma once
#include <stdint.h>

// The ESP32 has no RTC. The phone writes the epoch on every connect; we keep
// the offset from uptime and convert uptime timestamps on demand.
class DeviceClock {
 public:
  void sync(int64_t epochS, int64_t nowMs);
  bool synced() const;
  int64_t toEpoch(int64_t uptimeMs) const;  // -1 when not synced

 private:
  bool synced_ = false;
  int64_t epochAtSyncS_ = 0;
  int64_t uptimeAtSyncMs_ = 0;
};
