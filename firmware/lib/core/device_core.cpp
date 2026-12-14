#include "device_core.h"

#include <string.h>

DeviceCore::DeviceCore(CoreSink& sink, uint32_t boot) : sink_(sink), boot_(boot) {}

void DeviceCore::begin(const Rule* rules, size_t n, uint8_t nextId) { rules_.load(rules, n, nextId); }

void DeviceCore::ack(const char* id, const char* err, int ruleId) {
  char buf[128];
  if (encodeAck(id, err, ruleId, buf, sizeof buf) == 0) return;
  acks_.put(id, buf);
  sink_.notifyAck(buf);
}

void DeviceCore::onCommand(const char* json, size_t len, int64_t nowMs) {
  CommandParse p = parseCommand(json, len);
  if (p.cmd.id[0] == '\0') return;  // bad_json / missing_id: nothing to ack
  if (const char* cached = acks_.find(p.cmd.id)) {
    sink_.notifyAck(cached);
    return;
  }
  if (p.err) return ack(p.cmd.id, p.err, -1);
  out_.apply(p.cmd.on, p.cmd.durationS, nowMs);
  ack(p.cmd.id, nullptr, -1);
}

void DeviceCore::onRulesWrite(const char* json, size_t len, int64_t nowMs) {
  RulesOpParse p = parseRulesOp(json, len);
  if (p.op.id[0] == '\0') return;
  if (const char* cached = acks_.find(p.op.id)) {
    sink_.notifyAck(cached);
    return;
  }
  if (p.err) return ack(p.op.id, p.err, -1);

  const char* err = nullptr;
  int newId = -1;
  switch (p.op.action) {
    case RulesAction::Add: {
      uint8_t id = 0;
      err = rules_.add(p.op.rule, &id);
      if (!err) newId = id;
      break;
    }
    case RulesAction::Replace:
      if (rules_.isActive(p.op.rule.id)) closeEvent(p.op.rule.id, nowMs);
      err = rules_.replace(p.op.rule);
      break;
    case RulesAction::Delete:
      if (rules_.isActive(p.op.ruleId)) closeEvent(p.op.ruleId, nowMs);
      err = rules_.remove(p.op.ruleId);
      break;
  }
  if (!err) persist();
  ack(p.op.id, err, newId);
}

void DeviceCore::onTimeSync(const char* json, size_t len, int64_t nowMs) {
  int64_t epoch = 0;
  if (parseTimeSync(json, len, &epoch)) clock_.sync(epoch, nowMs);
}

void DeviceCore::onReading(const Reading& r, int64_t nowMs) {
  last_ = r;
  lastMs_ = nowMs;
  RuleTransition tr[RuleEngine::kMaxRules];
  size_t n = rules_.evaluate(r, nowMs, tr);
  for (size_t i = 0; i < n; i++) {
    switch (tr[i].kind) {
      case RuleTransition::Fired:
        sink_.alarm();
        sendEvent(log_.open(tr[i].ruleId, tr[i].metric, tr[i].op, tr[i].value, nowMs));
        break;
      case RuleTransition::Active:
        log_.updatePeak(tr[i].ruleId, tr[i].value);
        break;
      case RuleTransition::Cleared:
        closeEvent(tr[i].ruleId, nowMs);
        break;
    }
  }
}

void DeviceCore::tick(int64_t nowMs) { out_.tick(nowMs); }

bool DeviceCore::fanOn() const { return out_.isOn(); }

void DeviceCore::persist() {
  Rule list[RuleEngine::kMaxRules];
  size_t n = rules_.list(list);
  sink_.saveRules(list, n, rules_.nextId());
}

void DeviceCore::closeEvent(uint8_t ruleId, int64_t nowMs) {
  uint16_t seq = 0;
  if (log_.close(ruleId, nowMs, &seq)) sendEvent(seq);
}

void DeviceCore::sendEvent(uint16_t seq) {
  if (!sink_.connected()) return;  // stays unread for the next reconnect
  char buf[256];
  if (encodeLogEvent(log_, seq, clock_, buf, sizeof buf) == 0) return;
  sink_.notifyEvent(buf);
  log_.markRead(seq);
}

size_t DeviceCore::readReading(char* out, size_t cap, int64_t) const {
  return encodeReading(last_, clock_.toEpoch(lastMs_), out_.isOn(), out, cap);
}

size_t DeviceCore::readRules(char* out, size_t cap) const {
  Rule list[RuleEngine::kMaxRules];
  size_t n = rules_.list(list);
  return encodeRules(list, n, out, cap);
}

size_t DeviceCore::readEvents(char* out, size_t cap) { return encodeLogPage(log_, clock_, out, cap); }

size_t DeviceCore::readStatus(char* out, size_t cap, int64_t nowMs) const {
  Rule list[RuleEngine::kMaxRules];
  Status s{FW_VERSION, (uint32_t)(nowMs / 1000), clock_.synced(), (uint8_t)rules_.list(list),
           log_.unreadCount(), boot_};
  return encodeStatus(s, out, cap);
}
