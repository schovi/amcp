#!/usr/bin/env python3
"""Unlock the signing keychain with its password from 1Password, so codesign and notarytool do not ask. See docs/RELEASING.md.

Does nothing without that keychain, without the configuration, or when it is unlocked already.
The password goes from `op` to Security.framework in memory, never through arguments, a file or the terminal.
"""
import ctypes
import os
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parent.parent
KEYCHAIN = Path(os.environ.get('NOTARY_KEYCHAIN', Path.home() / 'Library/Keychains/signing.keychain-db'))
UNLOCKED = 1  # kSecUnlockStateStatus


def setting(name):
    # Local git config, because the account and the item name do not belong in a public repo.
    return subprocess.run(['git', 'config', '--get', f'amcp.{name}'], cwd=ROOT, stdout=subprocess.PIPE, text=True).stdout.strip()


def main():
    reference = setting('opReference')
    if not KEYCHAIN.exists() or not reference:
        return
    security = ctypes.CDLL('/System/Library/Frameworks/Security.framework/Security')
    security.SecKeychainOpen.argtypes = [ctypes.c_char_p, ctypes.POINTER(ctypes.c_void_p)]
    security.SecKeychainGetStatus.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_uint32)]
    security.SecKeychainUnlock.argtypes = [ctypes.c_void_p, ctypes.c_uint32, ctypes.c_char_p, ctypes.c_bool]
    keychain, status = ctypes.c_void_p(), ctypes.c_uint32()
    if security.SecKeychainOpen(os.fsencode(KEYCHAIN), ctypes.byref(keychain)) or security.SecKeychainGetStatus(keychain, ctypes.byref(status)):
        raise SystemExit(f'AMCP: cannot read the lock state of {KEYCHAIN}')
    if status.value & UNLOCKED:
        return
    account = setting('opAccount')
    try:
        result = subprocess.run(['op', 'read', '--no-newline', *(['--account', account] if account else []), reference], stdout=subprocess.PIPE)
    except FileNotFoundError:
        raise SystemExit('AMCP: the 1Password CLI (op) is not installed.')
    if result.returncode:
        raise SystemExit('AMCP: 1Password did not return the keychain password.')
    code = security.SecKeychainUnlock(keychain, len(result.stdout), result.stdout, True)
    if code:
        raise SystemExit(f'AMCP: cannot unlock {KEYCHAIN}: OSStatus {code}')
    print(f'Unlocked {KEYCHAIN.name}')


if __name__ == '__main__':
    main()
