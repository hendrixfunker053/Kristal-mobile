# Uso: python apk_mod.py base.apk game.love salida.apk "Nombre"
# Mete el juego en el APK de LÖVE y le cambia el nombre y el icono.
import io, struct, sys, zipfile

def set_label(data, name, package=None):
    """Cambia el nombre en el AndroidManifest.xml binario."""
    pool = 8
    kind, head, size, count, styles, flags, start, _ = struct.unpack_from("<HHIIIIII", data, pool)
    assert kind == 1 and styles == 0, "manifest inesperado"
    utf8 = bool(flags & 0x100)

    def length(pos):
        if utf8:
            n = data[pos]
            if n & 0x80:
                return ((n & 0x7F) << 8) | data[pos + 1], pos + 2
            return n, pos + 1
        n = struct.unpack_from("<H", data, pos)[0]
        if n & 0x8000:
            return ((n & 0x7FFF) << 16) | struct.unpack_from("<H", data, pos + 2)[0], pos + 4
        return n, pos + 2

    strings = []
    for i in range(count):
        pos = pool + start + struct.unpack_from("<I", data, pool + head + 4 * i)[0]
        n, pos = length(pos)
        if utf8:
            n, pos = length(pos)
            strings.append(data[pos:pos + n].decode("utf-8", "replace"))
        else:
            strings.append(data[pos:pos + 2 * n].decode("utf-16-le"))

    found = [i for i, s in enumerate(strings) if s.startswith("LÖVE") and "Android" in s]
    if not found:
        sys.exit("No encontre el nombre en el manifest: %r" % strings)
    for i in found:
        strings[i] = name
    if package:  # otro id de app, para no reemplazar al juego ya instalado
        old = next(p for p in ("org.love2d.android.embed", "org.love2d.android") if p in strings)
        classes = ("Activity", "Service", "Receiver", "Provider", "Application")
        for i, s in enumerate(strings):
            if s == old or (s.startswith(old + ".") and not s.endswith(classes)):
                strings[i] = package + s[len(old):]

    def enc_len(n):
        return bytes([0x80 | (n >> 8), n & 0xFF]) if n > 0x7F else bytes([n])

    offsets, blob = [], bytearray()
    for s in strings:
        offsets.append(len(blob))
        if utf8:
            raw = s.encode("utf-8")
            blob += enc_len(len(s.encode("utf-16-le")) // 2) + enc_len(len(raw)) + raw + b"\0"
        else:
            raw = s.encode("utf-16-le")
            blob += struct.pack("<H", len(raw) // 2) + raw + b"\0\0"
    blob += b"\0" * (-len(blob) % 4)

    start = head + 4 * count
    new_pool = struct.pack("<HHIIIIII", 1, head, start + len(blob), count, 0, flags, start, 0)
    new_pool += b"\0" * (head - 28) + struct.pack("<%dI" % count, *offsets) + bytes(blob)
    out = data[:pool] + new_pool + data[pool + size:]
    return out[:4] + struct.pack("<I", len(out)) + out[8:]

def add_provider(data, cls, authority, label):
    """Declara un proveedor de documentos dentro de <application>."""
    NONE = 0xFFFFFFFF
    chunks, pos = [], 8
    while pos < len(data):
        size = struct.unpack_from("<I", data, pos + 4)[0]
        chunks.append(bytearray(data[pos:pos + size]))
        pos += size
    pool = chunks[0]
    head, _, count, _, flags, start = struct.unpack_from("<HIIIII", pool, 2)
    utf8 = bool(flags & 0x100)
    strings = []
    for i in range(count):
        p = start + struct.unpack_from("<I", pool, head + 4 * i)[0]
        if utf8:
            p += 2 if pool[p] & 0x80 else 1
            n = pool[p]
            if n & 0x80:
                n, p = ((n & 0x7F) << 8) | pool[p + 1], p + 1
            strings.append(pool[p + 1:p + 1 + n].decode("utf-8", "replace"))
        else:
            n, p = struct.unpack_from("<H", pool, p)[0], p + 2
            if n & 0x8000:
                n, p = ((n & 0x7FFF) << 16) | struct.unpack_from("<H", pool, p)[0], p + 2
            strings.append(pool[p:p + 2 * n].decode("utf-16-le"))

    resmap = next(c for c in chunks if struct.unpack_from("<H", c)[0] == 0x0180)
    ids = list(struct.unpack_from("<%dI" % ((len(resmap) - 8) // 4), resmap, 8))
    wanted = [("label", 0x01010001), ("name", 0x01010003), ("permission", 0x01010006),
              ("exported", 0x01010010), ("authorities", 0x01010018),
              ("grantUriPermissions", 0x0101001B)]
    missing = [(n, r) for n, r in wanted if r not in ids]
    first, extra = len(ids), len(missing)

    # hacer sitio a los nombres de atributo nuevos y corregir las referencias
    def fix(c, at):
        v = struct.unpack_from("<I", c, at)[0]
        if v != NONE and v >= first:
            struct.pack_into("<I", c, at, v + extra)

    for c in chunks[1:]:
        kind = struct.unpack_from("<H", c)[0]
        if kind not in (0x100, 0x101, 0x102, 0x103, 0x104):
            continue
        fix(c, 12)
        fix(c, 16)
        if kind != 0x104:
            fix(c, 20)
        elif c[23] == 3:
            fix(c, 24)
        if kind == 0x102:
            a_start, a_size, a_count = struct.unpack_from("<HHH", c, 24)
            for i in range(a_count):
                at = 16 + a_start + i * a_size
                for off in (0, 4, 8):
                    fix(c, at + off)
                if c[at + 15] == 3:
                    fix(c, at + 16)
    strings[first:first] = [n for n, _ in missing]
    ids += [r for _, r in missing]

    def s(text):
        for i in range(len(ids), len(strings)):
            if strings[i] == text:
                return i
        strings.append(text)
        return len(strings) - 1

    android = s("http://schemas.android.com/apk/res/android")
    attr = {n: ids.index(r) for n, r in wanted}

    def start_tag(name, attrs):
        body = b""
        for key, value in sorted(attrs, key=lambda a: dict(wanted)[a[0]]):
            if value is True:
                body += struct.pack("<IIIHBBI", android, attr[key], NONE, 8, 0, 0x12, NONE)
            else:
                v = s(value)
                body += struct.pack("<IIIHBBI", android, attr[key], v, 8, 0, 3, v)
        return bytearray(struct.pack("<HHIIIIIHHHHHH", 0x102, 16, 36 + len(body), 0, NONE,
                                     NONE, s(name), 20, 20, len(attrs), 0, 0, 0) + body)

    def end_tag(name):
        return bytearray(struct.pack("<HHIIIII", 0x103, 16, 24, 0, NONE, NONE, s(name)))

    tags = [
        start_tag("provider", [("label", label), ("name", cls), ("authorities", authority),
                               ("permission", "android.permission.MANAGE_DOCUMENTS"),
                               ("exported", True), ("grantUriPermissions", True)]),
        start_tag("intent-filter", []),
        start_tag("action", [("name", "android.content.action.DOCUMENTS_PROVIDER")]),
        end_tag("action"), end_tag("intent-filter"), end_tag("provider"),
    ]
    app = s("application")
    where = next(i for i, c in enumerate(chunks)
                 if struct.unpack_from("<H", c)[0] == 0x103
                 and struct.unpack_from("<I", c, 20)[0] == app)
    chunks[where:where] = tags

    def enc_len(n):
        return bytes([0x80 | (n >> 8), n & 0xFF]) if n > 0x7F else bytes([n])

    offsets, blob = [], bytearray()
    for text in strings:
        offsets.append(len(blob))
        if utf8:
            raw = text.encode("utf-8")
            blob += enc_len(len(text.encode("utf-16-le")) // 2) + enc_len(len(raw)) + raw + b"\0"
        else:
            raw = text.encode("utf-16-le")
            blob += struct.pack("<H", len(raw) // 2) + raw + b"\0\0"
    blob += b"\0" * (-len(blob) % 4)
    begin = 28 + 4 * len(strings)
    chunks[0] = (struct.pack("<HHIIIIII", 1, 28, begin + len(blob), len(strings), 0,
                             flags & 0x100, begin, 0)
                 + struct.pack("<%dI" % len(offsets), *offsets) + bytes(blob))
    resmap[:] = struct.pack("<HHI%dI" % len(ids), 0x0180, 8, 8 + 4 * len(ids), *ids)
    body = b"".join(bytes(c) for c in chunks)
    return data[:4] + struct.pack("<I", 8 + len(body)) + body

def is_icon_size(png):
    if png[:8] != b"\x89PNG\r\n\x1a\n":
        return False
    w, h = struct.unpack(">II", png[16:24])
    return w == h and w in (48, 72, 96, 144, 192)

def main(base, love, out, name, package=None, dex=None):
    game = open(love, "rb").read()
    icon = zipfile.ZipFile(io.BytesIO(game)).read("icon.png")
    src = zipfile.ZipFile(base)
    pngs = [n for n in src.namelist()
            if n.startswith("res/") and n.endswith(".png") and not n.endswith(".9.png")]
    icons = [n for n in pngs if n.endswith("/love.png")]
    if not icons:
        icons = [n for n in pngs if is_icon_size(src.read(n))]
    print("Iconos cambiados:", len(icons))
    with zipfile.ZipFile(out, "w") as dst:
        for info in src.infolist():
            n = info.filename
            if n == "assets/game.love" or (n.startswith("META-INF/") and
                    n.endswith((".SF", ".RSA", ".DSA", ".EC", "MANIFEST.MF"))):
                continue
            data = src.read(info)
            if n == "AndroidManifest.xml":
                data = set_label(data, name, package)
                if dex:
                    data = add_provider(data, "org.kristal.port.ModsProvider",
                                        package + ".documents", name)
            elif n in icons:
                data = icon
            dst.writestr(info, data)
        dst.writestr("assets/game.love", game, compress_type=zipfile.ZIP_STORED)
        if dex:
            n = 2
            while "classes%d.dex" % n in src.namelist():
                n += 1
            dst.write(dex, "classes%d.dex" % n, compress_type=zipfile.ZIP_DEFLATED)
    print("Nombre:", name)

if __name__ == "__main__":
    main(*sys.argv[1:7])
