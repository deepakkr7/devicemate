#pragma once
#include <stdint.h>

// Fan state with on-device auto-revert, so "fan for 10 s" turns off even if
// the phone disconnects.
class OutputController {
 public:
  void apply(bool on, uint32_t durationS, int64_t nowMs);  // cancels any pending revert
  bool tick(int64_t nowMs);  // true only on the tick that auto-reverts on -> off
  bool isOn() const;

 private:
  bool on_ = false;
  bool revertPending_ = false;
  int64_t revertAtMs_ = 0;
};
