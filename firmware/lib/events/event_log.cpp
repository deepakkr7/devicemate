#include "event_log.h"

#include "protocol.h"

uint16_t EventLog::open(uint8_t ruleId, char metric, char op, float value, int64_t nowMs) {
  size_t idx;
  if (count_ < kCapacity) {
    idx = (head_ + count_) % kCapacity;
    count_++;
  } else {  // full: overwrite the oldest
    idx = head_;
    head_ = (head_ + 1) % kCapacity;
  }
  uint16_t seq = nextSeq_;
  nextSeq_ = nextSeq_ == UINT16_MAX ? 1 : nextSeq_ + 1;
  ring_[idx] = Event{seq, ruleId, metric, op, value, nowMs, 0, false, true};
  return seq;
}

void EventLog::updatePeak(uint8_t ruleId, float value) {
  Event* e = findOpen(ruleId);
  if (!e) return;
  if (e->op == '>' ? value > e->peak : value < e->peak) e->peak = value;
}

bool EventLog::close(uint8_t ruleId, int64_t nowMs, uint16_t* seqOut) {
  Event* e = findOpen(ruleId);
  if (!e) return false;
  e->ended = true;
  e->endMs = nowMs;
  e->unread = true;
  *seqOut = e->seq;
  return true;
}

size_t EventLog::takeUnreadPage(Event* out, bool* more) {
  size_t n = 0;
  *more = false;
  for (size_t i = 0; i < count_; i++) {
    Event& e = ring_[(head_ + i) % kCapacity];
    if (!e.unread) continue;
    if (n == kPageSize) {
      *more = true;
      break;
    }
    e.unread = false;
    out[n++] = e;
  }
  return n;
}

void EventLog::markRead(uint16_t seq) {
  Event* e = findMut(seq);
  if (e) e->unread = false;
}

const Event* EventLog::find(uint16_t seq) const {
  for (size_t i = 0; i < count_; i++) {
    const Event& e = ring_[(head_ + i) % kCapacity];
    if (e.seq == seq) return &e;
  }
  return nullptr;
}

uint16_t EventLog::unreadCount() const {
  uint16_t n = 0;
  for (size_t i = 0; i < count_; i++)
    if (ring_[(head_ + i) % kCapacity].unread) n++;
  return n;
}

Event* EventLog::findOpen(uint8_t ruleId) {
  for (size_t i = count_; i > 0; i--) {  // newest first
    Event& e = ring_[(head_ + i - 1) % kCapacity];
    if (e.ruleId == ruleId && !e.ended) return &e;
  }
  return nullptr;
}

Event* EventLog::findMut(uint16_t seq) { return const_cast<Event*>(find(seq)); }

size_t encodeLogPage(EventLog& log, const DeviceClock& clock, char* out, size_t cap) {
  Event page[EventLog::kPageSize];
  int64_t ts0[EventLog::kPageSize], ts1[EventLog::kPageSize];
  bool more = false;
  size_t n = log.takeUnreadPage(page, &more);
  for (size_t i = 0; i < n; i++) {
    ts0[i] = clock.toEpoch(page[i].startMs);
    ts1[i] = clock.toEpoch(page[i].endMs);
  }
  return encodeEventsPage(page, ts0, ts1, n, more, out, cap);
}

size_t encodeLogEvent(const EventLog& log, uint16_t seq, const DeviceClock& clock, char* out, size_t cap) {
  const Event* e = log.find(seq);
  if (!e) return 0;
  return encodeEvent(*e, clock.toEpoch(e->startMs), clock.toEpoch(e->endMs), out, cap);
}
