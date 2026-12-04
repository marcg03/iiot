// Step 2: MFRC522 wiring check. Prints reader version, then each card UID.
#include <SPI.h>
#include <MFRC522.h>

constexpr uint8_t PIN_SCK = 21, PIN_MISO = 20, PIN_MOSI = 19, PIN_SS = 18, PIN_RST = 22;
MFRC522 rfid(PIN_SS, PIN_RST);

void setup() {
  Serial.begin(115200);
  delay(500);
  SPI.begin(PIN_SCK, PIN_MISO, PIN_MOSI, PIN_SS);
  rfid.PCD_Init();
  byte v = rfid.PCD_ReadRegister(MFRC522::VersionReg);
  Serial.printf("MFRC522 version 0x%02X %s\n", v,
                (v == 0x00 || v == 0xFF) ? "NOT FOUND: check wiring" : "ok");
}

void loop() {
  if (!rfid.PICC_IsNewCardPresent() || !rfid.PICC_ReadCardSerial()) {
    delay(50);
    return;
  }
  Serial.print("UID ");
  for (byte i = 0; i < rfid.uid.size; i++) Serial.printf("%02X", rfid.uid.uidByte[i]);
  Serial.println();
  rfid.PICC_HaltA();
}
