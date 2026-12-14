#include "output_controller.h"

void OutputController::apply(bool on, uint32_t durationS, int64_t nowMs) {
  on_ = on;
  revertPending_ = on && durationS > 0;
  revertAtMs_ = nowMs + (int64_t)durationS * 1000;
}

bool OutputController::tick(int64_t nowMs) {
  if (!revertPending_ || nowMs < revertAtMs_) return false;
  revertPending_ = false;
  on_ = false;
  return true;
}

bool OutputController::isOn() const { return on_; }
