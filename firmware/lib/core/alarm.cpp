#include "alarm.h"

void Alarm::trigger(int64_t nowMs) {
  armed_ = true;
  startMs_ = nowMs;
}

bool Alarm::active(int64_t nowMs) const {
  return armed_ && nowMs >= startMs_ && nowMs - startMs_ < kBeeps * (kOnMs + kOffMs);
}

bool Alarm::buzzerOn(int64_t nowMs) const {
  return active(nowMs) && (nowMs - startMs_) % (kOnMs + kOffMs) < kOnMs;
}
