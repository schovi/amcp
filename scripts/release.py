#!/usr/bin/env python3
"""Package AMCP.app, or publish it as a GitHub release and a Homebrew cask. See docs/RELEASING.md."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

from reinstall import ROOT, find_identity, prepare, sign, signing_identity

REPOSITORY = 'schovi/amcp'
TAP = 'schovi/homebrew-tap'
PACKAGE = ROOT / '.build/package'
NOTARY = ['--keychain-profile', os.environ.get('NOTARY_PROFILE', 'notary'),
          '--keychain', os.environ.get('NOTARY_KEYCHAIN', str(Path.home() / 'Library/Keychains/signing.keychain-db'))]


def output(*command, cwd=ROOT):
    return subprocess.check_output([str(part) for part in command], cwd=cwd, text=True).strip()


def run(*command, cwd=ROOT):
    subprocess.run([str(part) for part in command], cwd=cwd, check=True)


def version():
    return re.search(r'current = "(\d+\.\d+\.\d+)"', (ROOT / 'Sources/AMCPCore/Version.swift').read_text()).group(1)


def notes(changelog, number):
    section = re.search(rf'^## {re.escape(number)}\n(.*?)(?=^## |\Z)', changelog, re.MULTILINE | re.DOTALL)
    if not section or not section.group(1).strip():
        raise RuntimeError(f'CHANGELOG.md has no text for {number}. Add a "## {number}" section.')
    return section.group(1).strip()


def cask(number, checksum):
    # No uninstall stanza: Homebrew also runs it on every upgrade. The service restarts or removes itself.
    return f'''cask "amcp" do
  version "{number}"
  sha256 "{checksum}"

  url "https://github.com/{REPOSITORY}/releases/download/v#{{version}}/AMCP-#{{version}}.zip"
  name "AMCP"
  desc "Local MCP server for Reminders, Calendar, Notes, Messages and Contacts"
  homepage "https://github.com/{REPOSITORY}"

  depends_on arch: :arm64
  depends_on macos: :sonoma

  app "AMCP.app"

  zap trash: [
    "~/Library/Application Support/amcp",
    "~/Library/Preferences/cz.schovi.amcp.plist",
  ]

  caveats <<~EOS
    Open AMCP from Applications to choose the apps and grant access.
  EOS
end
'''


def developer_id():
    kind, identity = find_identity(output('/usr/bin/security', 'find-identity', '-v', '-p', 'codesigning'))
    if kind != 'Developer ID Application':
        raise RuntimeError('No Developer ID Application certificate on this Mac. Release from the Mac that has it.')
    return identity


def check():
    """Everything that can fail before the first public step."""
    tag = f'v{version()}'
    notes((ROOT / 'CHANGELOG.md').read_text(), version())
    run('git', 'fetch', '--quiet', '--tags', 'origin')
    if output('git', 'status', '--porcelain'):
        raise RuntimeError('The working tree has uncommitted changes.')
    if output('git', 'rev-parse', 'HEAD') != output('git', 'rev-parse', 'origin/main'):
        raise RuntimeError('HEAD is not origin/main. Release only what is on GitHub.')
    if output('git', 'ls-remote', '--tags', 'origin', f'refs/tags/{tag}'):
        raise RuntimeError(f'{tag} exists already. Raise the version in Sources/AMCPCore/Version.swift.')
    run('gh', 'auth', 'status')
    developer_id()
    if subprocess.run(['xcrun', 'notarytool', 'history', *NOTARY], stdin=subprocess.DEVNULL, capture_output=True).returncode:
        raise RuntimeError('notarytool cannot use its keychain profile. Run make unlock, then try again.')
    print(f'Ready to release {tag}')


def accepted(result):
    try:
        return json.loads(result).get('status') == 'Accepted'
    except ValueError:
        return False


def archive(application):
    path = PACKAGE / f'AMCP-{version()}.zip'
    path.unlink(missing_ok=True)
    run('/usr/bin/ditto', '-c', '-k', '--keepParent', application, path)
    return path


def notarize(application):
    # notarytool can exit 0 for a rejected submission, so only the status counts.
    result = subprocess.run(['xcrun', 'notarytool', 'submit', str(archive(application)), *NOTARY, '--wait', '--output-format', 'json'], stdout=subprocess.PIPE, text=True).stdout
    if not accepted(result):
        raise RuntimeError(f'Apple did not accept the app. Read the reason with xcrun notarytool log <id>. Answer: {result.strip()}')
    run('xcrun', 'stapler', 'staple', application)
    run('/usr/sbin/spctl', '--assess', '--type', 'execute', '--verbose', application)


def package(identity, release=False):
    shutil.rmtree(PACKAGE, ignore_errors=True)
    PACKAGE.mkdir(parents=True)
    application = PACKAGE / 'AMCP.app'
    with tempfile.TemporaryDirectory(prefix='amcp-package-') as directory:
        run('/usr/bin/ditto', prepare(directory), application)
    built = output(application / 'Contents/MacOS/amcp', 'version')
    if built != f'amcp {version()}':
        raise RuntimeError(f'The build is {built}, not {version()}. Run make build.')
    sign(application, identity, timestamp=release)
    if release:
        notarize(application)
    path = archive(application)
    (PACKAGE / 'amcp.rb').write_text(cask(version(), hashlib.sha256(path.read_bytes()).hexdigest()))
    print(f'Packaged {path}')
    return path


def publish():
    check()
    path = package(developer_id(), release=True)
    run('gh', 'release', 'create', f'v{version()}', path, '--repo', REPOSITORY, '--target', output('git', 'rev-parse', 'HEAD'), '--title', f'v{version()}',
        '--notes', notes((ROOT / 'CHANGELOG.md').read_text(), version()), '--generate-notes')
    tap()


def tap():
    """Point the cask at the file that GitHub serves, not at the local copy."""
    tag = f'v{version()}'
    with tempfile.TemporaryDirectory(prefix='amcp-tap-') as directory:
        run('gh', 'release', 'download', tag, '--repo', REPOSITORY, '--pattern', f'AMCP-{version()}.zip', '--dir', directory)
        checksum = hashlib.sha256((Path(directory) / f'AMCP-{version()}.zip').read_bytes()).hexdigest()
        checkout = Path(directory) / 'tap'
        run('gh', 'repo', 'clone', TAP, checkout, '--', '--quiet', '--depth', '1')
        (checkout / 'Casks/amcp.rb').write_text(cask(version(), checksum))
        run('git', 'add', 'Casks/amcp.rb', cwd=checkout)
        if not output('git', 'status', '--porcelain', cwd=checkout):
            print('The tap is up to date')
            return
        run('git', 'commit', '--quiet', '-m', f'amcp {version()}', cwd=checkout)
        run('git', 'push', 'origin', 'HEAD:main', cwd=checkout)
    print(f'Released {tag}: brew install --cask schovi/tap/amcp')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=['check', 'package', 'publish', 'tap'])
    parser.add_argument('--signing-identity', default='', help='for package; default: the best certificate in the keychain, else ad hoc')
    arguments = parser.parse_args()
    try:
        if arguments.action == 'package':
            package(arguments.signing_identity or signing_identity())
        else:
            {'check': check, 'publish': publish, 'tap': tap}[arguments.action]()
    except (OSError, RuntimeError, subprocess.CalledProcessError) as error:
        raise SystemExit(f'AMCP: {error}')


if __name__ == '__main__':
    main()
