#include <unity.h>
#include "rule_engine.h"

void setUp() {}
void tearDown() {}

static RuleTransition tr[RuleEngine::kMaxRules];

static RuleEngine engineWith(Rule r) {
  RuleEngine e;
  uint8_t id;
  TEST_ASSERT_NULL(e.add(r, &id));
  return e;
}
static size_t evalT(RuleEngine& e, float t, int64_t ms) { return e.evaluate(Reading{t, 50.0f, true}, ms, tr); }
static size_t evalH(RuleEngine& e, float h, int64_t ms) { return e.evaluate(Reading{22.0f, h, true}, ms, tr); }

static void test_fires_once_above() {
  RuleEngine e = engineWith(Rule{0, 't', '>', 30.0f, true});
  TEST_ASSERT_EQUAL(0, evalT(e, 29.0f, 0));
  TEST_ASSERT_EQUAL(1, evalT(e, 30.1f, 2000));
  TEST_ASSERT_EQUAL(RuleTransition::Fired, tr[0].kind);
  TEST_ASSERT_EQUAL_UINT8(1, tr[0].ruleId);
  TEST_ASSERT_EQUAL_FLOAT(30.1f, tr[0].value);
  TEST_ASSERT_EQUAL(1, evalT(e, 31.0f, 4000));
  TEST_ASSERT_EQUAL(RuleTransition::Active, tr[0].kind);
  TEST_ASSERT_EQUAL_FLOAT(31.0f, tr[0].value);
}

static void test_equal_to_threshold_does_not_fire() {
  RuleEngine e = engineWith(Rule{0, 't', '>', 30.0f, true});
  TEST_ASSERT_EQUAL(0, evalT(e, 30.0f, 0));
}

static void test_hysteresis_holds() {
  RuleEngine e = engineWith(Rule{0, 't', '>', 30.0f, true});
  evalT(e, 31.0f, 0);
  TEST_ASSERT_EQUAL(1, evalT(e, 29.6f, 2000));
  TEST_ASSERT_EQUAL(RuleTransition::Active, tr[0].kind);
  TEST_ASSERT_EQUAL(1, evalT(e, 29.5f, 4000));
  TEST_ASSERT_EQUAL(RuleTransition::Cleared, tr[0].kind);
  TEST_ASSERT_FALSE(e.isActive(1));
}

static void test_cooldown_blocks_refire() {
  RuleEngine e = engineWith(Rule{0, 't', '>', 30.0f, true});
  evalT(e, 31.0f, 0);
  evalT(e, 29.0f, 10000);  // cleared at 10 s
  TEST_ASSERT_EQUAL(0, evalT(e, 31.0f, 30000));
  TEST_ASSERT_EQUAL(0, evalT(e, 31.0f, 69999));
  TEST_ASSERT_EQUAL(1, evalT(e, 31.0f, 70000));
  TEST_ASSERT_EQUAL(RuleTransition::Fired, tr[0].kind);
}

static void test_below_rule_humidity() {
  RuleEngine e = engineWith(Rule{0, 'h', '<', 40.0f, true});
  TEST_ASSERT_EQUAL(1, evalH(e, 39.0f, 0));
  TEST_ASSERT_EQUAL(RuleTransition::Fired, tr[0].kind);
  TEST_ASSERT_EQUAL(1, evalH(e, 41.9f, 2000));
  TEST_ASSERT_EQUAL(RuleTransition::Active, tr[0].kind);
  TEST_ASSERT_EQUAL(1, evalH(e, 42.0f, 4000));
  TEST_ASSERT_EQUAL(RuleTransition::Cleared, tr[0].kind);
}

static void test_disabled_and_failed_reading_ignored() {
  RuleEngine e = engineWith(Rule{0, 't', '>', 30.0f, false});
  TEST_ASSERT_EQUAL(0, evalT(e, 35.0f, 0));
  RuleEngine e2 = engineWith(Rule{0, 't', '>', 30.0f, true});
  TEST_ASSERT_EQUAL(0, e2.evaluate(Reading{99.0f, 0, false}, 0, tr));
}

static void test_max_five_rules() {
  RuleEngine e;
  uint8_t id = 0;
  for (int i = 1; i <= 5; i++) {
    TEST_ASSERT_NULL(e.add(Rule{0, 't', '>', 30.0f, true}, &id));
    TEST_ASSERT_EQUAL_UINT8(i, id);
  }
  TEST_ASSERT_EQUAL_STRING("max_rules", e.add(Rule{0, 't', '>', 30.0f, true}, &id));
  TEST_ASSERT_NULL(e.remove(3));
  TEST_ASSERT_NULL(e.add(Rule{0, 't', '>', 30.0f, true}, &id));
  TEST_ASSERT_EQUAL_UINT8(6, id);
  Rule out[RuleEngine::kMaxRules];
  TEST_ASSERT_EQUAL(5, e.list(out));
  TEST_ASSERT_EQUAL_UINT8(7, e.nextId());
}

static void test_remove_missing_not_found() {
  RuleEngine e;
  TEST_ASSERT_EQUAL_STRING("not_found", e.remove(9));
  TEST_ASSERT_EQUAL_STRING("not_found", e.replace(Rule{9, 't', '>', 1.0f, true}));
}

static void test_replace_resets_active() {
  RuleEngine e = engineWith(Rule{0, 't', '>', 30.0f, true});
  evalT(e, 31.0f, 0);
  TEST_ASSERT_TRUE(e.isActive(1));
  TEST_ASSERT_NULL(e.replace(Rule{1, 't', '>', 35.0f, true}));
  TEST_ASSERT_FALSE(e.isActive(1));
  Rule out[RuleEngine::kMaxRules];
  e.list(out);
  TEST_ASSERT_EQUAL_FLOAT(35.0f, out[0].value);
}

static void test_load_restores_rules_and_next_id() {
  Rule saved[2] = {{4, 't', '>', 30.0f, true}, {7, 'h', '<', 40.0f, true}};
  RuleEngine e;
  e.load(saved, 2, 8);
  Rule out[RuleEngine::kMaxRules];
  TEST_ASSERT_EQUAL(2, e.list(out));
  uint8_t id;
  e.add(Rule{0, 't', '<', 5.0f, true}, &id);
  TEST_ASSERT_EQUAL_UINT8(8, id);
}

static void test_two_rules_fire_independently() {
  RuleEngine e;
  uint8_t id;
  e.add(Rule{0, 't', '>', 30.0f, true}, &id);
  e.add(Rule{0, 't', '>', 25.0f, true}, &id);
  TEST_ASSERT_EQUAL(2, evalT(e, 31.0f, 0));
  TEST_ASSERT_EQUAL(RuleTransition::Fired, tr[0].kind);
  TEST_ASSERT_EQUAL(RuleTransition::Fired, tr[1].kind);
}

int main() {
  UNITY_BEGIN();
  RUN_TEST(test_fires_once_above);
  RUN_TEST(test_equal_to_threshold_does_not_fire);
  RUN_TEST(test_hysteresis_holds);
  RUN_TEST(test_cooldown_blocks_refire);
  RUN_TEST(test_below_rule_humidity);
  RUN_TEST(test_disabled_and_failed_reading_ignored);
  RUN_TEST(test_max_five_rules);
  RUN_TEST(test_remove_missing_not_found);
  RUN_TEST(test_replace_resets_active);
  RUN_TEST(test_load_restores_rules_and_next_id);
  RUN_TEST(test_two_rules_fire_independently);
  return UNITY_END();
}
