import argparse
import contextlib
import io
import json
from pathlib import Path
import plistlib
import shutil
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile

import mobile_artifacts as artifacts
import prepare_ios_ci
import telegram_mobile as telegram


def badging(abi, build='2002', api='24'):
    return (f"package: name='{artifacts.ANDROID_PACKAGE}' versionCode='{build}' versionName='1.1.0'\n"
            f"minSdkVersion:'{api}'\nnative-code: '{abi}'\n")


class MobileCITest(unittest.TestCase):
    def test_split_name_uses_embedded_version_code_and_min_sdk(self):
        for abi, build in zip(artifacts.ABIS, ('1002', '2002', '4002')):
            metadata = artifacts.read_badging(badging(abi, build), abi)
            self.assertEqual(metadata['file'], f'SAMUDERA-v1.1.0-b{build}-Android7.0plus-{abi}.apk')

    def test_invalid_metadata_is_rejected(self):
        for text in (badging('x86_64'), badging('arm64-v8a', api='99'),
                     badging('arm64-v8a').replace('1.1.0', '../bad'),
                     badging('arm64-v8a').replace(artifacts.ANDROID_PACKAGE, 'com.other.app')):
            with self.assertRaises(ValueError):
                artifacts.read_badging(text, 'arm64-v8a')

    def test_all_splits_verified_before_copy(self):
        with tempfile.TemporaryDirectory() as temp:
            source = Path(temp) / 'apk'
            source.mkdir()
            for abi in artifacts.ABIS:
                (source / f'app-{abi}-release.apk').write_bytes(abi.encode())
            output = Path(temp) / 'named'
            args = argparse.Namespace(aapt2='aapt2', apksigner='apksigner',
                                      source=source, output=output)

            def sdk(command, **kwargs):
                abi = Path(command[-1]).read_bytes().decode()
                if command[0] == 'aapt2':
                    return badging(abi)
                return ('Number of signers: 1\nSigner #1 certificate SHA-256 digest: '
                        + ('a' if abi == 'x86_64' else 'b') * 64
                        + '\nSigner #1 public key SHA-256 digest: ' + 'c' * 64)

            with patch.object(artifacts.subprocess, 'check_output', side_effect=sdk):
                with self.assertRaisesRegex(ValueError, 'disagree'):
                    artifacts.android(args)
            self.assertFalse(output.exists())

    def test_dry_run_without_secrets_or_http_and_multipart_filename(self):
        with tempfile.TemporaryDirectory() as temp:
            folder = Path(temp)
            records = [artifacts.read_badging(badging(abi), abi) for abi in artifacts.ABIS]
            for record in records:
                (folder / record['file']).write_bytes(b'fixture')
            (folder / 'android-metadata.json').write_text(json.dumps(records), encoding='utf-8')
            commit = 'a' * 40
            cli = ['telegram_mobile.py', '--folder', str(folder), '--commit', commit]
            preview = io.StringIO()
            with (patch.dict(telegram.os.environ, {}, clear=True),
                  patch.object(sys, 'argv', cli), patch.object(telegram.request, 'build_opener') as http,
                  contextlib.redirect_stdout(preview)):
                telegram.main()
            http.assert_not_called()
            for apk, caption in telegram.prepare(folder, commit):
                for item in ('SAMUDERA Mobile Build', apk.name, 'Versi: 1.1.0', 'Build: 2002',
                             'Android 7.0 (API 24)', 'ABI:', f'Commit: {commit}'):
                    self.assertIn(item, preview.getvalue())
                _, body = telegram.multipart(apk, caption, '123')
                self.assertIn(f'filename="{apk.name}"'.encode(), body)
            records[0]['file'] = '../unexpected.apk'
            (folder / 'android-metadata.json').write_text(json.dumps(records), encoding='utf-8')
            with self.assertRaises(ValueError):
                telegram.prepare(folder, commit)

    def test_ipa_metadata_format_and_floor(self):
        info = {'CFBundleIdentifier': artifacts.IOS_PACKAGE, 'CFBundleShortVersionString': '1.1.0',
                'CFBundleVersion': '2', 'MinimumOSVersion': '15.0'}
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / 'fixture.ipa'
            with zipfile.ZipFile(path, 'w') as archive:
                archive.writestr('Payload/Runner.app/Info.plist', plistlib.dumps(info))
            output = Path(temp) / 'named'
            with contextlib.redirect_stdout(io.StringIO()):
                artifacts.ios(argparse.Namespace(source=path, output=output))
            self.assertIn('SAMUDERA-v1.1.0-b2-iOS15.0plus.ipa', {p.name for p in output.iterdir()})
        with self.assertRaises(ValueError):
            artifacts.ios_metadata({**info, 'MinimumOSVersion': '13.0'})

    def test_ios_bootstrap_against_copy_of_tracked_native_settings(self):
        original = Path(__file__).resolve().parents[2] / 'ios'
        paths = ['Runner.xcodeproj/project.pbxproj', 'Flutter/Debug.xcconfig', 'Flutter/Release.xcconfig']
        with tempfile.TemporaryDirectory() as temp:
            copy = Path(temp)
            for name in paths:
                (copy / name).parent.mkdir(exist_ok=True)
                shutil.copyfile(original / name, copy / name)
            prepare_ios_ci.prepare(copy)
            self.assertEqual((copy / paths[0]).read_text(encoding='utf-8')
                             .count('IPHONEOS_DEPLOYMENT_TARGET = 15.0;'), 3)
            self.assertIn("platform :ios, '15.0'", (copy / 'Podfile').read_text(encoding='utf-8'))
            for name in paths[1:]:
                xcconfig = (copy / name).read_text(encoding='utf-8')
                self.assertIn('Pods-Runner.', xcconfig)
                self.assertIn('Generated.xcconfig', xcconfig)
            with self.assertRaises(SystemExit):
                prepare_ios_ci.prepare(copy)


if __name__ == '__main__':
    unittest.main()