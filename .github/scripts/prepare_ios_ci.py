"""Prepare the legacy CocoaPods layout only in a disposable macOS CI checkout."""

import os
from pathlib import Path
import re
import shutil
import sys


def prepare(ios):
    podfile = ios / 'Podfile'
    if podfile.exists():
        raise SystemExit('Native Podfile now exists; reassess the CI bootstrap.')
    project = ios / 'Runner.xcodeproj/project.pbxproj'
    updated, count = re.subn(r'(IPHONEOS_DEPLOYMENT_TARGET = )13\.0;', r'\g<1>15.0;',
                             project.read_text(encoding='utf-8'))
    if count != 3:
        raise SystemExit('Unexpected Xcode deployment settings; reassess the CI bootstrap.')
    project.write_text(updated, encoding='utf-8')
    shutil.copyfile(Path(__file__).with_name('ci_ios_podfile'), podfile)
    for config in ('Debug', 'Release'):
        path = ios / 'Flutter' / f'{config}.xcconfig'
        include = f'#include? "Pods/Target Support Files/Pods-Runner/Pods-Runner.{config.lower()}.xcconfig"'
        path.write_text(include + '\n' + path.read_text(encoding='utf-8'), encoding='utf-8')


def main():
    if sys.platform != 'darwin' or os.environ.get('GITHUB_ACTIONS') != 'true':
        raise SystemExit('Only run this in a disposable macOS GitHub Actions checkout.')
    prepare(Path('ios'))


if __name__ == '__main__':
    main()