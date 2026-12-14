#pragma once
#include <stddef.h>
#include <stdint.h>
#include "model.h"

struct RuleTransition {
  enum Kind { Fired, Active, Cleared } kind;
  uint8_t ruleId;
  char metric;
  char op;
  float value;
};

// Holds up to 5 rules and evaluates each reading against them.
// '>' fires when v > value and clears when v <= value - hyst;
// '<' fires when v < value and clears when v >= value + hyst.
// After clearing, a rule cannot fire again for kCooldownMs.
class RuleEngine {
 public:
  static constexpr size_t kMaxRules = 5;
  static constexpr int64_t kCooldownMs = 60000;
  static constexpr float kHystT = 0.5f;
  static constexpr float kHystH = 2.0f;

  void load(const Rule* rules, size_t n, uint8_t nextId);
  const char* add(Rule r, uint8_t* assignedId);  // "max_rules" | nullptr
  const char* replace(const Rule& r);            // "not_found" | nullptr
  const char* remove(uint8_t id);                // "not_found" | nullptr
  bool isActive(uint8_t id) const;
  size_t list(Rule* out) const;
  uint8_t nextId() const;
  size_t evaluate(const Reading& r, int64_t nowMs, RuleTransition* out);

 private:
  struct Slot {
    Rule rule;
    bool used;
    bool active;
    bool everCleared;
    int64_t lastClearMs;
  };
  Slot* find(uint8_t id);
  const Slot* find(uint8_t id) const;
  Slot slots_[kMaxRules] = {};
  uint8_t nextId_ = 1;
};
