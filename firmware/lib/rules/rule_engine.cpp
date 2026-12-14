#include "rule_engine.h"

namespace {
float hystFor(char metric) { return metric == 'h' ? RuleEngine::kHystH : RuleEngine::kHystT; }
}  // namespace

void RuleEngine::load(const Rule* rules, size_t n, uint8_t nextId) {
  for (Slot& s : slots_) s = Slot{};
  for (size_t i = 0; i < n && i < kMaxRules; i++) slots_[i] = Slot{rules[i], true, false, false, 0};
  nextId_ = nextId == 0 ? 1 : nextId;
}

const char* RuleEngine::add(Rule r, uint8_t* assignedId) {
  for (Slot& s : slots_) {
    if (s.used) continue;
    r.id = nextId_;
    nextId_ = nextId_ == 255 ? 1 : nextId_ + 1;
    s = Slot{r, true, false, false, 0};
    *assignedId = r.id;
    return nullptr;
  }
  return "max_rules";
}

const char* RuleEngine::replace(const Rule& r) {
  Slot* s = find(r.id);
  if (!s) return "not_found";
  *s = Slot{r, true, false, false, 0};
  return nullptr;
}

const char* RuleEngine::remove(uint8_t id) {
  Slot* s = find(id);
  if (!s) return "not_found";
  *s = Slot{};
  return nullptr;
}

bool RuleEngine::isActive(uint8_t id) const {
  const Slot* s = find(id);
  return s && s->active;
}

size_t RuleEngine::list(Rule* out) const {
  size_t n = 0;
  for (const Slot& s : slots_)
    if (s.used) out[n++] = s.rule;
  for (size_t i = 1; i < n; i++)  // sort by id so reads are stable
    for (size_t j = i; j > 0 && out[j - 1].id > out[j].id; j--) {
      Rule t = out[j]; out[j] = out[j - 1]; out[j - 1] = t;
    }
  return n;
}

uint8_t RuleEngine::nextId() const { return nextId_; }

size_t RuleEngine::evaluate(const Reading& r, int64_t nowMs, RuleTransition* out) {
  if (!r.ok) return 0;
  size_t n = 0;
  for (Slot& s : slots_) {
    if (!s.used || !s.rule.enabled) continue;
    const Rule& rule = s.rule;
    float v = rule.metric == 'h' ? r.h : r.t;
    float hyst = hystFor(rule.metric);
    bool above = rule.op == '>';
    if (s.active) {
      bool clear = above ? v <= rule.value - hyst : v >= rule.value + hyst;
      if (clear) {
        s.active = false;
        s.everCleared = true;
        s.lastClearMs = nowMs;
      }
      out[n++] = RuleTransition{clear ? RuleTransition::Cleared : RuleTransition::Active,
                                rule.id, rule.metric, rule.op, v};
    } else {
      bool breach = above ? v > rule.value : v < rule.value;
      bool cooling = s.everCleared && nowMs - s.lastClearMs < kCooldownMs;
      if (breach && !cooling) {
        s.active = true;
        out[n++] = RuleTransition{RuleTransition::Fired, rule.id, rule.metric, rule.op, v};
      }
    }
  }
  return n;
}

RuleEngine::Slot* RuleEngine::find(uint8_t id) {
  for (Slot& s : slots_)
    if (s.used && s.rule.id == id) return &s;
  return nullptr;
}

const RuleEngine::Slot* RuleEngine::find(uint8_t id) const {
  for (const Slot& s : slots_)
    if (s.used && s.rule.id == id) return &s;
  return nullptr;
}
