#include "ble_server.h"

#include <Arduino.h>
#include <NimBLEDevice.h>
#include <string.h>

#include "gatt_uuids.h"

namespace {

enum WriteKind : uint8_t { kCommand, kRules, kTimeSync };

struct PendingWrite {
  WriteKind kind;
  uint16_t len;
  char data[512];
};

constexpr size_t kReadBuf = 520;

BleCallbacks* gCb = nullptr;
QueueHandle_t gWrites = nullptr;
NimBLEServer* gServer = nullptr;
NimBLECharacteristic* gReading = nullptr;
NimBLECharacteristic* gAck = nullptr;
NimBLECharacteristic* gEvents = nullptr;

class ServerCallbacks : public NimBLEServerCallbacks {
  void onConnect(NimBLEServer*, NimBLEConnInfo& info) override {
    Serial.printf("BLE connected %s\n", info.getAddress().toString().c_str());
  }
  void onDisconnect(NimBLEServer*, NimBLEConnInfo&, int reason) override {
    Serial.printf("BLE disconnected (reason %d)\n", reason);
    NimBLEDevice::startAdvertising();
  }
};

// One callbacks object per characteristic kind.
class WriteCallbacks : public NimBLECharacteristicCallbacks {
 public:
  explicit WriteCallbacks(WriteKind k) : kind_(k) {}
  void onWrite(NimBLECharacteristic* c, NimBLEConnInfo&) override {
    NimBLEAttValue v = c->getValue();
    PendingWrite w;
    w.kind = kind_;
    w.len = (uint16_t)min((size_t)v.length(), sizeof(w.data) - 1);
    memcpy(w.data, v.data(), w.len);
    w.data[w.len] = '\0';
    if (xQueueSend(gWrites, &w, 0) != pdTRUE) Serial.println("write queue full, dropped");
  }

 private:
  WriteKind kind_;
};

class ReadCallbacks : public NimBLECharacteristicCallbacks {
 public:
  using Fn = size_t (BleCallbacks::*)(char*, size_t);
  explicit ReadCallbacks(Fn fn) : fn_(fn) {}
  void onRead(NimBLECharacteristic* c, NimBLEConnInfo&) override {
    static char buf[kReadBuf];  // NimBLE host task only
    size_t n = (gCb->*fn_)(buf, sizeof buf);
    c->setValue((const uint8_t*)buf, n);
  }

 private:
  Fn fn_;
};

// `rules` is both readable and writable.
class RulesCallbacks : public NimBLECharacteristicCallbacks {
  ReadCallbacks r_{&BleCallbacks::onReadRules};
  WriteCallbacks w_{kRules};
  void onRead(NimBLECharacteristic* c, NimBLEConnInfo& i) override { r_.onRead(c, i); }
  void onWrite(NimBLECharacteristic* c, NimBLEConnInfo& i) override { w_.onWrite(c, i); }
};

NimBLECharacteristic* make(NimBLEService* svc, const char* uuid, uint32_t props,
                           NimBLECharacteristicCallbacks* cb) {
  NimBLECharacteristic* c = svc->createCharacteristic(uuid, props, 512);
  if (cb) c->setCallbacks(cb);
  return c;
}

void notify(NimBLECharacteristic* c, const char* json) {
  if (!c || !gServer || gServer->getConnectedCount() == 0) return;
  c->setValue((const uint8_t*)json, strlen(json));
  c->notify();
}

}  // namespace

void BleServer::begin(BleCallbacks& cb) {
  gCb = &cb;
  gWrites = xQueueCreate(4, sizeof(PendingWrite));

  NimBLEDevice::init("DeviceMate");
  NimBLEDevice::setMTU(247);
  // "Just works" bonding, one phone: demo-level security (see README).
  NimBLEDevice::setSecurityAuth(true, false, true);
  NimBLEDevice::setSecurityIOCap(BLE_HS_IO_NO_INPUT_OUTPUT);

  gServer = NimBLEDevice::createServer();
  gServer->setCallbacks(new ServerCallbacks());
  NimBLEService* svc = gServer->createService(GATT_SERVICE_UUID);

  using P = NIMBLE_PROPERTY;
  gReading = make(svc, GATT_READING_UUID, P::READ | P::READ_ENC | P::NOTIFY,
                  new ReadCallbacks(&BleCallbacks::onReadReading));
  make(svc, GATT_COMMAND_UUID, P::WRITE | P::WRITE_ENC, new WriteCallbacks(kCommand));
  gAck = make(svc, GATT_COMMAND_ACK_UUID, P::NOTIFY, nullptr);
  make(svc, GATT_RULES_UUID, P::READ | P::READ_ENC | P::WRITE | P::WRITE_ENC, new RulesCallbacks());
  gEvents = make(svc, GATT_EVENTS_UUID, P::READ | P::READ_ENC | P::NOTIFY,
                 new ReadCallbacks(&BleCallbacks::onReadEvents));
  make(svc, GATT_TIME_SYNC_UUID, P::WRITE | P::WRITE_ENC, new WriteCallbacks(kTimeSync));
  make(svc, GATT_STATUS_UUID, P::READ | P::READ_ENC, new ReadCallbacks(&BleCallbacks::onReadStatus));

  NimBLEAdvertising* adv = NimBLEDevice::getAdvertising();
  adv->setName("DeviceMate");
  adv->addServiceUUID(GATT_SERVICE_UUID);
  adv->enableScanResponse(true);
  adv->start();
}

bool BleServer::connected() const { return gServer && gServer->getConnectedCount() > 0; }

void BleServer::drainWrites() {
  PendingWrite w;
  while (gWrites && xQueueReceive(gWrites, &w, 0) == pdTRUE) {
    switch (w.kind) {
      case kCommand: gCb->onCommand(w.data, w.len); break;
      case kRules: gCb->onRulesWrite(w.data, w.len); break;
      case kTimeSync: gCb->onTimeSync(w.data, w.len); break;
    }
  }
}

void BleServer::notifyReading(const char* json) { notify(gReading, json); }
void BleServer::notifyAck(const char* json) { notify(gAck, json); }
void BleServer::notifyEvent(const char* json) { notify(gEvents, json); }
