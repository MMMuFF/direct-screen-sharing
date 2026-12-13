"""Sign locally. GitHub verifies and publishes the complete draft in one step."""

import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys
import tempfile


def output(*args):
    return subprocess.check_output(args, text=True).strip()


def run(*args, **kwargs):
    subprocess.run(args, check=True, **kwargs)


def require(ok, message):
    if not ok:
        raise SystemExit(message)


def api(path):
    return json.loads(output("gh", "api", f"repos/{repo}/{path}"))


def check_version():
    latest = output("gh", "release", "list", "--repo", repo, "--limit", "100",
                    "--exclude-drafts", "--exclude-pre-releases", "--json", "tagName,isLatest",
                    "--jq", ".[] | select(.isLatest) | .tagName")
    if not latest:
        # First stable release. Fail closed if there are already stable tags.
        stable = output("gh", "release", "list", "--repo", repo, "--limit", "1",
                        "--exclude-drafts", "--exclude-pre-releases", "--json", "tagName")
        require(json.loads(stable) == [], "Cannot determine the latest stable version.")
        return
    require(re.fullmatch(r"v\d+\.\d+\.\d+", latest), "Unexpected previous version.")
    before = plistlib.loads(subprocess.check_output(["git", "show", f"{latest}:Info.plist"]))
    old = tuple(map(int, latest[1:].split(".")))
    require(tuple(map(int, version.split("."))) > old and
            int(info["CFBundleVersion"]) > int(before["CFBundleVersion"]),
            "Increase both the version and the build number before releasing.")


def check_revision():
    require(api("commits/main")["sha"] == sha, "Release the current origin/main commit.")
    check_version()


def stage():
    require(not output("git", "status", "--porcelain"), "Commit and push the clean release first.")
    check_revision()
    assets = Path("build/releases", tag).resolve()
    # Build from just the committed source. No cached objects, signing keys,
    # local configuration, or unrelated working files can enter the bundle.
    with tempfile.TemporaryDirectory() as work:
        archive = Path(work) / "source.tar"
        run("git", "archive", "-o", archive, sha)
        run("tar", "-xf", archive, "-C", work)
        run("make", "all", "test", "test-update", cwd=work)
        run("infisical", "run", "--env=prod", "--path=/direct-screen-sharing",
            "--include-imports=false", "--expand=false", "--silent", "--telemetry=false",
            "--", "bash", "-c", 'cd "$1"; exec bash Scripts/package.sh "$2" "$3"',
            "package", work, repo, assets)
        run("bash", "Scripts/verify-release.sh", repo, assets, cwd=work)
    check_revision()
    run("gh", "release", "create", tag, "--repo", repo, "--target", sha, "--draft",
        "--title", f"Direct Screen Sharing {version}", "--notes-file", "Release/Notes.md",
        *[assets / name for name in names])
    draft = output("gh", "release", "view", tag, "--repo", repo, "--json", "databaseId",
                   "--jq", ".databaseId")
    require(draft.isdecimal(), "Draft saved. Could not determine its release ID.")
    print("Verified draft", draft, flush=True)
    run("gh", "workflow", "run", "release.yml", "--repo", repo,
        "--ref", "main", "-f", f"release_id={draft}")


def publish(draft_id):
    require(os.getenv("GITHUB_REF") == "refs/heads/main" and os.getenv("GITHUB_SHA") == sha,
            "Publish from GitHub Actions on main.")
    require(draft_id.isdecimal(), "Invalid release ID.")
    path = "releases/" + draft_id

    def draft_assets():
        d = api(path)
        require(d["draft"] and not d["prerelease"] and d["tag_name"] == tag and
                d["target_commitish"] == sha, "Wrong draft, tag or commit.")
        require(sorted(a["name"] for a in d["assets"]) == sorted(names), "Unexpected assets.")
        return {a["name"]: (a["id"], a["digest"]) for a in d["assets"]}

    check_revision()
    assets = draft_assets()
    with tempfile.TemporaryDirectory() as work:
        for name, (asset_id, digest) in assets.items():
            local = Path(work) / name
            with local.open("wb") as file:
                run("gh", "api", "-H", "Accept: application/octet-stream",
                    f"repos/{repo}/releases/assets/{asset_id}", stdout=file)
            require("sha256:" + hashlib.sha256(local.read_bytes()).hexdigest() == digest,
                    "The draft asset changed during download.")
        run("bash", "Scripts/verify-release.sh", repo, work)
    check_revision()
    require(assets == draft_assets(), "Draft changed. Verify it again.")
    run("gh", "api", "--silent", "--method", "PATCH", f"repos/{repo}/{path}",
        "-F", "draft=false", "-f", "make_latest=true")
    require(api("releases/latest")["id"] == int(draft_id), "Check latest release status.")
    print("Published", tag)


if __name__ == "__main__":
    info = plistlib.loads(Path("Info.plist").read_bytes())
    version = info["CFBundleShortVersionString"]
    require(re.fullmatch(r"\d+\.\d+\.\d+", version) and info["CFBundleVersion"].isdecimal(),
            "Use a numeric version and build number.")
    tag = "v" + version
    names = ["Direct-Screen-Sharing.zip", "appcast.xml"]
    sha = output("git", "rev-parse", "HEAD")
    repo = os.environ.get("GITHUB_REPOSITORY") or output(
        "gh", "repo", "view", "--json", "nameWithOwner", "--jq", ".nameWithOwner")
    if sys.argv[1:] == ["stage"]:
        stage()
    elif sys.argv[1:] == ["publish"]:
        publish(os.environ["DRAFT_ID"])
    else:
        raise SystemExit("Expected stage or publish")
