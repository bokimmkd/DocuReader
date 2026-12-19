"""Insert the Android Firebase client resource locally before signing the CI bundle."""
import json
import re
import sys
import zipfile
from pathlib import Path

def configure(config, source, output):
    spec = json.loads(Path(config).read_text())
    app_id = "1:594201606639:android:6c9cab51845de086509e1a"
    clients = [c for c in spec["client"] if c["client_info"]["android_client_info"]["package_name"] == "com.blw.wreader"
               and c["client_info"]["mobilesdk_app_id"] == app_id]
    if len(clients) != 1 or spec["project_info"]["project_id"] != "w-reader-307e0":
        raise ValueError("Wrong Android project")
    key = clients[0]["api_key"][0]["current_key"].encode("ascii")
    marker = b"WREADER_LOCAL_FIREBASE_CLIENT".ljust(39, b"_")
    if not re.fullmatch(rb"AIza[\w-]{35}", key) or len(key) != len(marker):
        raise ValueError("Invalid Android client key")
    table = "base/resources.pb"
    with zipfile.ZipFile(source) as src:
        data = src.read(table)
        if data.count(marker) != 1 or app_id.encode() not in data:
            raise ValueError("Unexpected resource table")
        if any(i.upper().endswith((".RSA", ".DSA", ".SF")) and i.startswith("META-INF/") for i in src.namelist()):
            raise ValueError("Use an unsigned input")
        # Same UTF-8 byte length, preserving all protobuf field offsets.
        with zipfile.ZipFile(output, "x") as dst:
            for entry in src.infolist():
                dst.writestr(entry, data.replace(marker, key) if entry.filename == table else src.read(entry))
    with zipfile.ZipFile(source) as src, zipfile.ZipFile(output) as dst:
        if src.namelist() != dst.namelist() or dst.testzip() or dst.read(table).replace(key,marker) != data:
            raise ValueError("Bundle verification failed")
        for name in src.namelist():
            if name != table and src.read(name) != dst.read(name):
                raise ValueError("Unexpected bundle change")

if __name__ == "__main__":
    configure(*sys.argv[1:])
