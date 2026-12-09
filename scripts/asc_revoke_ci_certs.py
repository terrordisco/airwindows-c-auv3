#!/usr/bin/env python3
"""Revoke the throwaway signing certificates that release runs leave behind.

Why this exists: `release.py` archives with automatic signing and the App
Store Connect API key. On a GitHub runner there is no Apple Development
certificate in the keychain, so xcodebuild asks Apple for a new one on every
run. Apple names these "Created via API". The runner is deleted afterwards
and the certificate's private key goes with it, so the certificate can never
sign anything again — but it still counts against the account's limit. After
ten runs Apple refuses to make another ("Your account has reached the maximum
number of certificates") and the archive fails. That stopped the release of
2026-12-09.

What it touches: ONLY certificates of type DEVELOPMENT whose display name is
exactly "Created via API". Certificates a person made (Apple Development or
Apple Distribution in Sveinbjörn's name, Developer ID, Mac Installer) have a
different display name and are never revoked.

The workflow runs this just before the archive, when this run has not asked
for its own certificate yet. Two release runs at the same moment could revoke
each other's certificate; the workflow's concurrency group prevents that.

Usage:  python3 scripts/asc_revoke_ci_certs.py [--dry-run]
Credentials: the same as asc.py.
"""
import sys

from asc import call

CI_CERTIFICATE_TYPE = "DEVELOPMENT"
CI_DISPLAY_NAME = "Created via API"


def leftover_ci_certificates() -> list[dict]:
    """Every certificate on the team that a release run created."""
    status, out = call("GET", "certificates?limit=200")
    if status != 200:
        sys.exit(f"asc_revoke_ci_certs: listing certificates failed ({status}): {out}")
    return [
        cert for cert in out["data"]
        if cert["attributes"]["certificateType"] == CI_CERTIFICATE_TYPE
        and cert["attributes"].get("displayName") == CI_DISPLAY_NAME
    ]


def main() -> None:
    dry_run = "--dry-run" in sys.argv[1:]
    certificates = leftover_ci_certificates()
    if not certificates:
        print("No leftover CI certificates.")
        return
    failed = 0
    for cert in certificates:
        attrs = cert["attributes"]
        label = f"{cert['id']} ({attrs['name']}, expires {attrs['expirationDate'][:10]})"
        if dry_run:
            print(f"would revoke {label}")
            continue
        status, out = call("DELETE", f"certificates/{cert['id']}")
        if status == 204:
            print(f"revoked {label}")
        else:
            failed += 1
            print(f"FAILED to revoke {label}: {status} {out}")
    if failed:
        sys.exit(f"asc_revoke_ci_certs: {failed} certificate(s) could not be revoked")


if __name__ == "__main__":
    main()
