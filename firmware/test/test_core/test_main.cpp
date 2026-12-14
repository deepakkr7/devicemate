#include <unity.h>
#include <string.h>
#include <string>
#include <vector>
#include "alarm.h"
#include "device_core.h"

struct FakeSink : CoreSink {
  std::vector<std::string> acks, events;
  int alarms = 0, saves = 0;
  Rule saved[RuleEngine::kMaxRules];
  size_t savedN = 0;
  uint8_t savedNext = 0;
  bool isConnected = true;
  void notifyAck(const char* j) override { acks.push_back(j); }
  void notifyEvent(const char* j) override { events.push_back(j); }
  void saveRules(const Rule* r, size_t n, uint8_t next) override {
    saves++; savedN = n; savedNext = next;
    for (size_t i = 0; i < n; i++) saved[i] = r[i];
  }
  void alarm() override { alarms++; }
  bool connected() override { return isConnected; }
};

static FakeSink* sink;
static DeviceCore* core;

void setUp() {
  sink = new FakeSink();
  core = new DeviceCore(*sink, 3735928559u);
  core->begin(nullptr, 0, 1);
}
void tearDown() { delete core; delete sink; }

static void send(void (DeviceCore::*fn)(const char*, size_t, int64_t), const char* json, int64_t now = 0) {
  (core->*fn)(json, strlen(json), now);
}
static bool has(const std::string& s, const char* part) { return s.find(part) != std::string::npos; }

static const char* kFanOn10 = "{\"id\":\"c1\",\"op\":\"output\",\"target\":\"fan\",\"state\":\"on\",\"duration_s\":10}";
static const char* kAddT30 = "{\"id\":\"r1\",\"action\":\"add\",\"rule\":{\"metric\":\"t\",\"op\":\">\",\"value\":30}}";

static void test_command_acks_and_auto_reverts() {
  send(&DeviceCore::onCommand, kFanOn10, 0);
  TEST_ASSERT_EQUAL(1, sink->acks.size());
  TEST_ASSERT_EQUAL_STRING("{\"id\":\"c1\",\"ok\":true,\"err\":null}", sink->acks[0].c_str());
  TEST_ASSERT_TRUE(core->fanOn());
  core->tick(10000);
  TEST_ASSERT_FALSE(core->fanOn());
}

static void test_duplicate_command_resends_ack_without_reexecuting() {
  send(&DeviceCore::onCommand, kFanOn10, 0);
  core->tick(10000);  // reverted to off
  send(&DeviceCore::onCommand, kFanOn10, 11000);
  TEST_ASSERT_EQUAL(2, sink->acks.size());
  TEST_ASSERT_EQUAL_STRING(sink->acks[0].c_str(), sink->acks[1].c_str());
  TEST_ASSERT_FALSE(core->fanOn());
}

static void test_bad_command_acks_error() {
  send(&DeviceCore::onCommand, "{\"id\":\"b\",\"op\":\"output\",\"target\":\"lamp\",\"state\":\"on\"}");
  TEST_ASSERT_TRUE(has(sink->acks[0], "\"err\":\"bad_target\""));
}

static void test_bad_json_gets_no_ack() {
  // Without an id there is nothing to match an ack to.
  send(&DeviceCore::onCommand, "garbage");
  TEST_ASSERT_EQUAL(0, sink->acks.size());
}

static void test_add_rule_persists_and_acks_id() {
  send(&DeviceCore::onRulesWrite, kAddT30);
  TEST_ASSERT_TRUE(has(sink->acks[0], "\"ok\":true"));
  TEST_ASSERT_TRUE(has(sink->acks[0], "\"rule_id\":1"));
  TEST_ASSERT_EQUAL(1, sink->saves);
  TEST_ASSERT_EQUAL(1, sink->savedN);
  TEST_ASSERT_EQUAL_UINT8(2, sink->savedNext);
  char out[512];
  core->readRules(out, sizeof out);
  TEST_ASSERT_EQUAL_STRING("[{\"id\":1,\"metric\":\"t\",\"op\":\">\",\"value\":30,\"enabled\":true}]", out);
}

static void test_sixth_rule_acks_max_rules_and_does_not_save() {
  char buf[160];
  for (int i = 0; i < 6; i++) {
    snprintf(buf, sizeof buf, "{\"id\":\"r%d\",\"action\":\"add\",\"rule\":{\"metric\":\"t\",\"op\":\">\",\"value\":30}}", i);
    send(&DeviceCore::onRulesWrite, buf);
  }
  TEST_ASSERT_TRUE(has(sink->acks[5], "\"err\":\"max_rules\""));
  TEST_ASSERT_EQUAL(5, sink->saves);
}

static void test_reading_fires_alarm_and_notifies_event() {
  send(&DeviceCore::onTimeSync, "{\"epoch\":1765700000}", 0);
  send(&DeviceCore::onRulesWrite, kAddT30);
  core->onReading(Reading{31.0f, 50.0f, true}, 2000);
  TEST_ASSERT_EQUAL(1, sink->alarms);
  TEST_ASSERT_EQUAL(1, sink->events.size());
  TEST_ASSERT_TRUE(has(sink->events[0], "\"ts_start\":1765700002"));
  TEST_ASSERT_TRUE(has(sink->events[0], "\"ended\":false"));
  core->onReading(Reading{29.0f, 50.0f, true}, 4000);
  TEST_ASSERT_EQUAL(2, sink->events.size());
  TEST_ASSERT_TRUE(has(sink->events[1], "\"ended\":true"));
  TEST_ASSERT_TRUE(has(sink->events[1], "\"ts_end\":1765700004"));
  char st[200];
  core->readStatus(st, sizeof st, 4000);
  TEST_ASSERT_TRUE(has(st, "\"unread_events\":0"));  // delivered live while connected
}

static void test_events_while_disconnected_stay_unread() {
  send(&DeviceCore::onRulesWrite, kAddT30);
  sink->isConnected = false;
  core->onReading(Reading{31.0f, 50.0f, true}, 2000);
  TEST_ASSERT_EQUAL(1, sink->alarms);  // device still alarms with no phone
  TEST_ASSERT_EQUAL(0, sink->events.size());
  char st[200], page[600];
  core->readStatus(st, sizeof st, 2000);
  TEST_ASSERT_TRUE(has(st, "\"unread_events\":1"));
  TEST_ASSERT_TRUE(has(st, "\"time_synced\":false"));
  core->readEvents(page, sizeof page);
  TEST_ASSERT_TRUE(has(page, "\"ts_start\":-1"));
  TEST_ASSERT_TRUE(has(page, "\"more\":false"));
}

static void test_delete_active_rule_closes_event() {
  send(&DeviceCore::onRulesWrite, kAddT30);
  core->onReading(Reading{31.0f, 50.0f, true}, 2000);
  send(&DeviceCore::onRulesWrite, "{\"id\":\"d1\",\"action\":\"delete\",\"rule_id\":1}", 3000);
  TEST_ASSERT_TRUE(has(sink->acks.back(), "\"ok\":true"));
  TEST_ASSERT_EQUAL(2, sink->events.size());
  TEST_ASSERT_TRUE(has(sink->events[1], "\"ended\":true"));
}

static void test_reading_encodes_fan_and_failure() {
  char out[160];
  core->onReading(Reading{24.6f, 61.2f, true}, 0);
  core->readReading(out, sizeof out, 0);
  TEST_ASSERT_EQUAL_STRING("{\"t\":24.6,\"h\":61.2,\"ts\":-1,\"fan\":false}", out);
  core->onReading(Reading{0, 0, false}, 2000);
  core->readReading(out, sizeof out, 2000);
  TEST_ASSERT_TRUE(has(out, "sensor_read_failed"));
}

static void test_status_reports_boot_and_rules() {
  send(&DeviceCore::onRulesWrite, kAddT30);
  char st[200];
  core->readStatus(st, sizeof st, 125000);
  TEST_ASSERT_TRUE(has(st, "\"fw\":\"1.0.0\""));
  TEST_ASSERT_TRUE(has(st, "\"uptime_s\":125"));
  TEST_ASSERT_TRUE(has(st, "\"rules\":1"));
  TEST_ASSERT_TRUE(has(st, "\"boot\":3735928559"));
}

static void test_alarm_pattern() {
  Alarm a;
  TEST_ASSERT_FALSE(a.active(0));
  a.trigger(1000);
  TEST_ASSERT_TRUE(a.buzzerOn(1000));
  TEST_ASSERT_FALSE(a.buzzerOn(1200));
  TEST_ASSERT_TRUE(a.buzzerOn(1400));
  TEST_ASSERT_TRUE(a.buzzerOn(1800));
  TEST_ASSERT_FALSE(a.buzzerOn(2000));
  TEST_ASSERT_TRUE(a.active(2199));
  TEST_ASSERT_FALSE(a.active(2200));  // 3 x (200 on + 200 off)
  TEST_ASSERT_FALSE(a.buzzerOn(2400));
}

int main() {
  UNITY_BEGIN();
  RUN_TEST(test_command_acks_and_auto_reverts);
  RUN_TEST(test_duplicate_command_resends_ack_without_reexecuting);
  RUN_TEST(test_bad_command_acks_error);
  RUN_TEST(test_bad_json_gets_no_ack);
  RUN_TEST(test_add_rule_persists_and_acks_id);
  RUN_TEST(test_sixth_rule_acks_max_rules_and_does_not_save);
  RUN_TEST(test_reading_fires_alarm_and_notifies_event);
  RUN_TEST(test_events_while_disconnected_stay_unread);
  RUN_TEST(test_delete_active_rule_closes_event);
  RUN_TEST(test_reading_encodes_fan_and_failure);
  RUN_TEST(test_status_reports_boot_and_rules);
  RUN_TEST(test_alarm_pattern);
  return UNITY_END();
}
