#include <unity.h>
#include <string.h>
#include "../../include/gatt_uuids.h"

void setUp() {}
void tearDown() {}

static void test_uuids_are_canonical_length() {
  const char* all[] = {GATT_SERVICE_UUID, GATT_READING_UUID, GATT_COMMAND_UUID,
                       GATT_COMMAND_ACK_UUID, GATT_RULES_UUID, GATT_EVENTS_UUID,
                       GATT_TIME_SYNC_UUID, GATT_STATUS_UUID};
  for (const char* u : all) TEST_ASSERT_EQUAL(36, strlen(u));
}

int main() {
  UNITY_BEGIN();
  RUN_TEST(test_uuids_are_canonical_length);
  return UNITY_END();
}
