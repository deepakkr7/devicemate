#include "device_clock.h"

void DeviceClock::sync(int64_t epochS, int64_t nowMs) {
  epochAtSyncS_ = epochS;
  uptimeAtSyncMs_ = nowMs;
  synced_ = true;
}

bool DeviceClock::synced() const { return synced_; }

int64_t DeviceClock::toEpoch(int64_t uptimeMs) const {
  if (!synced_) return -1;
  int64_t deltaMs = uptimeMs - uptimeAtSyncMs_;
  int64_t deltaS = deltaMs / 1000;
  if (deltaMs % 1000 < 0) deltaS -= 1;  // floor for times before the sync
  return epochAtSyncS_ + deltaS;
}
