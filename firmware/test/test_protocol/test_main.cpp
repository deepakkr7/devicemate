#include <unity.h>
#include <string.h>
#include <stdio.h>
#include "protocol.h"

void setUp() {}
void tearDown() {}

static CommandParse cmd(const char* s) { return parseCommand(s, strlen(s)); }
static RulesOpParse rop(const char* s) { return parseRulesOp(s, strlen(s)); }

static void test_command_ok() {
  CommandParse p = cmd("{\"id\":\"a\",\"op\":\"output\",\"target\":\"fan\",\"state\":\"on\",\"duration_s\":10}");
  TEST_ASSERT_NULL(p.err);
  TEST_ASSERT_EQUAL_STRING("a", p.cmd.id);
  TEST_ASSERT_TRUE(p.cmd.on);
  TEST_ASSERT_EQUAL_UINT32(10, p.cmd.durationS);

  CommandParse off = cmd("{\"id\":\"b\",\"op\":\"output\",\"target\":\"fan\",\"state\":\"off\"}");
  TEST_ASSERT_NULL(off.err);
  TEST_ASSERT_FALSE(off.cmd.on);
  TEST_ASSERT_EQUAL_UINT32(0, off.cmd.durationS);
}

static void test_command_errors() {
  TEST_ASSERT_EQUAL_STRING("bad_json", cmd("not json").err);
  TEST_ASSERT_EQUAL_STRING("missing_id", cmd("{\"op\":\"output\",\"target\":\"fan\",\"state\":\"on\"}").err);
  TEST_ASSERT_EQUAL_STRING("unknown_op", cmd("{\"id\":\"a\",\"op\":\"x\",\"target\":\"fan\",\"state\":\"on\"}").err);
  TEST_ASSERT_EQUAL_STRING("bad_target", cmd("{\"id\":\"a\",\"op\":\"output\",\"target\":\"lamp\",\"state\":\"on\"}").err);
  TEST_ASSERT_EQUAL_STRING("bad_state", cmd("{\"id\":\"a\",\"op\":\"output\",\"target\":\"fan\",\"state\":\"blink\"}").err);
  TEST_ASSERT_EQUAL_STRING("bad_duration", cmd("{\"id\":\"a\",\"op\":\"output\",\"target\":\"fan\",\"state\":\"on\",\"duration_s\":0}").err);
  TEST_ASSERT_EQUAL_STRING("bad_duration", cmd("{\"id\":\"a\",\"op\":\"output\",\"target\":\"fan\",\"state\":\"on\",\"duration_s\":3601}").err);
  TEST_ASSERT_EQUAL_STRING("bad_duration", cmd("{\"id\":\"a\",\"op\":\"output\",\"target\":\"fan\",\"state\":\"off\",\"duration_s\":5}").err);
}

static void test_rules_add_replace_delete() {
  RulesOpParse add = rop("{\"id\":\"r1\",\"action\":\"add\",\"rule\":{\"metric\":\"t\",\"op\":\">\",\"value\":30,\"enabled\":true}}");
  TEST_ASSERT_NULL(add.err);
  TEST_ASSERT_TRUE(add.op.action == RulesAction::Add);
  TEST_ASSERT_EQUAL_STRING("r1", add.op.id);
  TEST_ASSERT_EQUAL_CHAR('t', add.op.rule.metric);
  TEST_ASSERT_EQUAL_CHAR('>', add.op.rule.op);
  TEST_ASSERT_EQUAL_FLOAT(30.0f, add.op.rule.value);
  TEST_ASSERT_TRUE(add.op.rule.enabled);

  RulesOpParse rep = rop("{\"id\":\"r2\",\"action\":\"replace\",\"rule\":{\"id\":2,\"metric\":\"h\",\"op\":\"<\",\"value\":40,\"enabled\":false}}");
  TEST_ASSERT_NULL(rep.err);
  TEST_ASSERT_TRUE(rep.op.action == RulesAction::Replace);
  TEST_ASSERT_EQUAL_UINT8(2, rep.op.rule.id);
  TEST_ASSERT_FALSE(rep.op.rule.enabled);

  RulesOpParse del = rop("{\"id\":\"r3\",\"action\":\"delete\",\"rule_id\":2}");
  TEST_ASSERT_NULL(del.err);
  TEST_ASSERT_TRUE(del.op.action == RulesAction::Delete);
  TEST_ASSERT_EQUAL_UINT8(2, del.op.ruleId);

  TEST_ASSERT_EQUAL_STRING("bad_rule", rop("{\"id\":\"r4\",\"action\":\"add\",\"rule\":{\"metric\":\"t\",\"op\":\">\",\"value\":200}}").err);
  TEST_ASSERT_EQUAL_STRING("bad_rule", rop("{\"id\":\"r5\",\"action\":\"add\",\"rule\":{\"metric\":\"x\",\"op\":\">\",\"value\":20}}").err);
  TEST_ASSERT_EQUAL_STRING("bad_rule", rop("{\"id\":\"r6\",\"action\":\"add\",\"rule\":{\"metric\":\"h\",\"op\":\"=\",\"value\":20}}").err);
  TEST_ASSERT_EQUAL_STRING("missing_id", rop("{\"action\":\"delete\",\"rule_id\":2}").err);
  TEST_ASSERT_EQUAL_STRING("unknown_op", rop("{\"id\":\"r7\",\"action\":\"zap\"}").err);
}

static void test_time_sync() {
  int64_t e = 0;
  const char* ok = "{\"epoch\":1765700000}";
  TEST_ASSERT_TRUE(parseTimeSync(ok, strlen(ok), &e));
  TEST_ASSERT_EQUAL_INT64(1765700000LL, e);
  TEST_ASSERT_FALSE(parseTimeSync("{}", 2, &e));
}

static void test_encode_reading() {
  char out[128];
  size_t n = encodeReading(Reading{24.6f, 61.2f, true}, 1765700000LL, false, out, sizeof out);
  TEST_ASSERT_GREATER_THAN(0, n);
  TEST_ASSERT_EQUAL_STRING("{\"t\":24.6,\"h\":61.2,\"ts\":1765700000,\"fan\":false}", out);

  encodeReading(Reading{0, 0, false}, -1, true, out, sizeof out);
  TEST_ASSERT_NOT_NULL(strstr(out, "\"t\":null"));
  TEST_ASSERT_NOT_NULL(strstr(out, "\"err\":\"sensor_read_failed\""));
  TEST_ASSERT_NOT_NULL(strstr(out, "\"fan\":true"));
}

static void test_encode_ack() {
  char out[128];
  encodeAck("a", nullptr, -1, out, sizeof out);
  TEST_ASSERT_EQUAL_STRING("{\"id\":\"a\",\"ok\":true,\"err\":null}", out);
  encodeAck("a", "max_rules", -1, out, sizeof out);
  TEST_ASSERT_EQUAL_STRING("{\"id\":\"a\",\"ok\":false,\"err\":\"max_rules\"}", out);
  encodeAck("a", nullptr, 3, out, sizeof out);
  TEST_ASSERT_NOT_NULL(strstr(out, "\"rule_id\":3"));
}

static void test_encode_rules() {
  Rule rs[2] = {{1, 't', '>', 30.0f, true}, {2, 'h', '<', 40.0f, false}};
  char out[512];
  encodeRules(rs, 2, out, sizeof out);
  TEST_ASSERT_EQUAL_STRING(
      "[{\"id\":1,\"metric\":\"t\",\"op\":\">\",\"value\":30,\"enabled\":true},"
      "{\"id\":2,\"metric\":\"h\",\"op\":\"<\",\"value\":40,\"enabled\":false}]",
      out);
}

static void test_page_fits_512() {
  // Worst case: 4 events (the page size) with max-width numbers.
  Event evs[4];
  int64_t ts0[4], ts1[4];
  for (int i = 0; i < 4; i++) {
    evs[i] = Event{(uint16_t)(60000 + i), 255, 't', '>', 31.25f, 0, 0, true, true};
    ts0[i] = 1765700000LL; ts1[i] = 1765700060LL;
  }
  char out[600];
  size_t n = encodeEventsPage(evs, ts0, ts1, 4, true, out, sizeof out);
  TEST_ASSERT_GREATER_THAN(0, n);
  TEST_ASSERT_LESS_OR_EQUAL(512, n);
  TEST_ASSERT_NOT_NULL(strstr(out, "\"more\":true"));

  char one[300];
  size_t m = encodeEvent(evs[0], ts0[0], ts1[0], one, sizeof one);
  TEST_ASSERT_GREATER_THAN(0, m);
  TEST_ASSERT_LESS_OR_EQUAL(244, m);
  TEST_ASSERT_NOT_NULL(strstr(one, "\"value_peak\":31.3"));
  TEST_ASSERT_NOT_NULL(strstr(one, "\"ended\":true"));
}

static void test_encode_does_not_overflow() {
  char tiny[8];
  TEST_ASSERT_EQUAL(0, encodeAck("abcdef", nullptr, -1, tiny, sizeof tiny));
}

static void test_encode_status() {
  char out[200];
  encodeStatus(Status{"1.0.0", 120, true, 2, 1, 3735928559u}, out, sizeof out);
  TEST_ASSERT_EQUAL_STRING(
      "{\"fw\":\"1.0.0\",\"uptime_s\":120,\"time_synced\":true,\"rules\":2,\"unread_events\":1,\"boot\":3735928559}",
      out);
}

static void test_ack_cache() {
  AckCache c;
  char id[8], ack[32];
  for (int i = 1; i <= 9; i++) {
    snprintf(id, sizeof id, "id%d", i);
    snprintf(ack, sizeof ack, "{\"ack\":%d}", i);
    c.put(id, ack);
  }
  TEST_ASSERT_NULL(c.find("id1"));
  TEST_ASSERT_EQUAL_STRING("{\"ack\":9}", c.find("id9"));
  TEST_ASSERT_EQUAL_STRING("{\"ack\":2}", c.find("id2"));
}

int main() {
  UNITY_BEGIN();
  RUN_TEST(test_command_ok);
  RUN_TEST(test_command_errors);
  RUN_TEST(test_rules_add_replace_delete);
  RUN_TEST(test_time_sync);
  RUN_TEST(test_encode_reading);
  RUN_TEST(test_encode_ack);
  RUN_TEST(test_encode_rules);
  RUN_TEST(test_page_fits_512);
  RUN_TEST(test_encode_does_not_overflow);
  RUN_TEST(test_encode_status);
  RUN_TEST(test_ack_cache);
  return UNITY_END();
}
