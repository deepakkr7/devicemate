#pragma once
#include <stdint.h>

// Local alarm: 3 beeps of 200 ms on / 200 ms off. The LED blinks in step.
class Alarm {
 public:
  static constexpr int kBeeps = 3;
  static constexpr int64_t kOnMs = 200;
  static constexpr int64_t kOffMs = 200;

  void trigger(int64_t nowMs);
  bool active(int64_t nowMs) const;
  bool buzzerOn(int64_t nowMs) const;

 private:
  bool armed_ = false;
  int64_t startMs_ = 0;
};
