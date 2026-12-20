"""Validate built mobile metadata and prepare files for CI distribution."""

import argparse
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import zipfile


ABIS = {'armeabi-v7a': 'armv7', 'arm64-v8a': 'arm64', 'x86_64': 'x64'}
ANDROID_OS = {24: '7.0', 25: '7.1', 26: '8.0', 27: '8.1', 28: '9',
              29: '10', 30: '11', 31: '12', 32: '12L', 33: '13',
              34: '14', 35: '15', 36: '16'}
ANDROID_PACKAGE = 'com.aquara.app.aquara_mobile'
IOS_PACKAGE = 'com.aquara.app.aquaraMobile'


def require(condition, message):
    if not condition:
        raise ValueError(message)


def version(value):
    require(isinstance(value, str) and re.fullmatch(r'[0-9]+(?:\.[0-9]+){0,3}', value),
            'Invalid or unsupported version in artifact metadata')
    return value


def field(text, pattern):
    matches = re.findall(pattern, text, re.MULTILINE)
    require(len(matches) == 1, 'Missing or ambiguous APK metadata/signing field')
    return matches[0]


def read_badging(text, abi):
    package = field(text, r"^package: name='([^']+)'[^\n]*")
    require(package == ANDROID_PACKAGE, 'Unexpected Android package')
    name = version(field(text, r"^package:[^\n]*\bversionName='([^']+)'"))
    build = field(text, r"^package:[^\n]*\bversionCode='([1-9][0-9]*)'")
    api = int(field(text, r"^(?:minSdkVersion|sdkVersion):\s*'([0-9]+)'\s*$"))
    native = field(text, r'^native-code: ([^\n]+)$')
    require(native.strip() == f"'{abi}'", 'APK native ABI does not match expected split')
    require(api in ANDROID_OS, f'Unsupported minSdk mapping: API {api}')
    minimum = ANDROID_OS[api]
    return {'version': name, 'build': build, 'minimum': minimum, 'api': api, 'abi': abi,
            'file': f'SAMUDERA-v{name}-b{build}-Android{minimum}plus-{abi}.apk'}


def outputs(values):
    target = os.environ.get('GITHUB_OUTPUT')
    if target:
        with open(target, 'a', encoding='utf-8') as stream:
            for key, value in values.items():
                print(f'{key}={value}', file=stream)


def android(args):
    records = []
    sources = []
    for abi in ABIS:
        apk = args.source / f'app-{abi}-release.apk'
        require(apk.is_file() and not apk.is_symlink(), f'Missing release split: {abi}')
        record = read_badging(subprocess.check_output(
            [str(args.aapt2), 'dump', 'badging', str(apk)], text=True, encoding='utf-8'), abi)
        signed = subprocess.check_output(
            [str(args.apksigner), 'verify', '--verbose', '--print-certs', str(apk)],
            text=True, encoding='utf-8')
        record['certificate_sha256'] = field(
            signed, r'^Signer #1 certificate SHA-256 digest: ([A-Fa-f0-9]{64})$').lower()
        record['public_key_sha256'] = field(
            signed, r'^Signer #1 public key SHA-256 digest: ([A-Fa-f0-9]{64})$').lower()
        require(field(signed, r'^Number of signers: ([0-9]+)$') == '1',
                'Expected exactly one APK signer')
        records.append(record)
        sources.append(apk)
    for key in ('version', 'api', 'certificate_sha256', 'public_key_sha256'):
        require(len({item[key] for item in records}) == 1, f'APK splits disagree on {key}')
    args.output.mkdir(parents=True, exist_ok=False)
    job_outputs = {}
    for apk, record in zip(sources, records):
        shutil.copyfile(apk, args.output / record['file'])
        key = ABIS[record['abi']]
        job_outputs[f'{key}_file'] = record['file']
        print(f"{record['file']} | minSdk API {record['api']}")
    print(f"Signer certificate SHA-256: {records[0]['certificate_sha256']}")
    print(f"Signer public key SHA-256: {records[0]['public_key_sha256']}")
    (args.output / 'android-metadata.json').write_text(json.dumps(records, indent=2) + '\n',
                                                        encoding='utf-8')
    outputs(job_outputs)


def ios_metadata(info):
    require(info.get('CFBundleIdentifier') == IOS_PACKAGE, 'Unexpected iOS bundle identifier')
    name = version(info.get('CFBundleShortVersionString'))
    build = version(info.get('CFBundleVersion'))
    minimum = version(info.get('MinimumOSVersion'))
    require(int(minimum.split('.')[0]) >= 15, 'Built iOS minimum is below the plugin floor')
    return f'SAMUDERA-v{name}-b{build}-iOS{minimum}plus'


def ios(args):
    if args.source.suffix == '.ipa':
        # Only for an independently verified, signed Xcode export. Naming is not signature validation.
        with zipfile.ZipFile(args.source) as archive:
            candidates = [n for n in archive.namelist()
                          if re.fullmatch(r'Payload/[^/]+\.app/Info\.plist', n)]
            require(len(candidates) == 1, 'Expected exactly one top-level app in IPA')
            stem = ios_metadata(plistlib.loads(archive.read(candidates[0])))
        filename = stem + '.ipa'
        args.output.mkdir(parents=True, exist_ok=False)
        shutil.copyfile(args.source, args.output / filename)
    else:
        require(args.source.suffix == '.app', 'Expected an iOS .app or exported .ipa')
        with (args.source / 'Info.plist').open('rb') as stream:
            stem = ios_metadata(plistlib.load(stream))
        filename = stem + '-UNSIGNED.app.zip'
        args.output.mkdir(parents=True, exist_ok=False)
        subprocess.run(['ditto', '-c', '-k', '--keepParent', str(args.source),
                        str(args.output / filename)], check=True)
    outputs({'file': filename})
    print(filename)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(required=True)
    apks = commands.add_parser('android')
    apks.add_argument('--aapt2', required=True, type=Path)
    apks.add_argument('--apksigner', required=True, type=Path)
    apks.set_defaults(run=android)
    apple = commands.add_parser('ios')
    apple.set_defaults(run=ios)
    for command in (apks, apple):
        command.add_argument('--source', required=True, type=Path)
        command.add_argument('--output', required=True, type=Path)
    args = parser.parse_args()
    args.run(args)


if __name__ == '__main__':
    main()