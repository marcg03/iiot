"""Flask logger: receives POST /uid {"uid": "A3FA1F2D"}, logs time, UID hex and numeric value."""
import csv
import socket
from datetime import datetime
from pathlib import Path

from flask import Flask, jsonify, request

LOG = Path("uids.csv")
app = Flask(__name__)


@app.post("/uid")
def uid():
    data = request.get_json(silent=True) or {}
    uid_hex = str(data.get("uid", "")).upper()
    try:
        value = int(uid_hex, 16)
    except ValueError:
        return jsonify(error="uid must be hex"), 400
    ts = datetime.now().isoformat(timespec="seconds")
    print(f"{ts}  UID={uid_hex}  dec={value}", flush=True)
    new = not LOG.exists()
    with LOG.open("a", newline="") as f:
        w = csv.writer(f)
        if new:
            w.writerow(["time", "uid_hex", "uid_dec"])
        w.writerow([ts, uid_hex, value])
    return jsonify(ok=True, uid=uid_hex, dec=value)


def lan_ip():
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.connect(("10.255.255.255", 1))
        return s.getsockname()[0]
    except OSError:
        return "127.0.0.1"
    finally:
        s.close()


if __name__ == "__main__":
    print(f'Put this in secrets.h:  #define SERVER_URL "http://{lan_ip()}:5000/uid"')
    app.run(host="0.0.0.0", port=5000)
