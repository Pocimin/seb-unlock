"""SEB key engine: load any .seb config, compute Config Key / Browser Exam Key.

Faithful to the official algorithm:
- Moodle: mod/quiz/accessrule/seb/classes/{config_key,property_list}.php
- SEB:    https://safeexambrowser.org/developer/seb-config-key.html

A .seb file is a property list, possibly wrapped:
  gzip( plist )
  gzip( b"plnd" + gzip( plist ) )
  gzip( b"pswd" + RNCryptor( plist ) )
  gzip( b"pwcc" + RNCryptor( client plist ) )
  gzip( b"pkcs"/b"pkhs" + public-key encrypted )   -- not decryptable here
"""

from __future__ import annotations

import base64
import datetime
import gzip
import json
import plistlib
from collections import OrderedDict
from hashlib import sha256
from typing import Optional

# Moodle replaces backslashes with this before json_encode and restores them
# afterwards, so the final JSON contains bare backslashes (SEB expects that).
_BACKSLASH_SUB = "\u061c\u04b7\u04cd\u04b4"


class SebConfigError(Exception):
    pass


# ---------------------------------------------------------------- loading

def _rncryptor_decrypt(blob: bytes, password: str) -> bytes:
    """Decrypt an RNCryptor blob (v2 or v3 layout) with a password."""
    from cryptography.hazmat.primitives import hashes, padding as sympad
    from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
    from cryptography.hazmat.primitives.kdf.pbkdf2 import PBKDF2HMAC

    if len(blob) < 2 + 8 + 8 + 16 + 32:
        raise SebConfigError("RNCryptor blob too short")
    _version, _options = blob[0], blob[1]
    enc_salt = blob[2:10]
    hmac_salt = blob[10:18]
    iv = blob[18:34]
    ciphertext = blob[34:-32]
    mac = blob[-32:]

    def pbkdf2(salt: bytes) -> bytes:
        return PBKDF2HMAC(algorithm=hashes.SHA1(), length=32, salt=salt,
                          iterations=10_000).derive(password.encode("utf-8"))

    import hmac as hmac_mod
    for enc_key, hmac_key in ((pbkdf2(enc_salt), pbkdf2(hmac_salt)),
                             (pbkdf2(enc_salt), pbkdf2(enc_salt))):
        expected = hmac_mod.new(hmac_key, blob[:-32], "sha256").digest()
        if not hmac_mod.compare_digest(expected, mac):
            continue
        dec = Cipher(algorithms.AES(enc_key), modes.CBC(iv)).decryptor()
        padded = dec.update(ciphertext) + dec.finalize()
        unpadder = sympad.PKCS7(128).unpadder()
        try:
            return unpadder.update(padded) + unpadder.finalize()
        except ValueError:
            continue
    raise SebConfigError("wrong password or unsupported RNCryptor layout")


def load_seb(path: str, password: Optional[str] = None) -> dict:
    """Return the config as a plist dictionary, decrypting if needed."""
    raw = open(path, "rb").read()
    if raw[:2] == b"\x1f\x8b":
        plain = gzip.decompress(raw)
        tag, payload = plain[:4], plain[4:]
        if tag == b"plnd":
            data = gzip.decompress(payload)
        elif tag in (b"pswd", b"pwcc"):
            if password is None:
                import getpass
                password = getpass.getpass("Config password: ")
            data = _rncryptor_decrypt(payload, password)
        elif tag in (b"pkcs", b"pkhs"):
            raise SebConfigError("config is public-key encrypted (pkcs/pkhs) - not supported")
        elif tag == b"plnd":
            data = gzip.decompress(payload)
        else:
            # Some configs embed the plist directly after gzip.
            data = plain
    else:
        data = raw

    try:
        cfg = plistlib.loads(data)
    except Exception as exc:  # noqa: BLE001 - want one clear error
        raise SebConfigError(f"cannot parse config as a property list: {exc}") from exc
    if not isinstance(cfg, dict):
        raise SebConfigError("config root is not a dictionary")
    return cfg


# ---------------------------------------------------------------- key math

def _jsonable(value):
    """CFPropertyList::toArray() + json encoding preparation, PHP-side."""
    if isinstance(value, dict):
        out = {}
        for key, item in value.items():
            conv = _jsonable(item)
            # Empty dictionaries are removed before hashing.
            if isinstance(conv, dict) and not conv:
                continue
            out[key] = conv
        return out
    if isinstance(value, list):
        return [_jsonable(item) for item in value]
    if isinstance(value, bytes):
        return base64.b64encode(value).decode("ascii")
    if isinstance(value, datetime.datetime):
        if value.tzinfo is None:
            value = value.replace(tzinfo=datetime.timezone.utc)
        value = value.astimezone(datetime.timezone.utc)
        return value.strftime("%Y-%m-%dT%H:%M:%S+00:00")
    if isinstance(value, str):
        return value.replace("\\", _BACKSLASH_SUB)
    return value


def _uca_key(text: str):
    """Approximation of ICU root collation: case-insensitive, lowercase first."""
    return (text.casefold(),
            tuple((ch.lower(), 0 if not ch.isupper() else 1) for ch in text))


def _sort_rec(value):
    if isinstance(value, dict):
        ordered = OrderedDict()
        for key in sorted(value.keys(), key=_uca_key):
            ordered[key] = _sort_rec(value[key])
        return ordered
    if isinstance(value, list):
        return [_sort_rec(item) for item in value]
    return value


def seb_json(cfg: dict) -> str:
    """The exact SEB-JSON string both Moodle and SEB hash."""
    data = dict(cfg)
    data.pop("originatorVersion", None)  # metadata, exempt from the hash
    obj = _sort_rec(_jsonable(data))
    js = json.dumps(obj, separators=(",", ":"), ensure_ascii=False)
    return js.replace(_BACKSLASH_SUB, "\\")


def config_key(cfg: dict) -> str:
    """Config Key: SHA256 of the SEB-JSON representation, lowercase hex."""
    return sha256(seb_json(cfg).encode("utf-8")).hexdigest()


def browser_exam_key(cfg: dict) -> Optional[str]:
    """The Browser Exam Key carried by the config itself, if any."""
    bek = cfg.get("browserExamKey")
    if isinstance(bek, str) and bek.strip():
        return bek.strip().lower()
    return None


def header_hash(url: str, key_hex: str) -> str:
    """X-SafeExamBrowser-*-Hash value: SHA256(url + key), hex."""
    return sha256((url + key_hex).encode("utf-8")).hexdigest()
