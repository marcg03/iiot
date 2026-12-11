// Step 5: Zigbee 3.0 End Device. EP10 temperature (reported every 5 s), EP11 on/off light -> LED.
// Hold BOOT (GPIO9) > 3 s to factory-reset the Zigbee pairing.
#ifndef ZIGBEE_MODE_ED
#error "Arduino IDE: Tools > Zigbee Mode > Zigbee ED (end device) and Tools > Partition Scheme > Zigbee 4MB with spiffs"
#endif

#include "Zigbee.h"

#define LED_PIN RGB_BUILTIN
#define BUTTON_PIN 9
#define TEMP_SENSOR_ENDPOINT_NUMBER 10
#define LIGHT_ENDPOINT_NUMBER 11

ZigbeeTempSensor zbTempSensor = ZigbeeTempSensor(TEMP_SENSOR_ENDPOINT_NUMBER);
ZigbeeLight zbLight = ZigbeeLight(LIGHT_ENDPOINT_NUMBER);

void setLED(bool value);

// Downlink: called when Zigbee2MQTT sends ON/OFF to EP11
void setLED(bool value) {
  digitalWrite(LED_PIN, value ? HIGH : LOW);
  Serial.printf("Received command from host -> LED state: %s\n", value ? "ON" : "OFF");
}

void setup() {
  Serial.begin(115200);
  delay(1000);
  pinMode(LED_PIN, OUTPUT);
  digitalWrite(LED_PIN, LOW);
  pinMode(BUTTON_PIN, INPUT_PULLUP);

  zbTempSensor.setManufacturerAndModel("Espressif", "ESP32C6-SensorNode");
  zbTempSensor.setMinMaxValue(-40, 125);
  zbTempSensor.setTolerance(0.5);

  zbLight.setManufacturerAndModel("Espressif", "ESP32C6-SensorNode");
  zbLight.onLightChange(setLED);

  Zigbee.addEndpoint(&zbTempSensor);
  Zigbee.addEndpoint(&zbLight);

  Serial.println("Starting Zigbee stack on ESP32-C6...");
  if (!Zigbee.begin()) {
    Serial.println("Failed to start Zigbee! Restarting...");
    ESP.restart();
  }
  Serial.println("Searching for Zigbee coordinator network (enable Permit join in Zigbee2MQTT)...");
  while (!Zigbee.connected()) {
    Serial.print(".");
    delay(500);
  }
  Serial.println("\nConnected to Zigbee network!");
  zbTempSensor.setReporting(1, 60, 0.1);  // min 1 s, max 60 s, delta 0.1 C
}

void loop() {
  // Factory reset: hold BOOT > 3 s
  if (digitalRead(BUTTON_PIN) == LOW) {
    delay(100);
    unsigned long start = millis();
    while (digitalRead(BUTTON_PIN) == LOW) {
      delay(50);
      if (millis() - start > 3000) {
        Serial.println("Clearing Zigbee configuration and rebooting...");
        delay(1000);
        Zigbee.factoryReset();
      }
    }
  }

  // Uplink: chip temperature every 5 s
  static unsigned long lastSend = 0;
  if (millis() - lastSend > 5000) {
    lastSend = millis();
    float t = temperatureRead();
    zbTempSensor.setTemperature(t);
    zbTempSensor.report();
    Serial.printf("Published uplink value to host: %.2f\n", t);
  }
}
