"""Extract the application's own icon from the user's EXE, as ICO and portable RGBA PNG."""
from __future__ import annotations
import os
from pathlib import Path
import struct
import sys
import zlib
import pefile


def resource_icons(exe: Path):
    pe = pefile.PE(str(exe))
    resources = {}
    for kind in pe.DIRECTORY_ENTRY_RESOURCE.entries:
        if kind.id not in [3, 14]:
            continue
        for entry in kind.directory.entries:
            value = entry.directory.entries[0].data.struct
            resources[(kind.id, entry.id)] = pe.get_data(value.OffsetToData, value.Size)
    groups = sorted((key[1], data) for key, data in resources.items() if key[0] == 14)
    if not groups:
        raise ValueError("Die EXE enthält kein Anwendungssymbol.")
    group = groups[0][1]
    count = struct.unpack_from("<H", group, 4)[0]
    entries = [struct.unpack_from("<BBBBHHIH", group, 6 + i * 14) for i in range(count)]
    images = [resources[(3, entry[-1])] for entry in entries]
    ico = bytearray(struct.pack("<HHH", 0, 1, count))
    offset = 6 + count * 16
    for entry, data in zip(entries, images):
        ico.extend(struct.pack("<BBBBHHII", *entry[:6], len(data), offset))
        offset += len(data)
    for data in images:
        ico.extend(data)
    chosen = max(range(count), key=lambda i: ((entries[i][0] or 256) * (entries[i][1] or 256), entries[i][5]))
    return bytes(ico), images[chosen]


def decode_dib_rgba(data: bytes) -> tuple[int, int, bytearray]:
    """Decode an uncompressed Windows ICO DIB (1/4/8/24/32 bpp) to top-down RGBA bytes."""
    if data.startswith(b"\x89PNG\r\n\x1a\n"):
        raise ValueError("PNG ICO entry passed to DIB decoder")
    header, width, double_height, planes, bits, compression = struct.unpack_from("<IiiHHI", data)
    if header < 40 or planes != 1 or compression != 0 or bits not in [1, 4, 8, 24, 32]:
        raise ValueError("Unbekanntes Icon-Bitmapformat")
    height = abs(double_height) // 2
    colors = struct.unpack_from("<I", data, 32)[0]
    palette_size = colors or (1 << bits if bits <= 8 else 0)
    palette = [data[header + i * 4:header + i * 4 + 4] for i in range(palette_size)]
    start = header + palette_size * 4
    stride = ((width * bits + 31) // 32) * 4
    mask_start = start + stride * height
    mask_stride = ((width + 31) // 32) * 4
    alpha_present = bits == 32 and any(data[start + y * stride + x * 4 + 3] for y in range(height) for x in range(width))
    rgba = bytearray()
    for y in range(height):
        sy = height - 1 - y if double_height > 0 else y
        for x in range(width):
            at = start + sy * stride
            if bits <= 8:
                shift = 8 - bits - (x * bits) % 8
                index = (data[at + x * bits // 8] >> shift) & ((1 << bits) - 1)
                b, g, r, _ = palette[index]
                alpha = 255
            else:
                at += x * (bits // 8)
                b, g, r = data[at:at + 3]
                alpha = data[at + 3] if alpha_present else 255
            mask_at = mask_start + sy * mask_stride + x // 8
            if mask_at < len(data) and data[mask_at] & (0x80 >> (x % 8)):
                alpha = 0
            rgba.extend((r, g, b, alpha))
    return width, height, rgba


def encode_png_rgba(width: int, height: int, rgba: bytes) -> bytes:
    rows = bytearray()
    row_bytes = width * 4
    for y in range(height):
        rows.append(0)
        rows.extend(rgba[y * row_bytes:(y + 1) * row_bytes])
    def chunk(kind: bytes, content: bytes) -> bytes:
        return struct.pack(">I", len(content)) + kind + content + struct.pack(">I", zlib.crc32(kind + content))
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b"")


def encode_dib_32(width: int, height: int, rgba: bytes) -> bytes:
    """Encode top-down RGBA bytes into a standard Windows 32-bit BGRA ICO DIB + 1bpp AND mask."""
    xor_size = width * height * 4
    mask_stride = ((width + 31) // 32) * 4
    and_size = mask_stride * height
    hdr = struct.pack("<IiiHHIIIIII", 40, width, height * 2, 1, 32, 0, xor_size + and_size, 0, 0, 0, 0)
    xor_bytes = bytearray(xor_size)
    and_bytes = bytearray(and_size)
    for y in range(height):
        sy = height - 1 - y
        for x in range(width):
            si = (sy * width + x) * 4
            r, g, b, a = rgba[si], rgba[si + 1], rgba[si + 2], rgba[si + 3]
            di = (y * width + x) * 4
            xor_bytes[di:di + 4] = bytes((b, g, r, a))
            if a < 128:
                and_bytes[y * mask_stride + (x >> 3)] |= (0x80 >> (x & 7))
    return hdr + xor_bytes + and_bytes


def scale_rgba_nearest(src_w: int, src_h: int, rgba: bytes, dst_w: int, dst_h: int) -> bytes:
    out = bytearray(dst_w * dst_h * 4)
    for y in range(dst_h):
        sy = min(src_h - 1, (y * src_h) // dst_h)
        for x in range(dst_w):
            sx = min(src_w - 1, (x * src_w) // dst_w)
            si = (sy * src_w + sx) * 4
            di = (y * dst_w + x) * 4
            out[di:di + 4] = rgba[si:si + 4]
    return bytes(out)


def build_windows_ico(src_w: int, src_h: int, rgba: bytes) -> bytes:
    """Build standard multi-size Windows ICO with uncompressed 32-bit DIBs for 16..128 + 256."""
    sizes = [16, 24, 32, 48, 64, 128]
    entries = []
    images = []
    for sz in sizes:
        scaled = rgba if (sz == src_w and sz == src_h) else scale_rgba_nearest(src_w, src_h, rgba, sz, sz)
        images.append((sz, encode_dib_32(sz, sz, scaled)))
    ico = bytearray(struct.pack("<HHH", 0, 1, len(images)))
    offset = 6 + len(images) * 16
    for sz, data in images:
        ico.extend(struct.pack("<BBBBHHII", sz & 0xFF, sz & 0xFF, 0, 0, 1, 32, len(data), offset))
        offset += len(data)
    for _, data in images:
        ico.extend(data)
    return bytes(ico)


def dib_png(data: bytes) -> bytes:
    if data.startswith(b"\x89PNG\r\n\x1a\n"):
        return data
    w, h, rgba = decode_dib_rgba(data)
    return encode_png_rgba(w, h, rgba)


def rebuild_from_ico(ico_path: Path, destination: Path) -> None:
    """Regenerate Windows-compatible DIB ICO + 128x128 PNG from an original multi-image ICO."""
    raw = ico_path.read_bytes()
    _, _, count = struct.unpack_from("<HHH", raw, 0)
    best = None
    best_score = (-1, -1)
    for i in range(count):
        w, h, _cc, _res, _pl, bpp, size, off = struct.unpack_from("<BBBBHHII", raw, 6 + i * 16)
        chunk = raw[off:off + size]
        if chunk.startswith(b"\x89PNG"):
            continue
        score = ((w or 256) * (h or 256), bpp)
        if score > best_score:
            best_score = score
            best = chunk
    if best is None:
        raise ValueError(f"No uncompressed DIB icon entry found in {ico_path}")
    w, h, rgba = decode_dib_rgba(best)
    destination.mkdir(parents=True, exist_ok=True)
    (destination / "application.ico").write_bytes(build_windows_ico(w, h, rgba))
    png_rgba = scale_rgba_nearest(w, h, rgba, 128, 128)
    (destination / "application.png").write_bytes(encode_png_rgba(128, 128, png_rgba))


def main():
    destination = Path(os.environ.get("EOR_DATA", str(Path(__file__).resolve().parents[1] / "game/data")))
    destination.mkdir(parents=True, exist_ok=True)
    src = Path(sys.argv[1])
    if src.suffix.lower() == ".ico":
        rebuild_from_ico(src, destination)
        print("Rebuilt Windows DIB application.ico and application.png from ICO")
        return
    ico, bitmap = resource_icons(src)
    w, h, rgba = decode_dib_rgba(bitmap)
    (destination / "application.ico").write_bytes(build_windows_ico(w, h, rgba))
    (destination / "application.png").write_bytes(encode_png_rgba(w, h, rgba))
    print("Original application icon extracted locally")


if __name__ == "__main__":
    main()
