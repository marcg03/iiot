# Lab C2 subscriber, runs on the Raspberry Pi: connects out over TLS (8883) to the cloud broker
# and prints every message on the ESP32 topic. Public EMQX broker: no account, no password.
import json
import ssl
import sys
import time

import paho.mqtt.client as mqtt

BROKER = sys.argv[1] if len(sys.argv) > 1 else "broker.emqx.io"
PORT = 8883
TOPIC = "ai4ci/esp32/data"


def now():
    return time.strftime("%H:%M:%S")


def on_connect(client, userdata, flags, reason_code, properties=None):
    print(f"[{now()}] Connected to {BROKER}:{PORT} (rc={reason_code})", flush=True)
    client.subscribe(TOPIC, qos=1)
    print(f"[{now()}] Subscribed to '{TOPIC}'", flush=True)


def on_disconnect(client, userdata, disconnect_flags, reason_code, properties=None):
    print(f"[{now()}] Disconnected (rc={reason_code})", flush=True)


def on_message(client, userdata, msg):
    raw = msg.payload.decode("utf-8", errors="replace")
    try:
        print(f"[{now()}] {msg.topic} -> {json.loads(raw)}", flush=True)
    except json.JSONDecodeError:
        print(f"[{now()}] {msg.topic} -> {raw}", flush=True)


client = mqtt.Client(callback_api_version=mqtt.CallbackAPIVersion.VERSION2, client_id=f"rpi4-c2-{int(time.time())}")
client.tls_set(cert_reqs=ssl.CERT_REQUIRED, tls_version=ssl.PROTOCOL_TLS_CLIENT)
client.on_connect = on_connect
client.on_disconnect = on_disconnect
client.on_message = on_message
client.reconnect_delay_set(min_delay=1, max_delay=15)
client.connect(BROKER, PORT, keepalive=60)
client.loop_forever()
