#include <unity.h>
#include "device_clock.h"
#include "output_controller.h"

void setUp() {}
void tearDown() {}

static void test_unsynced_is_minus_one() {
  DeviceClock c;
  TEST_ASSERT_FALSE(c.synced());
  TEST_ASSERT_EQUAL_INT64(-1, c.toEpoch(5000));
}

static void test_sync_converts_past_and_future() {
  DeviceClock c;
  c.sync(1765700000LL, 60000);
  TEST_ASSERT_TRUE(c.synced());
  TEST_ASSERT_EQUAL_INT64(1765700000LL, c.toEpoch(60000));
  TEST_ASSERT_EQUAL_INT64(1765699940LL, c.toEpoch(0));
  TEST_ASSERT_EQUAL_INT64(1765700001LL, c.toEpoch(61999));
  TEST_ASSERT_EQUAL_INT64(1765699999LL, c.toEpoch(59999));  // floor, not truncate
}

static void test_resync_moves_offset() {
  DeviceClock c;
  c.sync(1000, 0);
  c.sync(5000, 0);
  TEST_ASSERT_EQUAL_INT64(5010, c.toEpoch(10000));
}

static void test_duration_reverts() {
  OutputController o;
  o.apply(true, 10, 0);
  TEST_ASSERT_FALSE(o.tick(9999));
  TEST_ASSERT_TRUE(o.isOn());
  TEST_ASSERT_TRUE(o.tick(10000));
  TEST_ASSERT_FALSE(o.isOn());
  TEST_ASSERT_FALSE(o.tick(20000));
}

static void test_new_command_cancels_revert() {
  OutputController o;
  o.apply(true, 10, 0);
  o.apply(true, 0, 5000);
  TEST_ASSERT_FALSE(o.tick(20000));
  TEST_ASSERT_TRUE(o.isOn());
}

static void test_off_cancels() {
  OutputController o;
  o.apply(true, 10, 0);
  o.apply(false, 0, 1000);
  TEST_ASSERT_FALSE(o.tick(10000));
  TEST_ASSERT_FALSE(o.isOn());
}

int main() {
  UNITY_BEGIN();
  RUN_TEST(test_unsynced_is_minus_one);
  RUN_TEST(test_sync_converts_past_and_future);
  RUN_TEST(test_resync_moves_offset);
  RUN_TEST(test_duration_reverts);
  RUN_TEST(test_new_command_cancels_revert);
  RUN_TEST(test_off_cancels);
  return UNITY_END();
}
