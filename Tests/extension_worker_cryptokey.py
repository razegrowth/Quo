#!/usr/bin/env python3
"""A worker that tries to persist a CryptoKey must stay responsive.

Adapted from Search 23501545 for the NordPass popup freeze. Run
`./build.sh debug` then `python3 Tests/extension_worker_cryptokey.py`.
The probe uses a temporary copy of the app and a local MV3 extension.
"""
import json
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("extension-worker-cryptokey")
BUNDLE = "com.officecommun.search.cryptokey"
work = Path(tempfile.mkdtemp(prefix="search-cryptokey-"))
NAME = "KeyStore"

FILES = {
    "manifest.json": json.dumps({"manifest_version": 3, "name": NAME, "version": "1.0",
                                 "background": {"service_worker": "bg.js"}}),
    "bg.js": """
const database = new Promise((resolve, reject) => {
  const request = indexedDB.open("keys", 1);
  request.onupgradeneeded = () => request.result.createObjectStore("k");
  request.onsuccess = () => resolve(request.result);
  request.onerror = () => reject(request.error);
});

async function write(method) {
  const key = method === "plain" ? null :
    await crypto.subtle.generateKey({ name: "AES-GCM", length: 256 }, false, ["encrypt"]);
  const db = await database;
  const tx = db.transaction("k", "readwrite");
  const store = tx.objectStore("k");
  if (method === "plain") {
    const record = { plain: [1, "two", new Uint8Array(3)] };
    record.self = record;
    store.put(record, "v");
  } else if (method === "put") {
    store.put({ nested: [key] }, "v");
  } else if (method === "add") {
    store.add(new Map([[key, true]]), "another");
  } else if (method === "update") {
    await new Promise((resolve, reject) => {
      const request = store.openCursor();
      request.onsuccess = () => {
        try { request.result.update(new Set([key])); resolve(); }
        catch (error) { reject(error); }
      };
      request.onerror = () => reject(request.error);
    });
  }
  await new Promise((resolve, reject) => {
    tx.oncomplete = resolve;
    tx.onabort = () => reject(tx.error);
  });
  return "stored";
}
chrome.runtime.onMessage.addListener((method, sender, reply) => {
  write(method).then(reply, error => reply(error.name));
  return true;
});
""",
    "page.html": "<!doctype html><title>KeyStore</title>",
}


def probe_copy():
    app = work / "Search.app"
    shutil.copytree(Path(sv.ROOT, "build", "Search.app"), app, symlinks=True)
    subprocess.run(["/usr/libexec/PlistBuddy", "-c", f"Set :CFBundleIdentifier {BUNDLE}", str(app / "Contents/Info.plist")], check=True)
    (app / "Contents/embedded.provisionprofile").unlink(missing_ok=True)
    subprocess.run(["codesign", "-f", "-s", "-", "--entitlements", str(Path(sv.ROOT, "Search.entitlements")), "--deep", str(app)],
                   check=True, capture_output=True)
    return str(app)


def main():
    t = sv.T()
    folder = work / "ext"
    folder.mkdir()
    for name, body in FILES.items(): (folder / name).write_text(body)
    sv.APP = probe_copy()
    try:
        sv.setup(sidebar=True)
        sv.launch()
        sv.cmd({"do": "ext-answer", "answer": "yes"})
        sv.cmd({"do": "ext-folder", "path": str(folder), "yes": True})
        ext = None
        for _ in range(60):
            ext = next((x for x in sv.cmd({"do": "extensions"})["extensions"] if x["name"] == NAME and x["loaded"]), None)
            if ext: break
            time.sleep(0.5)
        t.ok("the extension loads", ext is not None)
        if not ext: return t
        tab = sv.cmd({"do": "ext-page", "id": ext["id"], "path": "page.html"})["id"]
        time.sleep(1.5)

        def ask(what):
            sv.ev(tab, f"window.R = 'waiting'; setTimeout(() => chrome.runtime.sendMessage({json.dumps(what)}, v => {{ window.R = String(v); }}), 50); 1")
            for _ in range(20):
                time.sleep(0.5)
                try: r = sv.ev(tab, "window.R")
                except RuntimeError as e: return f"page stopped answering: {e}"
                if r != "waiting": return r
            return "waiting"
        t.ok("plain values are stored", ask("plain") == "stored")
        for method in ("put", "add", "update"):
            result = ask(method)
            t.ok(f"{method} refuses a nested CryptoKey", result == "DataCloneError", result)
            if result != "DataCloneError": return t
        t.ok("the page still runs script", sv.ev(tab, "document.title") == NAME)
        t.ok("and the worker still answers", ask("plain") == "stored")
    finally:
        sv.finish()
        for kind in ("WebKit", "Caches", "HTTPStorages"):
            shutil.rmtree(Path.home() / "Library" / kind / BUNDLE, ignore_errors=True)
        shutil.rmtree(work, ignore_errors=True)
    return t


if __name__ == "__main__":
    result = main()
    result.done()
    sys.exit(1 if result.failed else 0)
