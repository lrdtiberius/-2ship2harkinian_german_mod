#!/usr/bin/env python3
from __future__ import annotations

import argparse
import collections
import hashlib
import re
import struct
import zipfile
from pathlib import Path

DMADATA_OFFSET = 0x1A650
PAL_SHA1 = "c04599cdafee1c84a7af9a71df68f139179ada84"

LANGS = {
    "en": {"table": 0xC66000, "messages": 0xAA5000},
    "de": {"table": 0xC6F000, "messages": 0xB0F000},
}

COMMAND_ARGC = {
    0x0A: 1, 0x14: 1,
    0x1B: 2, 0x1C: 2, 0x1D: 2, 0x1E: 2, 0x1F: 2,
}
CONTROL_BYTES = set(range(0x00, 0x20)) | set(range(0xB0, 0x100))

CHARMAP = {
    0x80:"À",0x81:"Á",0x82:"Â",0x83:"Ä",0x84:"Ç",0x85:"È",0x86:"É",0x87:"Ê",
    0x88:"Ë",0x89:"Ì",0x8A:"Í",0x8B:"Î",0x8C:"Ï",0x8D:"Ñ",0x8E:"Ò",0x8F:"Ó",
    0x90:"Ô",0x91:"Ö",0x92:"Ù",0x93:"Ú",0x94:"Û",0x95:"Ü",0x96:"ß",0x97:"à",
    0x98:"á",0x99:"â",0x9A:"ä",0x9B:"ç",0x9C:"è",0x9D:"é",0x9E:"ê",0x9F:"ë",
    0xA0:"ì",0xA1:"í",0xA2:"î",0xA3:"ï",0xA4:"ñ",0xA5:"ò",0xA6:"ó",0xA7:"ô",
    0xA8:"ö",0xA9:"ù",0xAA:"ú",0xAB:"û",0xAC:"ü",0xAD:"¡",0xAE:"¿",0xAF:"ª",
}
CHAR_TO_BYTE = {value: key for key, value in CHARMAP.items()}

MANUAL = {
    0x0132: "Mamas Haus",
    0x061C: "Tz! Arbeitet Brac heute Nacht? Ob das wohl fertig wird?",
    0x061F: "Tz, tz, Brac... Ob das wohl reichen wird?",
    0x0622: "Tz! Ich wusste es... Langsam glaube ich, dass dieser Auftrag unmöglich ist.",
    0x0849: "Hast du eine alte Hexe namens Koume gesehen, die genauso aussieht wie ich? "
            "Sie ist noch nicht vom Sammeln der Heilkräuter zurückgekehrt...",
}

def yaz0_decompress(data: bytes) -> bytes:
    if data[:4] != b"Yaz0":
        raise ValueError("Ungültiger Yaz0-Block")
    out_size = struct.unpack_from(">I", data, 4)[0]
    src = 16
    code = 0
    bits = 0
    out = bytearray()
    while len(out) < out_size:
        if bits == 0:
            code = data[src]
            src += 1
            bits = 8
        if code & 0x80:
            out.append(data[src])
            src += 1
        else:
            b1, b2 = data[src], data[src + 1]
            src += 2
            distance = ((b1 & 0x0F) << 8) | b2
            copy_pos = len(out) - distance - 1
            length = b1 >> 4
            if length == 0:
                length = data[src] + 0x12
                src += 1
            else:
                length += 2
            for _ in range(length):
                out.append(out[copy_pos])
                copy_pos += 1
                if len(out) >= out_size:
                    break
        code = (code << 1) & 0xFF
        bits -= 1
    return bytes(out)

def decompress_rom(rom: bytes) -> bytes:
    entries = []
    pos = DMADATA_OFFSET
    while True:
        entry = struct.unpack_from(">4I", rom, pos)
        if entry == (0, 0, 0, 0):
            break
        entries.append(entry)
        pos += 16

    output_size = max(vend for vstart, vend, pstart, pend in entries if vend < 0x10000000)
    output = bytearray(output_size)

    for vstart, vend, pstart, pend in entries:
        if pstart == 0xFFFFFFFF:
            continue
        expected = vend - vstart
        chunk = rom[pstart:pstart + expected] if pend == 0 else yaz0_decompress(rom[pstart:pend])
        if len(chunk) != expected:
            raise ValueError(f"ROM-Dateigröße stimmt bei VROM 0x{vstart:X} nicht")
        output[vstart:vend] = chunk

    return bytes(output)

def read_table(data: bytes, table_offset: int) -> list[tuple[int, int, int]]:
    rows = []
    pos = table_offset
    while True:
        message_id = struct.unpack_from(">H", data, pos)[0]
        if message_id == 0xFFFF:
            break
        type_pos = data[pos + 2]
        text_offset = struct.unpack_from(">I", data, pos + 4)[0] & 0xFFFFFF
        rows.append((message_id, type_pos, text_offset))
        pos += 8
    return rows

def read_pal_message(data: bytes, absolute_offset: int) -> tuple[dict[str, int], bytes]:
    settings = struct.unpack_from(">H", data, absolute_offset)[0]
    icon = data[absolute_offset + 2]
    next_id, cost1, cost2, padding = struct.unpack_from(">HHHH", data, absolute_offset + 3)
    pos = absolute_offset + 11
    body = bytearray()
    while pos < len(data):
        value = data[pos]
        body.append(value)
        pos += 1
        if value == 0xBF:
            break
    return {
        "settings": settings,
        "icon": icon,
        "next_id": next_id,
        "cost1": cost1,
        "cost2": cost2,
        "padding": padding,
    }, bytes(body)

def plain_text(raw: bytes) -> str:
    output = []
    pos = 0
    while pos < len(raw):
        value = raw[pos]
        if value in CONTROL_BYTES:
            argc = COMMAND_ARGC.get(value, 0)
            pos += 1 + argc
            continue
        if value in CHARMAP:
            output.append(CHARMAP[value])
        elif 0x20 <= value <= 0x7E:
            output.append(chr(value))
        pos += 1
    return re.sub(r"\s+", " ", "".join(output)).strip().lower()

def encode_manual(message_id: int) -> bytes:
    text = MANUAL[message_id]
    raw = bytearray()
    for char in text:
        if char in CHAR_TO_BYTE:
            raw.append(CHAR_TO_BYTE[char])
        elif 0x20 <= ord(char) <= 0x7E:
            raw.append(ord(char))
        else:
            raise ValueError(f"Nicht unterstütztes Zeichen in manuellem Text: {char!r}")
    raw.append(0xBF)
    return bytes(raw)

def parse_textmm(blob: bytes) -> tuple[bytes, list[dict[str, object]]]:
    if len(blob) < 0x44 or blob[4:8] != b"MXTO":
        raise ValueError("Die mm.o2r enthält keine erwartete TextMM-Ressource")

    header = blob[:0x40]
    pos = 0x40
    count = struct.unpack_from("<I", blob, pos)[0]
    pos += 4
    messages = []

    for _ in range(count):
        message_id, textbox_type, textbox_y, icon, next_id, cost1, cost2, length = \
            struct.unpack_from("<HBBHHHHI", blob, pos)
        pos += 16
        raw = blob[pos:pos + length]
        pos += length
        messages.append({
            "id": message_id,
            "textbox_type": textbox_type,
            "textbox_y": textbox_y,
            "icon": icon,
            "next_id": next_id,
            "cost1": cost1,
            "cost2": cost2,
            "raw": raw,
            "plain": plain_text(raw),
        })

    return header, messages

def build_textmm(header: bytes, messages: list[dict[str, object]]) -> bytes:
    output = bytearray(header)
    output += struct.pack("<I", len(messages))
    for message in messages:
        raw = message["raw"]
        output += struct.pack(
            "<HBBHHHHI",
            message["id"],
            message["textbox_type"],
            message["textbox_y"],
            message["icon"],
            message["next_id"],
            message["cost1"],
            message["cost2"],
            len(raw),
        )
        output += raw
    return bytes(output)

def main() -> int:
    parser = argparse.ArgumentParser(
        description="Erzeugt message_data_static_de.bin lokal aus eigener PAL-ROM und eigener mm.o2r."
    )
    parser.add_argument("pal_rom", type=Path)
    parser.add_argument("mm_o2r", type=Path)
    parser.add_argument("-o", "--output", type=Path, default=Path("message_data_static_de.bin"))
    args = parser.parse_args()

    rom = args.pal_rom.read_bytes()
    sha1 = hashlib.sha1(rom).hexdigest()
    if sha1 != PAL_SHA1:
        raise SystemExit(
            "Die PAL-ROM wird nicht unterstützt.\n"
            f"Erwarteter SHA-1: {PAL_SHA1}\n"
            f"Gefundener SHA-1:  {sha1}"
        )

    decompressed = decompress_rom(rom)

    pal_en = {}
    for message_id, type_pos, text_offset in read_table(decompressed, LANGS["en"]["table"]):
        _, raw = read_pal_message(decompressed, LANGS["en"]["messages"] + text_offset)
        pal_en[message_id] = {"raw": raw, "plain": plain_text(raw)}

    pal_de = {}
    for message_id, type_pos, text_offset in read_table(decompressed, LANGS["de"]["table"]):
        _, raw = read_pal_message(decompressed, LANGS["de"]["messages"] + text_offset)
        pal_de[message_id] = {"raw": raw, "plain": plain_text(raw)}

    resource_name = "text/message_data_static/message_data_static"
    with zipfile.ZipFile(args.mm_o2r) as archive:
        source_blob = archive.read(resource_name)

    header, us_messages = parse_textmm(source_blob)

    english_plain_to_ids = collections.defaultdict(list)
    for message_id, record in pal_en.items():
        english_plain_to_ids[record["plain"]].append(message_id)

    imported = 0
    manual = 0
    fallback = 0

    for message in us_messages:
        message_id = message["id"]
        german_raw = None

        same_en = pal_en.get(message_id)
        same_de = pal_de.get(message_id)

        if same_en and same_de and same_en["plain"] == message["plain"]:
            german_raw = same_de["raw"]
        else:
            exact_ids = english_plain_to_ids.get(message["plain"], [])
            if len(exact_ids) == 1 and exact_ids[0] in pal_de:
                german_raw = pal_de[exact_ids[0]]
                german_raw = german_raw["raw"]
            elif same_de:
                german_raw = same_de["raw"]

        if german_raw is not None:
            message["raw"] = german_raw
            imported += 1
        elif message_id in MANUAL:
            message["raw"] = encode_manual(message_id)
            manual += 1
        else:
            fallback += 1

    result = build_textmm(header, us_messages)
    args.output.write_bytes(result)

    print(f"ROM geprüft: {sha1}")
    print(f"Nachrichten insgesamt: {len(us_messages)}")
    print(f"Offizielle deutsche PAL-Texte: {imported}")
    print(f"Manuell ergänzte Texte: {manual}")
    print(f"Technische/englische Fallbacks: {fallback}")
    print(f"Erzeugt: {args.output.resolve()}")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
