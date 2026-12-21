"""Guard the release-only exclusion. Fail closed on missing R8 evidence or new JNI references."""
import sys
import zipfile
from pathlib import Path

PREFIX = "androidx.datastore.core."
BRIDGES = ("NativeSharedCounter", "SharedCounter", "MultiProcessCoordinator")
LIB = "libdatastore_shared_counter.so"


def verify(bundle, usage):
    discarded = set(usage.splitlines())
    for bridge in BRIDGES:
        if PREFIX + bridge not in discarded:
            raise ValueError(f"R8 did not confirm removal of {bridge}. Recheck the JNI exclusion.")
    dex = [n for n in bundle.namelist() if n.endswith(".dex")]
    if not dex:
        raise ValueError("Missing optimized DEX")
    for name in dex:
        data = bundle.read(name)
        for token in (*BRIDGES, "datastore_shared_counter", "nativeCreateSharedCounter"):
            if token.encode() in data:
                raise ValueError(f"{name} still references {token}. Restore DataStore JNI and review.")
    if any(n.rsplit("/", 1)[-1] == LIB for n in bundle.namelist()):
        raise ValueError("Stripped DataStore counter still packaged")
    print("Verified R8 removal, no JNI counter references and no packaged counter libraries.")


if __name__ == "__main__":
    with zipfile.ZipFile(sys.argv[1]) as bundle:
        verify(bundle, Path(sys.argv[2]).read_text(encoding="utf-8"))
