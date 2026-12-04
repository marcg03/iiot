"""Send ON/OFF to the ESP32 over MQTT: mqtt-cmd ON"""
import sys

import paho.mqtt.publish as publish

TOPIC = "esp32c6/only/cmd"
if len(sys.argv) != 2 or sys.argv[1].upper() not in ("ON", "OFF"):
    sys.exit("usage: mqtt-cmd ON|OFF")
state = sys.argv[1].upper()
publish.single(TOPIC, state, hostname="localhost", port=1883)
print(f"published {state} -> {TOPIC}")
