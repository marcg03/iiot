// Step 4: HTTP server on port 80. "/" HTML page, "/status" JSON, "/led?state=ON|OFF".
#include <WiFi.h>
#include <WebServer.h>
#include "secrets.h"

#define LED_PIN RGB_BUILTIN

WebServer server(80);
bool ledOn = false;

void setLed(bool on);
void handleRoot();
void handleStatus();
void handleLed();

void setLed(bool on) {
  ledOn = on;
  digitalWrite(LED_PIN, on ? HIGH : LOW);
}

void handleRoot() {
  String html =
    "<!DOCTYPE html><html><head><meta name='viewport' content='width=device-width'>"
    "<meta http-equiv='refresh' content='5'><title>ESP32-C6</title></head><body>"
    "<h1>ESP32-C6</h1><p>Temperature: " + String(temperatureRead(), 2) + " &deg;C</p>"
    "<p>LED: " + String(ledOn ? "ON" : "OFF") + "</p>"
    "<p><a href='/led?state=ON'>Turn ON</a> | <a href='/led?state=OFF'>Turn OFF</a></p>"
    "<p><a href='/status'>/status</a></p></body></html>";
  server.send(200, "text/html", html);
}

void handleStatus() {
  char json[96];
  snprintf(json, sizeof json, "{\"temp_c\":%.2f,\"led\":\"%s\",\"uptime_s\":%lu}",
           temperatureRead(), ledOn ? "ON" : "OFF", (unsigned long)(millis() / 1000));
  server.send(200, "application/json", json);
}

void handleLed() {
  String s = server.arg("state");
  s.toUpperCase();
  if (s != "ON" && s != "OFF") {
    server.send(400, "application/json", "{\"error\":\"state must be ON or OFF\"}");
    return;
  }
  setLed(s == "ON");
  Serial.printf("[HTTP] %s /led -> %s\n", server.method() == HTTP_POST ? "POST" : "GET", s.c_str());
  if (server.hasHeader("Accept") && server.header("Accept").indexOf("text/html") >= 0) {
    server.sendHeader("Location", "/");
    server.send(303);
  } else {
    handleStatus();
  }
}

void setup() {
  Serial.begin(115200);
  delay(500);
  pinMode(LED_PIN, OUTPUT);
  setLed(false);
  WiFi.mode(WIFI_STA);
  WiFi.begin(WIFI_SSID, WIFI_PASSWORD);
  Serial.printf("Wi-Fi: connecting to %s", WIFI_SSID);
  while (WiFi.status() != WL_CONNECTED) {
    delay(500);
    Serial.print('.');
  }
  Serial.printf("\nOpen http://%s/\n", WiFi.localIP().toString().c_str());

  const char *headers[] = {"Accept"};
  server.collectHeaders(headers, 1);
  server.on("/", handleRoot);
  server.on("/status", handleStatus);
  server.on("/led", handleLed);  // GET or POST
  server.begin();
}

void loop() {
  server.handleClient();
}
