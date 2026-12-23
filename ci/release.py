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
        "tag": "otf-iphone-2026-12-23",
        "title": "OTF for iPhone",
        "run": "51370127399",
        "commit": "77f60d12dfd3d99adbe7ce841fc0470e59f87915",
        "artifact": "OTF-IPAs-all-tests-passed",
        "files": {
            "OtfProof.ipa": "72b653ca99aace6f5ab589d9514ede3a80086e380c02e73ce7fe1a4634e7f248",
            "OtfSpike.ipa": "5eb31f6e9e4fd51d8ffe717db0c6e516cab2905207c330896b864e798e96d117",
        },
        "patterns": {**ALWAYS, **OURS},
        "notes": "Tested build of commit 77f60d1.\nOtfSpike.ipa is the test app; OtfProof.ipa is the real one.",
        "latest": True,
    },
    {
        "tag": "sidestore-otf-0.7.0-otf.3",
        "title": "SideStore with HealthKit (unofficial)",
        "run": "51188230897",
        "artifact": "SideStore-otf-tests-passed",
        "files": {
            "SideStore-0.7.0-otf.3.ipa": "7d5a9b96ab7e94d00e51eafed14db940148344649100f41823c6b34f289dfc4b",
        },
        "patterns": ALWAYS,
        "source": "5ff17f3def0db87547f26ab3591ac1386705de85",
        "commit": "5ff17f3def0db87547f26ab3591ac1386705de85",
        "notes": "Unofficial, modified SideStore. Not made or endorsed by the SideStore team. AGPL-3.0.\n"
                 "Source: https://github.com/{repo}/tree/5ff17f3def0db87547f26ab3591ac1386705de85 "
                 "(patches on https://github.com/SideStore/SideStore/commit/452e5f97796e8feae1725e7b15f4b1b0923c8a08)",
        "latest": False,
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
