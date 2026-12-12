"""Preview APK notifications offline; send only when explicitly requested."""

import argparse
import json
import os
from pathlib import Path
import re
import time
from urllib import error, request
import uuid

from mobile_artifacts import ABIS, ANDROID_OS, require, version


class NoRedirect(request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def prepare(folder, commit):
    require(re.fullmatch(r'[a-f0-9]{40}', commit), 'Expected a full commit SHA')
    records = json.loads((folder / 'android-metadata.json').read_text(encoding='utf-8'))
    require(len(records) == len(ABIS) and {r['abi'] for r in records} == set(ABIS),
            'Expected all three APK splits')
    messages = []
    for record in records:
        name = version(record['version'])
        build, api, abi = record['build'], record['api'], record['abi']
        require(re.fullmatch(r'[1-9][0-9]*', build), 'Invalid APK build number')
        minimum = ANDROID_OS[api]
        filename = f'SAMUDERA-v{name}-b{build}-Android{minimum}plus-{abi}.apk'
        require(record['file'] == filename and record['minimum'] == minimum,
                'Inconsistent APK manifest')
        apk = folder / filename
        require(apk.is_file() and not apk.is_symlink() and apk.stat().st_size > 0,
                'Missing or empty APK')
        caption = (f'SAMUDERA Mobile Build\nFile: {filename}\nVersi: {name}\n'
                   f'Build: {build}\nMinimum OS: Android {minimum} (API {api})\n'
                   f'ABI: {abi}\nCommit: {commit}')
        messages.append((apk, caption))
    return messages


def multipart(apk, caption, chat):
    boundary = 'samudera-' + uuid.uuid4().hex
    parts = []
    for key, value in (('chat_id', chat), ('caption', caption)):
        parts.append((f'--{boundary}\r\nContent-Disposition: form-data; name="{key}"'
                      f'\r\n\r\n{value}\r\n').encode('utf-8'))
    parts.append((f'--{boundary}\r\nContent-Disposition: form-data; name="document"; '
                  f'filename="{apk.name}"\r\nContent-Type: application/vnd.android.package-archive'
                  '\r\n\r\n').encode('ascii'))
    return boundary, b''.join([*parts, apk.read_bytes(), f'\r\n--{boundary}--\r\n'.encode()])


def send(messages):
    token = os.environ.get('TELEGRAM_BOT_TOKEN', '').strip()
    chat = os.environ.get('TELEGRAM_CHAT_ID', '').strip()
    require(re.fullmatch(r'[0-9]+:[A-Za-z0-9_-]+', token), 'Invalid Telegram token configuration')
    require(re.fullmatch(r'-?[0-9]+|@[A-Za-z0-9_]+', chat), 'Invalid Telegram chat configuration')
    require(all(apk.stat().st_size <= 50_000_000 for apk, _ in messages),
            'At least one APK exceeds the 50 MB Telegram upload limit; none sent')
    opener = request.build_opener(NoRedirect)
    for index, (apk, caption) in enumerate(messages):
        try:
            boundary, body = multipart(apk, caption, chat)
            req = request.Request('https://api.telegram.org/bot' + token + '/sendDocument', body,
                                  {'Content-Type': 'multipart/form-data; boundary=' + boundary},
                                  method='POST')
            with opener.open(req, timeout=180) as response:
                body = response.read(1024 * 1024 + 1)
                if len(body) > 1024 * 1024 or json.loads(body).get('ok') is not True:
                    raise ValueError('Unexpected response')
        except error.HTTPError as exc:
            raise SystemExit(f'Telegram HTTP {exc.code} for {apk.name}; no automatic retry.') from None
        except Exception:
            raise SystemExit(f'Telegram not confirmed for {apk.name}; verify before retrying.') from None
        print(f'Telegram confirmed: {apk.name}')
        if index + 1 < len(messages):
            time.sleep(2)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--folder', required=True, type=Path)
    parser.add_argument('--commit', required=True)
    parser.add_argument('--send', action='store_true')
    args = parser.parse_args()
    messages = prepare(args.folder, args.commit)
    if args.send:
        send(messages)
    else:
        for apk, caption in messages:
            print(f'DRY RUN ({apk.stat().st_size} bytes):\n{caption}\n')


if __name__ == '__main__':
    main()