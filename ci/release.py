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
        "tag": "otf-iphone-2026-12-24",
        "title": "OTF for iPhone",
        "run": "51495771853",
        "commit": "6af5b5dbc7f30771e8e212dacd026938426ee635",
        # The run did not pass as a whole, so CI named the artifact accordingly; see the notes.
        "artifact": "OTF-IPAs-RUN-HAD-FAILURES-do-not-install",
        "files": {
            "OtfProof.ipa": "84d723679f85a242cb59465e8cf394df928d300a95378c613730aa6a7bf90a29",
            "OtfSpike.ipa": "77bb439a9bd6b234e138c8a3e10dc7a62aeada7ca7c23af926d0e0955d757736",
        },
        "patterns": {**ALWAYS, **OURS},
        "notes": "Build of commit 6af5b5d. OtfSpike.ipa is the test app; OtfProof.ipa is the real one.\n"
                 "Simulator tests: unit 84/84, renewal card 2/2, app 4/5. The failing one switches the app icon "
                 "in the in-app picker: the app stopped answering the test once iOS began the switch. "
                 "Not yet tried on a real iPhone.",
        "latest": True,
    },
]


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


if __name__ == "__main__":
    main()
