"""Check a real optimized APK for the Room constructor needed at process startup.

No Android SDK or third-party Python packages are required. A green debug build
cannot catch R8 stripping; run this against the release artifact before shipping.
"""
import re
import struct
import sys
import zipfile
from pathlib import Path

DATABASE = "Landroidx/work/impl/WorkDatabase_Impl;"


def uleb(data, offset):
    value = shift = 0
    for _ in range(5):
        byte = data[offset]
        offset += 1
        value |= (byte & 0x7F) << shift
        if byte < 128:
            return value, offset
        shift += 7
    raise ValueError("Invalid DEX ULEB128")


def constructor_state(data):
    if not data.startswith(b"dex\n"):
        raise ValueError("Not a DEX file")
    strings_count, strings_off = struct.unpack_from("<II", data, 56)
    types_count, types_off = struct.unpack_from("<II", data, 64)
    _, protos_off = struct.unpack_from("<II", data, 72)
    _, methods_off = struct.unpack_from("<II", data, 88)
    classes_count, classes_off = struct.unpack_from("<II", data, 96)

    def string(index):
        if not 0 <= index < strings_count:
            raise ValueError("Invalid DEX string index")
        offset = struct.unpack_from("<I", data, strings_off + index * 4)[0]
        _, offset = uleb(data, offset)
        return data[offset:data.index(b"\0", offset)].decode("utf-8", errors="replace")

    def typename(index):
        if not 0 <= index < types_count:
            raise ValueError("Invalid DEX type index")
        return string(struct.unpack_from("<I", data, types_off + index * 4)[0])

    for i in range(classes_count):
        offset = classes_off + i * 32
        class_index = struct.unpack_from("<I", data, offset)[0]
        if typename(class_index) != DATABASE:
            continue
        offset = struct.unpack_from("<I", data, offset + 24)[0]
        if not offset:
            return False
        counts = []
        for _ in range(4):
            value, offset = uleb(data, offset)
            counts.append(value)
        for _ in range(counts[0] + counts[1]):
            _, offset = uleb(data, offset)
            _, offset = uleb(data, offset)
        method_index = 0
        for _ in range(counts[2]):
            delta, offset = uleb(data, offset)
            method_index += delta
            flags, offset = uleb(data, offset)
            code_off, offset = uleb(data, offset)
            _, proto_index, name_index = struct.unpack_from("<HHI", data, methods_off + method_index * 8)
            _, return_index, parameters_off = struct.unpack_from("<III", data, protos_off + proto_index * 12)
            no_parameters = not parameters_off or struct.unpack_from("<I", data, parameters_off)[0] == 0
            if string(name_index) == "<init>" and flags & 1 and code_off and no_parameters and typename(return_index) == "V":
                return True
        return False
    return None


def verify(path):
    with zipfile.ZipFile(path) as apk:
        for name in apk.namelist():
            if re.fullmatch(r"classes\d*\.dex", name):
                state = constructor_state(apk.read(name))
                if state is not None:
                    if state:
                        print(f"PASS {path.name}: WorkDatabase_Impl public no-arg constructor retained")
                        return
                    raise ValueError("WorkDatabase_Impl exists but its public no-arg constructor is missing")
    raise ValueError("WorkDatabase_Impl was removed from this APK")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        raise SystemExit("Usage: python verify_release_apk.py app-release.apk [...]")
    failed = False
    for argument in sys.argv[1:]:
        try:
            verify(Path(argument))
        except (ValueError, OSError, zipfile.BadZipFile, IndexError, struct.error) as error:
            print(f"FAIL {argument}: {error}", file=sys.stderr)
            failed = True
    raise SystemExit(1 if failed else 0)
