"""Validate the version and binary URL returned by the Intel macOS resolver."""
import json
import re
import sys
from urllib.parse import urlsplit

with open(sys.argv[1], encoding="utf-8") as f:
    data = json.load(f)
version, url = data["version"], data["url"]
requested = sys.argv[2]
if not isinstance(version, str) or not re.fullmatch(r"\d+\.\d+\.\d+", version):
    raise SystemExit("Resolver did not return a stable R version")
if tuple(map(int, version.split("."))) < (4, 5, 0):
    raise SystemExit("Resolved R version is below the package minimum")
if not (requested == "release" or version == requested or
        (requested == "4.5" and version.startswith("4.5."))):
    raise SystemExit(f"Resolved R {version} does not match {requested}")
parsed = urlsplit(url)
if parsed.scheme != "https" or not parsed.hostname or not parsed.path.endswith(".pkg"):
    raise SystemExit("Resolver did not return an HTTPS package installer URL")
print(version)
print(url)
