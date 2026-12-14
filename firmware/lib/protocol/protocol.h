#pragma once
#include <stddef.h>
#include <stdint.h>
#include "model.h"

// JSON wire format for the DeviceMate GATT service.
// Every encoder writes a NUL-terminated string into out[cap] and returns its
// length, or 0 when it does not fit. Error codes are static strings.

struct Command {
  char id[40];
  bool on;
  uint32_t durationS;  // 0 = no auto-revert
};
struct CommandParse {
  const char* err;  // nullptr = ok
  Command cmd;
};
CommandParse parseCommand(const char* json, size_t len);

enum class RulesAction { Add, Replace, Delete };
struct RulesOp {
  char id[40];
  RulesAction action;
  Rule rule;       // Add / Replace
  uint8_t ruleId;  // Delete
};
struct RulesOpParse {
  const char* err;
  RulesOp op;
};
RulesOpParse parseRulesOp(const char* json, size_t len);

bool parseTimeSync(const char* json, size_t len, int64_t* epochOut);

size_t encodeReading(const Reading& r, int64_t ts, bool fanOn, char* out, size_t cap);
size_t encodeAck(const char* id, const char* err, int ruleId /* -1 = omit */, char* out, size_t cap);
size_t encodeRules(const Rule* rules, size_t n, char* out, size_t cap);
size_t encodeEvent(const Event& e, int64_t tsStart, int64_t tsEnd, char* out, size_t cap);
size_t encodeEventsPage(const Event* evs, const int64_t* tsStart, const int64_t* tsEnd,
                        size_t n, bool more, char* out, size_t cap);
size_t encodeStatus(const Status& s, char* out, size_t cap);

// Remembers the last kSize command ids and the ack sent for each, so a
// retried command is answered again without being executed again.
class AckCache {
 public:
  static constexpr size_t kSize = 8;
  const char* find(const char* id) const;
  void put(const char* id, const char* ackJson);

 private:
  struct Entry {
    char id[40];
    char ack[96];
    bool used;
  };
  Entry entries_[kSize] = {};
  size_t next_ = 0;
};
