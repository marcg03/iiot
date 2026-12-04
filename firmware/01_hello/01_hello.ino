// Step 1: prove flashing + serial. Prints a counter and blinks the on-board RGB LED.
void setup() {
  Serial.begin(115200);
}

void loop() {
  static uint32_t n = 0;
  Serial.printf("hello from ESP32-C6 #%lu\n", (unsigned long)n++);
  rgbLedWrite(RGB_BUILTIN, n % 2 ? 0 : 32, n % 2 ? 32 : 0, 0);
  delay(1000);
}
