// ESP32-C6 + MFRC522: read card UID, debounce same card 5 s, POST {"uid":"A3FA1F2D"}.
#include <SPI.h>
#include <MFRC522.h>
#include <WiFi.h>
#include <HTTPClient.h>
#include "secrets.h"

// SPI pins (ESP32-C6 Arduino defaults) + reset
constexpr uint8_t PIN_SCK  = 21;
constexpr uint8_t PIN_MISO = 20;
constexpr uint8_t PIN_MOSI = 19;
constexpr uint8_t PIN_SS   = 18;
constexpr uint8_t PIN_RST  = 22;

constexpr uint32_t SAME_CARD_DELAY_MS = 5000;

MFRC522 rfid(PIN_SS, PIN_RST);
String lastUid;

String uidHex(const MFRC522::Uid &uid);
void postUid(const String &uid);
void connectWiFi();
uint32_t lastAcceptedMs = 0;

void connectWiFi() {
  if (WiFi.status() == WL_CONNECTED) return;
  Serial.printf("Wi-Fi: connecting to %s", WIFI_SSID);
  WiFi.mode(WIFI_STA);
  WiFi.begin(WIFI_SSID, WIFI_PASSWORD);
  for (int i = 0; i < 40 && WiFi.status() != WL_CONNECTED; i++) {
    delay(250);
    Serial.print('.');
  }
  if (WiFi.status() == WL_CONNECTED)
    Serial.printf("\nWi-Fi: connected, IP %s\n", WiFi.localIP().toString().c_str());
  else
    Serial.println("\nWi-Fi: failed, will retry");
}

String uidHex(const MFRC522::Uid &uid) {
  String s;
  char buf[3];
  for (byte i = 0; i < uid.size; i++) {
    snprintf(buf, sizeof buf, "%02X", uid.uidByte[i]);
    s += buf;
  }
  return s;
}

void postUid(const String &uid) {
  connectWiFi();
  if (WiFi.status() != WL_CONNECTED) return;
  HTTPClient http;
  http.begin(SERVER_URL);
  http.addHeader("Content-Type", "application/json");
  int code = http.POST("{\"uid\":\"" + uid + "\"}");
  Serial.printf("POST %s -> %d\n", uid.c_str(), code);
  if (code < 0) Serial.println(http.errorToString(code));
  http.end();
}

void setup() {
  Serial.begin(115200);
  delay(500);
  SPI.begin(PIN_SCK, PIN_MISO, PIN_MOSI, PIN_SS);
  rfid.PCD_Init();
  byte v = rfid.PCD_ReadRegister(MFRC522::VersionReg);
  Serial.printf("MFRC522 version 0x%02X %s\n", v,
                (v == 0x00 || v == 0xFF) ? "(NOT FOUND: check wiring)" : "(ok)");
  connectWiFi();
}

void loop() {
  if (!rfid.PICC_IsNewCardPresent() || !rfid.PICC_ReadCardSerial()) {
    delay(50);
    return;
  }
  String uid = uidHex(rfid.uid);
  rfid.PICC_HaltA();

  uint32_t now = millis();
  if (uid == lastUid && now - lastAcceptedMs < SAME_CARD_DELAY_MS) {
    Serial.printf("Ignored %s (same card within 5 s)\n", uid.c_str());
    return;
  }
  lastUid = uid;
  lastAcceptedMs = now;
  Serial.printf("Card %s\n", uid.c_str());
  postUid(uid);
}
