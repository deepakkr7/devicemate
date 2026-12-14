#include <unity.h>
#include <string.h>
#include "event_log.h"

void setUp() {}
void tearDown() {}

static void test_open_close_peak() {
  EventLog log;
  uint16_t seq = log.open(1, 't', '>', 31.0f, 1000);
  TEST_ASSERT_EQUAL_UINT16(1, seq);
  log.updatePeak(1, 32.5f);
  log.updatePeak(1, 31.8f);
  uint16_t closed = 0;
  TEST_ASSERT_TRUE(log.close(1, 9000, &closed));
  TEST_ASSERT_EQUAL_UINT16(1, closed);
  const Event* e = log.find(1);
  TEST_ASSERT_NOT_NULL(e);
  TEST_ASSERT_EQUAL_FLOAT(32.5f, e->peak);
  TEST_ASSERT_TRUE(e->ended);
  TEST_ASSERT_EQUAL_INT64(1000, e->startMs);
  TEST_ASSERT_EQUAL_INT64(9000, e->endMs);
}

static void test_below_rule_peak_is_min() {
  EventLog log;
  log.open(2, 'h', '<', 39.0f, 0);
  log.updatePeak(2, 35.0f);
  log.updatePeak(2, 37.0f);
  TEST_ASSERT_EQUAL_FLOAT(35.0f, log.find(1)->peak);
}

static void test_close_without_open_is_false() {
  EventLog log;
  uint16_t s;
  TEST_ASSERT_FALSE(log.close(1, 0, &s));
}

static void test_ring_overwrites_oldest() {
  EventLog log;
  uint16_t s;
  for (int i = 0; i < 55; i++) {
    log.open(1, 't', '>', 31.0f, i * 1000);
    log.close(1, i * 1000 + 500, &s);
  }
  for (uint16_t q = 1; q <= 5; q++) TEST_ASSERT_NULL(log.find(q));
  TEST_ASSERT_NOT_NULL(log.find(6));
  TEST_ASSERT_NOT_NULL(log.find(55));
  TEST_ASSERT_EQUAL_UINT16(50, log.unreadCount());
}

static void test_paging() {
  EventLog log;
  for (int i = 0; i < 7; i++) log.open((uint8_t)(i + 1), 't', '>', 31.0f, i);
  Event page[EventLog::kPageSize];
  bool more = false;
  TEST_ASSERT_EQUAL(4, log.takeUnreadPage(page, &more));
  TEST_ASSERT_TRUE(more);
  TEST_ASSERT_EQUAL_UINT16(1, page[0].seq);  // oldest first
  TEST_ASSERT_EQUAL(3, log.takeUnreadPage(page, &more));
  TEST_ASSERT_FALSE(more);
  TEST_ASSERT_EQUAL_UINT16(7, page[2].seq);
  TEST_ASSERT_EQUAL(0, log.takeUnreadPage(page, &more));
  TEST_ASSERT_FALSE(more);
  TEST_ASSERT_EQUAL_UINT16(0, log.unreadCount());
}

static void test_close_makes_unread_again() {
  EventLog log;
  log.open(1, 't', '>', 31.0f, 0);
  Event page[EventLog::kPageSize];
  bool more;
  log.takeUnreadPage(page, &more);
  TEST_ASSERT_EQUAL_UINT16(0, log.unreadCount());
  uint16_t s;
  log.close(1, 5000, &s);
  TEST_ASSERT_EQUAL_UINT16(1, log.unreadCount());
}

static void test_mark_read() {
  EventLog log;
  uint16_t s = log.open(1, 't', '>', 31.0f, 0);
  log.markRead(s);
  TEST_ASSERT_EQUAL_UINT16(0, log.unreadCount());
}

static void test_unsynced_ts_encodes_minus_one() {
  EventLog log;
  DeviceClock clock;
  log.open(1, 't', '>', 31.0f, 60000);
  char out[600];
  TEST_ASSERT_GREATER_THAN(0, encodeLogPage(log, clock, out, sizeof out));
  TEST_ASSERT_NOT_NULL(strstr(out, "\"ts_start\":-1"));

  // Clock synced later: the same event now encodes its real epoch.
  EventLog log2;
  log2.open(1, 't', '>', 31.0f, 60000);
  clock.sync(1765700000LL, 120000);
  encodeLogPage(log2, clock, out, sizeof out);
  TEST_ASSERT_NOT_NULL(strstr(out, "\"ts_start\":1765699940"));
  TEST_ASSERT_NOT_NULL(strstr(out, "\"more\":false"));
}

static void test_encode_live_event() {
  EventLog log;
  DeviceClock clock;
  clock.sync(1765700000LL, 0);
  uint16_t s = log.open(1, 't', '>', 31.0f, 2000);
  char out[260];
  TEST_ASSERT_GREATER_THAN(0, encodeLogEvent(log, s, clock, out, sizeof out));
  TEST_ASSERT_NOT_NULL(strstr(out, "\"ts_start\":1765700002"));
  TEST_ASSERT_NOT_NULL(strstr(out, "\"ended\":false"));
  TEST_ASSERT_NOT_NULL(strstr(out, "\"ts_end\":-1"));
}

int main() {
  UNITY_BEGIN();
  RUN_TEST(test_open_close_peak);
  RUN_TEST(test_below_rule_peak_is_min);
  RUN_TEST(test_close_without_open_is_false);
  RUN_TEST(test_ring_overwrites_oldest);
  RUN_TEST(test_paging);
  RUN_TEST(test_close_makes_unread_again);
  RUN_TEST(test_mark_read);
  RUN_TEST(test_unsynced_ts_encodes_minus_one);
  RUN_TEST(test_encode_live_event);
  return UNITY_END();
}
