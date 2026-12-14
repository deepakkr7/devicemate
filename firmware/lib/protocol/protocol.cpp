#include "protocol.h"

#include <ArduinoJson.h>
#include <math.h>
#include <string.h>

namespace {

double round1(float v) { return round((double)v * 10.0) / 10.0; }

bool copyId(JsonVariantConst v, char* dst, size_t cap) {
  const char* s = v.as<const char*>();
  if (!v.is<const char*>() || s == nullptr || s[0] == '\0' || strlen(s) >= cap) return false;
  strcpy(dst, s);
  return true;
}

bool singleChar(JsonVariantConst v, const char* allowed, char* out) {
  const char* s = v.as<const char*>();
  if (!v.is<const char*>() || s == nullptr || strlen(s) != 1 || strchr(allowed, s[0]) == nullptr) return false;
  *out = s[0];
  return true;
}

size_t emit(const JsonDocument& doc, char* out, size_t cap) {
  size_t need = measureJson(doc);
  if (need + 1 > cap) {
    if (cap > 0) out[0] = '\0';
    return 0;
  }
  return serializeJson(doc, out, cap);
}

// Fills `rule` from a JSON object; returns false for anything out of range.
bool parseRule(JsonObjectConst o, bool needId, Rule* rule) {
  if (o.isNull()) return false;
  if (!singleChar(o["metric"], "th", &rule->metric)) return false;
  if (!singleChar(o["op"], "><", &rule->op)) return false;
  if (!o["value"].is<float>()) return false;
  rule->value = o["value"].as<float>();
  if (rule->metric == 't' && (rule->value < -40.0f || rule->value > 80.0f)) return false;
  if (rule->metric == 'h' && (rule->value < 0.0f || rule->value > 100.0f)) return false;
  rule->enabled = o["enabled"].is<bool>() ? o["enabled"].as<bool>() : true;
  rule->id = 0;
  if (needId) {
    if (!o["id"].is<int>()) return false;
    int id = o["id"].as<int>();
    if (id < 1 || id > 255) return false;
    rule->id = (uint8_t)id;
  }
  return true;
}

void fillEvent(JsonObject o, const Event& e, int64_t tsStart, int64_t tsEnd) {
  o["seq"] = e.seq;
  o["rule_id"] = e.ruleId;
  char m[2] = {e.metric, '\0'};
  o["metric"] = m;
  o["value_peak"] = round1(e.peak);
  o["ts_start"] = tsStart;
  o["ts_end"] = e.ended ? tsEnd : -1;
  o["ended"] = e.ended;
}

}  // namespace

CommandParse parseCommand(const char* json, size_t len) {
  CommandParse r{};
  JsonDocument doc;
  if (deserializeJson(doc, json, len) || !doc.is<JsonObject>()) return r.err = "bad_json", r;
  if (!copyId(doc["id"], r.cmd.id, sizeof r.cmd.id)) return r.err = "missing_id", r;
  if (!doc["op"].is<const char*>() || strcmp(doc["op"].as<const char*>(), "output") != 0) return r.err = "unknown_op", r;
  if (!doc["target"].is<const char*>() || strcmp(doc["target"].as<const char*>(), "fan") != 0) return r.err = "bad_target", r;
  const char* state = doc["state"].as<const char*>();
  if (state == nullptr || (strcmp(state, "on") != 0 && strcmp(state, "off") != 0)) return r.err = "bad_state", r;
  r.cmd.on = strcmp(state, "on") == 0;
  r.cmd.durationS = 0;
  JsonVariantConst d = doc["duration_s"];
  if (!d.isNull()) {
    if (!r.cmd.on || !d.is<long>()) return r.err = "bad_duration", r;
    long s = d.as<long>();
    if (s < 1 || s > 3600) return r.err = "bad_duration", r;
    r.cmd.durationS = (uint32_t)s;
  }
  r.err = nullptr;
  return r;
}

RulesOpParse parseRulesOp(const char* json, size_t len) {
  RulesOpParse r{};
  JsonDocument doc;
  if (deserializeJson(doc, json, len) || !doc.is<JsonObject>()) return r.err = "bad_json", r;
  if (!copyId(doc["id"], r.op.id, sizeof r.op.id)) return r.err = "missing_id", r;
  const char* action = doc["action"].as<const char*>();
  if (action == nullptr) return r.err = "unknown_op", r;
  if (strcmp(action, "add") == 0) {
    r.op.action = RulesAction::Add;
    if (!parseRule(doc["rule"].as<JsonObjectConst>(), false, &r.op.rule)) return r.err = "bad_rule", r;
  } else if (strcmp(action, "replace") == 0) {
    r.op.action = RulesAction::Replace;
    if (!parseRule(doc["rule"].as<JsonObjectConst>(), true, &r.op.rule)) return r.err = "bad_rule", r;
  } else if (strcmp(action, "delete") == 0) {
    r.op.action = RulesAction::Delete;
    if (!doc["rule_id"].is<int>()) return r.err = "bad_rule", r;
    int id = doc["rule_id"].as<int>();
    if (id < 1 || id > 255) return r.err = "bad_rule", r;
    r.op.ruleId = (uint8_t)id;
  } else {
    return r.err = "unknown_op", r;
  }
  r.err = nullptr;
  return r;
}

bool parseTimeSync(const char* json, size_t len, int64_t* epochOut) {
  JsonDocument doc;
  if (deserializeJson(doc, json, len) || !doc["epoch"].is<long long>()) return false;
  long long e = doc["epoch"].as<long long>();
  if (e <= 0) return false;
  *epochOut = e;
  return true;
}

size_t encodeReading(const Reading& r, int64_t ts, bool fanOn, char* out, size_t cap) {
  JsonDocument doc;
  if (r.ok) {
    doc["t"] = round1(r.t);
    doc["h"] = round1(r.h);
  } else {
    doc["t"] = nullptr;
    doc["h"] = nullptr;
  }
  doc["ts"] = ts;
  doc["fan"] = fanOn;
  if (!r.ok) doc["err"] = "sensor_read_failed";
  return emit(doc, out, cap);
}

size_t encodeAck(const char* id, const char* err, int ruleId, char* out, size_t cap) {
  JsonDocument doc;
  doc["id"] = id;
  doc["ok"] = err == nullptr;
  if (err) doc["err"] = err; else doc["err"] = nullptr;
  if (ruleId >= 0) doc["rule_id"] = ruleId;
  return emit(doc, out, cap);
}

size_t encodeRules(const Rule* rules, size_t n, char* out, size_t cap) {
  JsonDocument doc;
  JsonArray arr = doc.to<JsonArray>();
  for (size_t i = 0; i < n; i++) {
    JsonObject o = arr.add<JsonObject>();
    o["id"] = rules[i].id;
    char m[2] = {rules[i].metric, '\0'}, op[2] = {rules[i].op, '\0'};
    o["metric"] = m;
    o["op"] = op;
    o["value"] = round1(rules[i].value);
    o["enabled"] = rules[i].enabled;
  }
  return emit(doc, out, cap);
}

size_t encodeEvent(const Event& e, int64_t tsStart, int64_t tsEnd, char* out, size_t cap) {
  JsonDocument doc;
  fillEvent(doc.to<JsonObject>(), e, tsStart, tsEnd);
  return emit(doc, out, cap);
}

size_t encodeEventsPage(const Event* evs, const int64_t* tsStart, const int64_t* tsEnd,
                        size_t n, bool more, char* out, size_t cap) {
  JsonDocument doc;
  JsonArray arr = doc["events"].to<JsonArray>();
  for (size_t i = 0; i < n; i++) fillEvent(arr.add<JsonObject>(), evs[i], tsStart[i], tsEnd[i]);
  doc["more"] = more;
  return emit(doc, out, cap);
}

size_t encodeStatus(const Status& s, char* out, size_t cap) {
  JsonDocument doc;
  doc["fw"] = s.fw;
  doc["uptime_s"] = s.uptimeS;
  doc["time_synced"] = s.timeSynced;
  doc["rules"] = s.rules;
  doc["unread_events"] = s.unreadEvents;
  doc["boot"] = s.boot;
  return emit(doc, out, cap);
}

const char* AckCache::find(const char* id) const {
  for (const Entry& e : entries_)
    if (e.used && strcmp(e.id, id) == 0) return e.ack;
  return nullptr;
}

void AckCache::put(const char* id, const char* ackJson) {
  if (strlen(id) >= sizeof(Entry::id) || strlen(ackJson) >= sizeof(Entry::ack)) return;
  Entry& e = entries_[next_];
  strcpy(e.id, id);
  strcpy(e.ack, ackJson);
  e.used = true;
  next_ = (next_ + 1) % kSize;
}
