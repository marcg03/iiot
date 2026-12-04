"""Log every MQTT message from the ESP32 (Wi-Fi) and Zigbee2MQTT devices, with a timestamp."""
import sys
from datetime import datetime

import paho.mqtt.client as mqtt

HOST = sys.argv[1] if len(sys.argv) > 1 else "localhost"
TOPICS = ["esp32c6/#", "zigbee2mqtt/+"]


def on_connect(client, userdata, flags, rc, props=None):
    print(f"connected to {HOST}:1883 (rc={rc}), subscribed to {', '.join(TOPICS)}", flush=True)
    for t in TOPICS:
        client.subscribe(t)


def on_message(client, userdata, msg):
    ts = datetime.now().isoformat(timespec="seconds")
    print(f"{ts} [{msg.topic}] {msg.payload.decode('utf-8', 'replace')}", flush=True)


c = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2)
c.on_connect = on_connect
c.on_message = on_message
c.connect(HOST, 1883, 60)
c.loop_forever()
