#pragma once
#include <stdint.h>

// Plain data shared by the firmware libraries. No Arduino dependencies.

struct Reading {
  float t;  // °C
  float h;  // % RH
  bool ok;  // false = sensor read failed; t/h are meaningless
};

struct Rule {
  uint8_t id;
  char metric;  // 't' | 'h'
  char op;      // '>' | '<'
  float value;
  bool enabled;
};

struct Event {
  uint16_t seq;
  uint8_t ruleId;
  char metric;
  char op;
  float peak;
  int64_t startMs;  // device uptime
  int64_t endMs;    // device uptime; valid when ended
  bool ended;
  bool unread;
};

struct Status {
  const char* fw;
  uint32_t uptimeS;
  bool timeSynced;
  uint8_t rules;
  uint16_t unreadEvents;
  uint32_t boot;
};
