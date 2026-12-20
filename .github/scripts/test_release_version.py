import os
import shutil
import subprocess
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path

import yaml

from check_release_version import check_apk, check_bundle, check_linux, expected_version


class ReleaseVersionTest(unittest.TestCase):
    def setUp(self):
        self.expected = ("1.2.3", "104")
        self.badging = "package: name='example' versionCode='104' versionName='1.2.3' platformBuildVersionName='15'"
        self.manifest = ('<manifest xmlns:android="http://schemas.android.com/apk/res/android" '
                         'android:versionCode="104" android:versionName="1.2.3" />')
        self.linux = '{"version":"1.2.3","build_number":"104"}'

    def test_input_valid(self):
        for value in ("1.2.3+104", "'1.2.3+104'", '"1.2.3+104" # comment'):
            with self.subTest(value=value):
                self.assertEqual(expected_version(f"name: example\nversion: {value}\n", "1.2.3"), self.expected)

    def test_input_rejects_mismatch_and_unsupported_values(self):
        cases = [
            ("version: 1.2.4+104", "1.2.3"),
            ("version: 1.2.3+104", "v1.2.3"),
            ("version: 1.2.3+104", "1.2.3+104"),
            ("version: 1.2.3+104", "1.2.3\nmalicious"),
            ("version: 1.2.3", "1.2.3"),
            ("version: 1.2.3+0", "1.2.3"),
            ("version: 1.2.3+01", "1.2.3"),
            ("version: 01.2.3+104", "01.2.3"),
            ("version: 1.2.3-rc.1+104", "1.2.3"),
            ("version: 1.2.3+65536", "1.2.3"),
            ("version: 65536.2.3+104", "65536.2.3"),
            ("version: 1.2.3+104\nversion: 1.2.3+104", "1.2.3"),
            ("version:\n  1.2.3+104", "1.2.3"),
            ("  version: 1.2.3+104", "1.2.3"),
        ]
        for pubspec, release in cases:
            with self.subTest(pubspec=pubspec, release=release), self.assertRaises(ValueError):
                expected_version(pubspec, release)

    def test_yaml_duplicate_or_ambiguous_version_keys(self):
        cases = (
            "version: 1.2.3+104\n'version': 9.9.9+999\n",
            'version: 1.2.3+104\n"ver\\u0073ion": 9.9.9+999\n',
            "version: 1.2.3+104\n? version\n: 9.9.9+999\n",
            "other: &key version\nversion: 1.2.3+104\n*key: 9.9.9+999\n",
            "version: 1.2.3+104\n<<: {version: 9.9.9+999}\n",
            "{version: 1.2.3+104, version: 9.9.9+999}\n",
            "version: 1.2.3+104\n---\nversion: 9.9.9+999\n",
        )
        for pubspec in cases:
            with self.subTest(pubspec=pubspec), self.assertRaises((ValueError, yaml.YAMLError)):
                expected_version(pubspec, "1.2.3")

    def test_nested_version_is_not_a_duplicate(self):
        pubspec = "version: 1.2.3+104\ndependency:\n  version: 9.9.9\n"
        self.assertEqual(expected_version(pubspec, "1.2.3"), self.expected)

    def test_matching_artifacts(self):
        check_apk(self.expected, self.badging)
        check_bundle(self.expected, self.manifest)
        check_linux(self.expected, self.linux)

    def test_artifact_version_and_build_mismatches(self):
        for check, contents in ((check_apk, self.badging), (check_bundle, self.manifest),
                                (check_linux, self.linux)):
            for actual in (contents.replace("1.2.3", "1.2.4"), contents.replace("104", "105")):
                with self.subTest(check=check.__name__, actual=actual), self.assertRaises(ValueError):
                    check(self.expected, actual)

    def test_missing_and_malformed_metadata(self):
        for check, contents in ((check_apk, "package: name='example'"),
                                (check_bundle, "<manifest />"),
                                (check_linux, '{"version":"1.2.3"}')):
            with self.subTest(check=check.__name__), self.assertRaises(ValueError):
                check(self.expected, contents)
        with self.assertRaises(ET.ParseError):
            check_bundle(self.expected, "not xml")
        with self.assertRaises(ValueError):
            check_linux(self.expected, "not json")
        with self.assertRaises(ValueError):
            check_linux(self.expected, "[]")

    def test_command_outputs_and_failure(self):
        script = Path(__file__).with_name("check_release_version.py")
        with tempfile.TemporaryDirectory() as directory:
            pubspec = Path(directory) / "pubspec.yaml"
            output = Path(directory) / "output"
            pubspec.write_text("version: 1.2.3+104\n", encoding="utf-8")
            env = dict(os.environ, GITHUB_OUTPUT=str(output), POCKETBASE_URL="", SOURCE_REF_TYPE="branch")
            command = [sys.executable, str(script), "input", str(pubspec), "1.2.3", "-"]
            result = subprocess.run(command, env=env, capture_output=True, text=True, check=False)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(output.read_text(encoding="utf-8"), "version=1.2.3\nbuild_number=104\n")
            command[4] = "1.2.4"
            result = subprocess.run(command, env=env, capture_output=True, text=True, check=False)
            self.assertNotEqual(result.returncode, 0)
            self.assertEqual(output.read_text(encoding="utf-8"), "version=1.2.3\nbuild_number=104\n")
            command[4] = "1.2.3"
            env.update(SOURCE_REF_TYPE="tag", SOURCE_REF_NAME="v1.2.4")
            result = subprocess.run(command, env=env, capture_output=True, text=True, check=False)
            self.assertNotEqual(result.returncode, 0)
            env["SOURCE_REF_NAME"] = "v1.2.3"
            result = subprocess.run(command, env=env, capture_output=True, text=True, check=False)
            self.assertEqual(result.returncode, 0, result.stderr)
            command[2:] = ["linux", str(pubspec), "1.2.3", str(Path(directory) / "missing.json")]
            result = subprocess.run(command, env=env, capture_output=True, text=True, check=False)
            self.assertNotEqual(result.returncode, 0)

    def test_url_control_characters_fail_before_output(self):
        script = Path(__file__).with_name("check_release_version.py")
        with tempfile.TemporaryDirectory() as directory:
            pubspec = Path(directory) / "pubspec.yaml"
            output = Path(directory) / "output"
            pubspec.write_text("version: 1.2.3+104\n", encoding="utf-8")
            command = [sys.executable, str(script), "input", str(pubspec), "1.2.3", "-"]
            for url in ("http://example.test/\nargs=evil", "http://example.test/\rfoo",
                        "http://example.test/\tfoo", "http://example.test/ foo", "http://example.test/\u00a0foo"):
                env = dict(os.environ, GITHUB_OUTPUT=str(output), POCKETBASE_URL=url)
                result = subprocess.run(command, env=env, capture_output=True, text=True, check=False)
                self.assertNotEqual(result.returncode, 0)
                self.assertFalse(output.exists())
                self.assertNotIn(url, result.stderr)

    @unittest.skipUnless(shutil.which("bash"), "bash is required for Linux build-script tests")
    def test_build_scripts_treat_url_as_data(self):
        workflow = yaml.safe_load((Path(__file__).parents[1] / "workflows" / "release.yml").read_text(encoding="utf-8"))
        jobs = workflow["jobs"]
        with tempfile.TemporaryDirectory() as directory:
            directory = Path(directory)
            marker, captured = directory / "injected", directory / "args"
            flutter = directory / "flutter"
            flutter.write_text('#!/bin/bash\nprintf "%s\\n" "$@" > "$CAPTURE"\n', encoding="utf-8")
            flutter.chmod(0o755)
            url = f'https://example.test/$(touch {marker}) "quoted";echo injected'
            env = dict(os.environ, PATH=f"{directory}{os.pathsep}{os.environ['PATH']}",
                       POCKETBASE_URL=url, CAPTURE=str(captured))
            checked = []
            for job, names in (("build-android", ("Build APK", "Build App Bundle")),
                               ("build-linux", ("Build Linux",))):
                for step in jobs[job]["steps"]:
                    if step.get("name") in names:
                        with self.subTest(step=step["name"]):
                            checked.append(step["name"])
                            subprocess.run(["bash", "-e", "-c", step["run"]], env=env, check=True)
                            self.assertFalse(marker.exists())
                            self.assertEqual(captured.read_text(encoding="utf-8").splitlines()[-1],
                                             f"--dart-define=POCKETBASE_URL={url}")
                            subprocess.run(["bash", "-e", "-c", step["run"]],
                                           env=dict(env, POCKETBASE_URL=""), check=True)
                            self.assertEqual(captured.read_text(encoding="utf-8").splitlines()[-1], "--release")
            self.assertCountEqual(checked, ["Build APK", "Build App Bundle", "Build Linux"])
            for job in jobs.values():
                for step in job.get("steps", []):
                    run = step.get("run", "")
                    self.assertNotIn("github.event.inputs.pocketbase_url", run)
                    self.assertNotIn("inputs.pocketbase_url", run)
                    self.assertNotIn("steps.build-args.outputs.args", run)


if __name__ == "__main__":
    unittest.main()