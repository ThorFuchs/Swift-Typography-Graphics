"""Small host-only HarfBuzz C-ABI adapter for horizontal LTR proof snapshots.
No Unicode layout, fallback, external font search or runtime Swift dependency.
"""
import ctypes as C
import ctypes.util
import os
import re
import unicodedata

PRESETS = {
    "sample.pangram.en": ("The quick brown fox jumps over the lazy dog.", "en", "Latn"),
    "sample.pangram.de": ("Victor jagt zwölf Boxkämpfer quer über den großen Sylter Deich.", "de", "Latn"),
    "sample.mixed-case": ("Aa Bb Gg Qq Rr", "en", "Latn"),
    "sample.confusables": ("Il1 O0 S5 B8", "en", "Latn"),
    "sample.financial": ("€ 12.345,67 · $ 890.50", "en", "Latn"),
    "sample.greek": ("ΑΒΓΔΩ αβγδω", "el", "Grek"),
    "sample.math-inline": ("± × ÷ ≠ ≤ ≥ ∞ ≈", "en", "Latn"),
    "sample.kerning": ("AV WA To Ta Yo", "en", "Latn"),
}

def resolve(sample):
    if sample["kind"] == "preset":
        text, lang, script = PRESETS[sample["value"]]
    elif sample["kind"] == "text":
        text, lang, script = sample["value"], "en", "Latn"
    else:
        raise ValueError("Invalid sample kind")
    lang, script = sample.get("language", lang), sample.get("script", script)
    ranges = [(32,126),(0xa0,0x24f),(0x300,0x3ff),(0x1e00,0x1fff),
              (0x2010,0x2027),(0x2030,0x205e),(0x2070,0x209f),(0x20a0,0x20cf),
              (0x2100,0x22ff),(0x2500,0x25ff)]
    if not 1 <= len(text.encode()) <= 512 or not re.fullmatch(r"[A-Za-z0-9-]{1,32}",lang) or script not in ("Latn","Grek"):
        raise ValueError("Invalid bounded shaping sample")
    if any(unicodedata.category(c) == "Cf" or not any(a <= ord(c) <= b for a,b in ranges) for c in text):
        raise ValueError("Unsupported LTR shaping scalar")
    return {"text":text,"language":lang,"script":script}

class Info(C.Structure):
    _fields_ = [(name,C.c_uint32) for name in ("codepoint","mask","cluster","var1","var2")]
class Position(C.Structure):
    _fields_ = [(name,C.c_int32) for name in ("x_advance","y_advance","x_offset","y_offset","var")]

class HarfBuzz:
    def __init__(self):
        path = os.environ.get("TYPOGRAPHY_HARFBUZZ_LIBRARY") or ctypes.util.find_library("harfbuzz")
        if not path: raise RuntimeError("HarfBuzz shared library required; set TYPOGRAPHY_HARFBUZZ_LIBRARY if not discoverable")
        self.lib = C.CDLL(path)
        v, u, i, s = C.c_void_p, C.c_uint, C.c_int, C.c_char_p
        signatures = {
            "hb_version_string":(s,[]),
            "hb_blob_create":(v,[s,u,i,v,v]),
            "hb_blob_destroy":(None,[v]),
            "hb_face_create":(v,[v,u]),
            "hb_face_destroy":(None,[v]),
            "hb_face_get_upem":(u,[v]),
            "hb_font_create":(v,[v]),
            "hb_font_destroy":(None,[v]),
            "hb_font_set_scale":(None,[v,i,i]),
            "hb_ot_font_set_funcs":(None,[v]),
            "hb_buffer_create":(v,[]),
            "hb_buffer_destroy":(None,[v]),
            "hb_buffer_add_utf8":(None,[v,s,i,u,i]),
            "hb_buffer_set_direction":(None,[v,i]),
            "hb_buffer_set_script":(None,[v,u]),
            "hb_script_from_string":(u,[s,i]),
            "hb_buffer_set_language":(None,[v,v]),
            "hb_language_from_string":(v,[s,i]),
            "hb_buffer_allocation_successful":(i,[v]),
            "hb_shape":(None,[v,v,v,u]),
            "hb_buffer_get_glyph_infos":(C.POINTER(Info),[v,C.POINTER(u)]),
            "hb_buffer_get_glyph_positions":(C.POINTER(Position),[v,C.POINTER(u)]),
        }
        for name,(result,args) in signatures.items():
            f=getattr(self.lib,name); f.restype=result; f.argtypes=args
        self.version = self.lib.hb_version_string().decode("ascii")

    def shape(self, blob_bytes, index, upm, key):
        hb = self.lib
        # HB_MEMORY_MODE_DUPLICATE: HarfBuzz owns a copy of the exact verified bytes.
        blob = hb.hb_blob_create(blob_bytes,len(blob_bytes),0,None,None)
        face=font=buffer=None
        try:
            face=hb.hb_face_create(blob,index)
            if hb.hb_face_get_upem(face) != upm: raise ValueError("HarfBuzz UPM mismatch")
            font=hb.hb_font_create(face); hb.hb_ot_font_set_funcs(font)
            hb.hb_font_set_scale(font,upm,upm)
            buffer=hb.hb_buffer_create()
            encoded=key["text"].encode("utf-8")
            hb.hb_buffer_add_utf8(buffer,encoded,len(encoded),0,len(encoded))
            hb.hb_buffer_set_direction(buffer,4)  # HB_DIRECTION_LTR
            hb.hb_buffer_set_script(buffer,hb.hb_script_from_string(key["script"].encode("ascii"),-1))
            hb.hb_buffer_set_language(buffer,hb.hb_language_from_string(key["language"].encode("ascii"),-1))
            hb.hb_shape(font,buffer,None,0)
            if not hb.hb_buffer_allocation_successful(buffer): raise MemoryError("HarfBuzz buffer allocation failed")
            n=C.c_uint(); m=C.c_uint()
            infos=hb.hb_buffer_get_glyph_infos(buffer,C.byref(n))
            positions=hb.hb_buffer_get_glyph_positions(buffer,C.byref(m))
            if not 1 <= n.value <= 512 or m.value != n.value: raise ValueError("Invalid shaped run length")
            result=[]
            for j in range(n.value):
                a,b=infos[j],positions[j]
                if a.codepoint == 0: raise ValueError(f"Missing glyph at UTF-8 cluster {a.cluster}; fallback prohibited")
                if b.y_advance != 0: raise ValueError("Non-horizontal shape")
                result.append({"glyphID":a.codepoint,"cluster":a.cluster,"xAdvance":b.x_advance,
                               "yAdvance":b.y_advance,"xOffset":b.x_offset,"yOffset":b.y_offset})
            return result
        finally:
            if buffer: hb.hb_buffer_destroy(buffer)
            if font: hb.hb_font_destroy(font)
            if face: hb.hb_face_destroy(face)
            hb.hb_blob_destroy(blob)
