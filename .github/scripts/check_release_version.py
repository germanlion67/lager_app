#!/usr/bin/env python3
"""Fail-closed checks for the release input and built version metadata."""

import json
import os
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

import yaml


VERSION = r"(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)"
BUILD = r"[1-9][0-9]*"


def expected_version(pubspec, release):
    # Inspect the YAML tree before extracting the intentionally narrow syntax:
    # a regex alone misses quoted, escaped, explicit and aliased duplicate keys.
    root = yaml.compose(pubspec, Loader=yaml.SafeLoader)
    if not isinstance(root, yaml.MappingNode):
        raise ValueError("pubspec must be a YAML mapping")
    keys = [key for key, _ in root.value]
    if any(not isinstance(key, yaml.ScalarNode) or key.tag == "tag:yaml.org,2002:merge" for key in keys):
        raise ValueError("pubspec must not contain complex or merged top-level keys")
    versions = [value for key, value in root.value
                if key.tag == "tag:yaml.org,2002:str" and key.value == "version"]
    if len(versions) != 1 or not isinstance(versions[0], yaml.ScalarNode):
        raise ValueError("pubspec must contain exactly one top-level version")
    entries = re.findall(r"(?m)^version[ \t]*:[ \t]*([^\r\n]*)", pubspec)
    if len(entries) != 1:
        raise ValueError("pubspec must contain exactly one top-level version")
    value = re.sub(r"\s+#.*$", "", entries[0]).strip()
    if len(value) >= 2 and value[0] == value[-1] and value[0] in "'\"":
        value = value[1:-1]
    if versions[0].tag != "tag:yaml.org,2002:str" or versions[0].value != value:
        raise ValueError("pubspec version must be a simple scalar")
    if not re.fullmatch(rf"{VERSION}\+{BUILD}", value):
        raise ValueError("pubspec version must be MAJOR.MINOR.PATCH+BUILD")
    if not re.fullmatch(VERSION, release):
        raise ValueError("release input must be MAJOR.MINOR.PATCH without v or build number")
    version, build = value.split("+")
    if version != release:
        raise ValueError(f"release {release} does not match pubspec {value}")
    # Windows PE version components are 16-bit integers. This also keeps the
    # Android versionCode below the Google Play maximum of 2100000000.
    if any(int(part) > 65535 for part in (*version.split("."), build)):
        raise ValueError("Windows version components must not exceed 65535")
    return version, build


def check_actual(expected, version, build):
    if (version, build) != expected:
        raise ValueError(f"artifact has {version}+{build}, expected {expected[0]}+{expected[1]}")


def check_apk(expected, badging):
    match = re.search(r"(?m)^package:.*?\bversionCode='([^']*)'.*?\bversionName='([^']*)'", badging)
    if not match:
        raise ValueError("APK version metadata missing from aapt output")
    check_actual(expected, match.group(2), match.group(1))


def check_bundle(expected, manifest):
    root = ET.fromstring(manifest)
    android = "{http://schemas.android.com/apk/res/android}"
    if root.tag != "manifest":
        raise ValueError("bundle manifest root is not manifest")
    check_actual(expected, root.get(android + "versionName"), root.get(android + "versionCode"))


def check_linux(expected, contents):
    metadata = json.loads(contents)
    if not isinstance(metadata, dict):
        raise ValueError("Linux version metadata must be an object")
    check_actual(expected, metadata.get("version"), metadata.get("build_number"))


def main(args):
    if len(args) != 4 or args[0] not in ("input", "apk", "bundle", "linux"):
        raise ValueError("usage: check_release_version.py input|apk|bundle|linux PUBSPEC RELEASE METADATA|-")
    mode, pubspec, release, metadata = args
    expected = expected_version(Path(pubspec).read_text(encoding="utf-8"), release)
    if mode == "input" and any(char.isspace() or ord(char) < 32 or ord(char) == 127
                               for char in os.environ.get("POCKETBASE_URL", "")):
        raise ValueError("PocketBase URL must not contain whitespace or control characters")
    if mode == "input" and os.environ.get("SOURCE_REF_TYPE") == "tag":
        source_tag = os.environ.get("SOURCE_REF_NAME", "")
        if source_tag != f"v{expected[0]}":
            raise ValueError(f"selected tag {source_tag!r} does not match v{expected[0]}")
    if mode != "input":
        contents = sys.stdin.read() if metadata == "-" else Path(metadata).read_text(encoding="utf-8")
        {"apk": check_apk, "bundle": check_bundle, "linux": check_linux}[mode](expected, contents)
    elif os.environ.get("GITHUB_OUTPUT"):
        with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as output:
            output.write(f"version={expected[0]}\nbuild_number={expected[1]}\n")
    print(f"{mode}: verified {expected[0]}+{expected[1]}")


if __name__ == "__main__":
    try:
        main(sys.argv[1:])
    except (ValueError, OSError, ET.ParseError, TypeError, yaml.YAMLError) as error:
        print(f"release version check failed: {error}", file=sys.stderr)
        sys.exit(1)