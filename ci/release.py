#!/usr/bin/env python3
"""Turn already tested CI artifacts into releases. Publishes nothing unless every check passes.
Always exits 0; the outcome is in the annotations."""
import glob
import hashlib
import io
import os
import re
import subprocess
import tempfile
import zipfile

REPO = os.environ.get("GITHUB_REPOSITORY", "")

# Never print what matched: the logs are public.
ALWAYS = {
    "private key": rb"-----BEGIN [A-Z ]*PRIVATE KEY-----\s*[A-Za-z0-9+/=]{40}",
    "access token": rb"(?<![A-Za-z0-9_-])(?:gh[pousr]_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{50}|AKIA[0-9A-Z]{16}|sk-ant-[A-Za-z0-9_-]{32}|sk-(?:proj-)?[A-Za-z0-9]{32})",
}
# Our own apps carry no addresses and no codes. Upstream SideStore legitimately holds author addresses.
OURS = {
    "email address": rb"[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*\.(?:com|net|org|io|ee|me|co|uk|dev|app)\b",
    "code-like UUID": rb"[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}",
}


def scan(data, patterns, where="", depth=0):
    """Problems inside a zip, nested zips included."""
    hits = []
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        for name in z.namelist():
            if name.endswith("/"):
                continue
            body = z.read(name)
            label = where + name
            if name.endswith(".mobileprovision"):
                hits.append(f"provisioning profile: {label}")
            for kind, pattern in patterns.items():
                if re.search(pattern, body):
                    hits.append(f"{kind}: {label}")
            if depth < 2 and body[:4] == b"PK\x03\x04":
                hits += scan(body, patterns, label + "!", depth + 1)
    return hits


RELEASES = [
    {
        "tag": "sidestore-otf-0.7.0-otf.5",
        "title": "SideStore with HealthKit 0.7.0-otf.5 (unofficial)",
        "run": "51771651577",
        "artifact": "SideStore-otf-tests-passed",
        "files": {
            "SideStore-0.7.0-otf.5.ipa": "89c78ed17930fb3aa7bf34ba2467a36aeba9043d368427f7c8478f66ed83a36a",
        },
        "patterns": ALWAYS,
        "source": "83f69fb4b32902a9234e641a9f39b0f2cf9f2b15",
        "commit": "83f69fb4b32902a9234e641a9f39b0f2cf9f2b15",
        "notes": "Unofficial, modified SideStore. Not made or endorsed by the SideStore team. AGPL-3.0.\n"
                 "Source: https://github.com/{repo}/tree/83f69fb4b32902a9234e641a9f39b0f2cf9f2b15 "
                 "(patches on https://github.com/SideStore/SideStore/commit/452e5f97796e8feae1725e7b15f4b1b0923c8a08)\n"
                 "After an install by siboot it takes over siboot's sign-in identity and signing certificate, "
                 "so that nothing has to be revoked. The revoke boxes say what revoking does.\n"
                 "Unit tests, build and package checks passed. Not tried against Apple or on a phone.",
        "latest": False,
    },
    {
        "tag": "otf-iphone-2026-12-25",
        "title": "OTF for iPhone",
        "run": "51747291968",
        "commit": "c36678708157bfe20c64eb62ceb17b59af95fd63",
        "artifact": "OTF-IPAs-all-tests-passed",
        "files": {
            "OtfProof.ipa": "f959a7f8efb0f146cf6dc2ba558490b5ea5ebf3cfbbd43bd9fbba9fc90a18530",
            "OtfSpike.ipa": "17479146d74d0b47d92644b8849c86c289ed578ddcebc3848057b380b5163ef1",
        },
        "patterns": {**ALWAYS, **OURS},
        "notes": "Build of commit c366787. OtfSpike.ipa is the test app; OtfProof.ipa is the real one.\n"
                 "Simulator tests passed: unit 90/90, app 8/8, renewal card 2/2. Not yet tried on a real iPhone.",
        "latest": True,
    },
]

# Older releases that stay downloadable but must say they were replaced. Edited only once
# the replacement is out.
REPLACED = {
    "sidestore-otf-0.7.0-otf.4": "Replaced by sidestore-otf-0.7.0-otf.5.\n"
                                 "Unofficial, modified SideStore. Not made or endorsed by the SideStore team. AGPL-3.0.\n"
                                 "Source: https://github.com/onyxxpointers/otf-ios-proof/tree/5f5ed7721b0f3e9893636c3001b054ffa8990287 "
                                 "(patches on https://github.com/SideStore/SideStore/commit/452e5f97796e8feae1725e7b15f4b1b0923c8a08)",
    "otf-iphone-2026-12-24b": "Replaced by otf-iphone-2026-12-25.",
}


def run(*args):
    return subprocess.run(args, check=True, capture_output=True, text=True).stdout


def publish(release):
    folder = tempfile.mkdtemp()
    run("gh", "run", "download", release["run"], "-R", REPO, "-n", release["artifact"], "-D", folder)
    paths, problems = [], []
    for name, want in release["files"].items():
        found = glob.glob(os.path.join(folder, "**", name), recursive=True)
        if len(found) != 1:
            return f"NOT PUBLISHED: {name} found {len(found)} times"
        with open(found[0], "rb") as f:
            data = f.read()
        if hashlib.sha256(data).hexdigest() != want:
            return f"NOT PUBLISHED: {name} checksum differs"
        problems += scan(data, release["patterns"], name + "!")
        paths.append(found[0])
    if problems:
        return "NOT PUBLISHED: " + "; ".join(sorted(set(problems))[:8])
    notes = release["notes"].format(repo=REPO)
    if "source" in release:
        info = glob.glob(os.path.join(folder, "**", "BUILD-INFO.txt"), recursive=True)
        built = open(info[0]).read() if info else ""
        link = f"https://github.com/{REPO}/tree/{release['source']}"
        if "AGPL-3.0" not in built or link not in built or link not in notes:
            return "NOT PUBLISHED: AGPL source link missing or differs from the build record"
    create = ["gh", "release", "create", release["tag"], *paths, "-R", REPO,
              "--title", release["title"], "--notes", notes, f"--latest={str(release['latest']).lower()}"]
    try:
        run(*create, "--target", release["commit"])
        where = "tag on the built commit"
    except subprocess.CalledProcessError as e:
        # The job token may not create a tag on a commit whose workflows differ from main.
        if "403" not in e.stderr and "workflow" not in e.stderr.lower():
            raise
        run(*create)
        where = "tag on the default branch, the built commit is only named in the notes"
    return f"PUBLISHED, checksums and content checks passed, {where}"


def main():
    for release in RELEASES:
        try:
            result = publish(release)
        except subprocess.CalledProcessError as e:
            result = f"ERROR: {' '.join(e.cmd[:3])}: {e.stderr.strip()[:300]}"
        except Exception as e:  # a red run would email the owner
            result = f"ERROR: {type(e).__name__}: {str(e)[:300]}"
        result = result.replace("%", "%25").replace("\n", " ")
        print(f"::notice title=release {release['tag']}::{result}")
        if not result.startswith("PUBLISHED"):
            return
    for tag, notes in REPLACED.items():
        try:
            run("gh", "release", "edit", tag, "-R", REPO, "--notes", notes)
            result = "notes edited"
        except subprocess.CalledProcessError as e:
            result = f"ERROR: {e.stderr.strip()[:300]}".replace("%", "%25").replace("\n", " ")
        print(f"::notice title=release {tag}::{result}")


if __name__ == "__main__":
    main()
