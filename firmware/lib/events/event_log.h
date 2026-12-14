#pragma once
#include <stddef.h>
#include <stdint.h>
#include "device_clock.h"
#include "model.h"

// RAM ring buffer of alert events. Lost on power loss (documented limitation).
class EventLog {
 public:
  static constexpr size_t kCapacity = 50;
  static constexpr size_t kPageSize = 4;  // 5 spec-named events exceed 512 B

  uint16_t open(uint8_t ruleId, char metric, char op, float value, int64_t nowMs);  // returns seq
  void updatePeak(uint8_t ruleId, float value);  // max for '>', min for '<'; open event only
  bool close(uint8_t ruleId, int64_t nowMs, uint16_t* seqOut);  // ended, unread again
  size_t takeUnreadPage(Event* out, bool* more);  // oldest first, <= kPageSize, marks read
  void markRead(uint16_t seq);
  const Event* find(uint16_t seq) const;
  uint16_t unreadCount() const;

 private:
  Event* findOpen(uint8_t ruleId);
  Event* findMut(uint16_t seq);
  Event ring_[kCapacity] = {};
  size_t count_ = 0;   // valid entries
  size_t head_ = 0;    // index of the oldest entry
  uint16_t nextSeq_ = 1;
};

// Takes the next unread page and encodes it as {"events":[...],"more":bool}.
size_t encodeLogPage(EventLog& log, const DeviceClock& clock, char* out, size_t cap);
// Encodes one event (for a live notification). 0 if seq is not in the log.
size_t encodeLogEvent(const EventLog& log, uint16_t seq, const DeviceClock& clock, char* out, size_t cap);
