"""Check the deployed service and the public-key signature. / 核对部署状态和清单公钥签名。"""
import base64
import datetime as dt
import http.client
import json
import socket
import ssl
import subprocess
import tempfile
from pathlib import Path

HOST = "translate.maker3dtech.com"
PUBLIC = Path(__file__).with_name("feed-public.txt")


def verify(blob):
    if len(blob) > 65536:
        raise ValueError("Oversized feed")
    record = json.loads(blob)
    payload = base64.b64decode(record["payload"], validate=True)
    signature = base64.b64decode(record["signature"], validate=True)
    with tempfile.NamedTemporaryFile() as tmp:
        tmp.write(signature)
        tmp.flush()
        subprocess.run(["openssl", "dgst", "-sha256", "-verify", PUBLIC, "-signature", tmp.name],
                       input=payload, stdout=subprocess.DEVNULL, check=True)
    return json.loads(payload)


def health():
    conn = http.client.HTTPConnection("127.0.0.1", 18759, timeout=6)
    conn.request("GET", "/health")
    if conn.getresponse().status != 204:
        raise RuntimeError("Counter offline")
    conn.close()
    ctx = ssl.create_default_context()
    with socket.create_connection(("127.0.0.1", 443), timeout=8) as sock:
        with ctx.wrap_socket(sock, server_hostname=HOST) as tls:
            expiry = ssl.cert_time_to_seconds(tls.getpeercert()["notAfter"])
    now = dt.datetime.now(dt.timezone.utc).timestamp()
    days = int((expiry - now) // 86400)
    if days < 14:
        raise RuntimeError("Certificate expires soon / 证书即将到期")
    result = subprocess.check_output(["curl", "-qfsS", "--max-time", "10", "--max-filesize", "65536",
                                      "--resolve", f"{HOST}:443:127.0.0.1", f"https://{HOST}/updates/v1.json"])
    feed = verify(result)
    if feed["schema"] != 1 or set(feed["packages"]) != {"mac", "windows", "android"}:
        raise ValueError("Invalid platform list")
    print(json.dumps(dict(certificate_days=days, version=feed["version"], counter="ok")))


if __name__ == "__main__":
    health()
