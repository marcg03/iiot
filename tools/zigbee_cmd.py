"""Send ON/OFF to the ESP32 Zigbee light via Zigbee2MQTT: zigbee-cmd ON [friendly_name].

Finds the device (model ESP32C6-SensorNode) and its writable on/off property from the
retained zigbee2mqtt/bridge/devices message, then publishes to zigbee2mqtt/<name>/set.
"""
import json
import sys

import paho.mqtt.publish as publish
import paho.mqtt.subscribe as subscribe

if len(sys.argv) < 2 or sys.argv[1].upper() not in ("ON", "OFF"):
    sys.exit("usage: zigbee-cmd ON|OFF [friendly_name]")
state = sys.argv[1].upper()

msg = subscribe.simple("zigbee2mqtt/bridge/devices", hostname="localhost")
devices = json.loads(msg.payload)


def state_props(exposes):
    for e in exposes or []:
        if e.get("name") == "state" and e.get("access", 0) & 2:
            yield e["property"]
        yield from state_props(e.get("features"))


name = sys.argv[2] if len(sys.argv) > 2 else None
for d in devices:
    if (name and d.get("friendly_name") == name) or (
        not name and d.get("model_id") == "ESP32C6-SensorNode"
    ):
        props = list(state_props((d.get("definition") or {}).get("exposes")))
        prop = props[0] if props else "state"
        topic = f"zigbee2mqtt/{d['friendly_name']}/set"
        publish.single(topic, json.dumps({prop: state}), hostname="localhost")
        print(f"published {{\"{prop}\": \"{state}\"}} -> {topic}")
        break
else:
    sys.exit("ESP32 not found in Zigbee2MQTT devices: has it joined? (see http://localhost:8080)")
