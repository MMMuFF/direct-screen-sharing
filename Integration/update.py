"""Exercise the genuine macOS update transaction with local, disposable keys."""

import http.server
import os
import pathlib
import plistlib
import shutil
import subprocess
import tempfile
import threading
import time
import uuid

Path = pathlib.Path
archive = "Direct-Screen-Sharing.zip"
feed = "appcast.xml"


def run(*args, **kwargs):
    return subprocess.run(args, check=True, **kwargs)


def wait_for(condition, message, timeout=30):
    deadline = time.monotonic() + timeout
    while not condition():
        if time.monotonic() > deadline:
            raise RuntimeError(message)
        time.sleep(0.15)


def make_app(folder, template, version):
    app = folder / "Update Probe.app"
    contents = app / "Contents"
    (contents / "MacOS").mkdir(parents=True)
    plist = dict(template, CFBundleVersion=str(version),
                 CFBundleShortVersionString=f"1.0.{version}")
    (contents / "Info.plist").write_bytes(plistlib.dumps(plist))
    shutil.copy2("build/Probe", contents / "MacOS/Probe")
    run("ditto", "--noextattr", "--norsrc", "build/sparkle/Sparkle.framework",
        contents / "Frameworks/Sparkle.framework")
    run("bash", "Scripts/sign.sh", app, "-", stderr=subprocess.DEVNULL)
    return app


def exercise(root, mode, server, seed, key):
    root.mkdir()
    package = root / "release"
    package.mkdir()
    identifier = "org.directscreensharing.test." + uuid.uuid4().hex
    url = f"http://127.0.0.1:{server.server_port}/"
    info = plistlib.loads(Path("Info.plist").read_bytes())
    info.update(CFBundleIdentifier=identifier, CFBundleName="Update Probe",
                CFBundleExecutable="Probe", CFBundleDisplayName="Update Probe",
                SUFeedURL=url + feed, SUPublicEDKey=key, LSUIElement=True)
    info.pop("CFBundleIconFile", None)
    current = make_app(root, info, 1)
    offered = {"downgrade": 0, "same": 1}.get(mode, 2)
    next_app = make_app(package, info, offered)
    target = next_app / "Contents/Info.plist"
    public = root / "PublicKey"
    public.write_text(key)
    run("ditto", "-c", "-k", "--keepParent", next_app, package / archive)
    run("bash", "Scripts/appcast.sh", package, target, url + archive,
        env=dict(os.environ, DSS_SPARKLE_PRIVATE_KEY=seed))
    verify = ["build/Verify", package, url + archive, target, public]
    run(*verify)
    if mode == "bad-feed":
        file = package / feed
        file.write_bytes(file.read_bytes().replace(b"<title>", b"<title>Changed "))
    if mode == "bad-zip":
        file = package / archive
        blob = bytearray(file.read_bytes())
        blob[len(blob) // 2] ^= 1
        file.write_bytes(blob)
    if mode in ("bad-feed", "bad-zip"):
        if subprocess.run(verify).returncode == 0:
            raise RuntimeError("Verifier accepted tampered release")
    server.package = package
    server.mode = mode
    server.requests = []
    executable = current / "Contents/MacOS/Probe"
    process = subprocess.Popen([executable])
    try:
        def alive():
            if process.poll() is not None:
                raise RuntimeError(f"Probe exited early with {process.returncode}")
            if (root / "failed").exists():
                raise RuntimeError("Updater did not start")
            return True

        def check_request(expect_zip):
            wait_for(lambda: alive() and feed in server.requests, "No update check")
            if expect_zip:
                wait_for(lambda: alive() and archive in server.requests, "No ZIP request")

        def check_installed(expected):
            installed = plistlib.loads((current / "Contents/Info.plist").read_bytes())
            if installed["CFBundleVersion"] != str(expected):
                raise RuntimeError("Unexpected version on disk")
            run("codesign", "--verify", "--strict", "--deep", current)

        download = mode in ("good", "bad-zip", "interrupted")
        check_request(download)
        if mode != "good":
            time.sleep(5)
            alive()
            if not download and archive in server.requests:
                raise RuntimeError("Client downloaded an ineligible update")
            if (root / "staged").exists() or (root / "restarting").exists():
                raise RuntimeError("Client staged an invalid update")
            (root / "finish").touch()
            if process.wait(timeout=10) != 0:
                raise RuntimeError("Probe did not shut down cleanly")
            check_installed(1)
            if mode not in ("offline", "interrupted"):
                print("PASS", mode, "kept build 1", flush=True)
                return
            # Simulate the next launch when an automatic check is due. Only
            # the disposable, randomly named app's check date is changed.
            (root / "finish").unlink()
            run("defaults", "delete", identifier, "SULastCheckTime")
            server.mode = "good"
            server.requests = []
            process = subprocess.Popen([executable])
            check_request(True)

        wait_for(lambda: alive() and (root / "staged").exists(), "Update not staged")
        time.sleep(2.5)
        alive()
        if (root / "restarting").exists():
            raise RuntimeError("Interrupted an active session")
        (root / "quiet").touch()
        wait_for((root / "launched-2").exists, "New version did not launch")
        wait_for((root / "restored").exists, "Did not restore the prior state")
        process.wait(timeout=10)
        check_installed(2)
        print("PASS", mode, "installed build 2", flush=True)
    finally:
        if process.poll() is None:
            process.terminate()
            process.wait(timeout=10)
        subprocess.run(["defaults", "delete", identifier], stderr=subprocess.DEVNULL)


class Server(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        name = self.path.split("?")[0].lstrip("/")
        if name not in (feed, archive):
            self.send_error(404)
            return
        self.server.requests.append(name)
        if self.server.mode == "offline":
            self.send_error(503)
            return
        payload = (self.server.package / name).read_bytes()
        self.send_response(200)
        self.send_header("Content-Type", "application/xml" if name == feed else "application/zip")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        if self.server.mode == "interrupted" and name == archive:
            self.wfile.write(payload[:len(payload) // 3])
            self.close_connection = True
        else:
            self.wfile.write(payload)


if __name__ == "__main__":
    seed, key = subprocess.check_output(["swift", "-e", """
        import CryptoKit
        import Foundation
        let k = Curve25519.Signing.PrivateKey()
        print(k.rawRepresentation.base64EncodedString(),k.publicKey.rawRepresentation.base64EncodedString())
        """], text=True).split()
    with tempfile.TemporaryDirectory() as tmp, http.server.HTTPServer(("127.0.0.1", 0), Server) as srv:
        threading.Thread(target=srv.serve_forever, daemon=True).start()
        try:
            for mode in ["good", "bad-feed", "bad-zip", "same", "downgrade",
                         "offline", "interrupted"]:
                exercise(Path(tmp) / mode, mode, srv, seed, key)
        finally:
            srv.shutdown()
