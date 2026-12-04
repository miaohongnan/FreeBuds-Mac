#!/usr/bin/env python3
"""Push local files to a GitHub repo through the REST Git Data API.

Used because this machine cannot reach github.com (only api/uploads work),
so `git push` is impossible.

Env:
  GH_TOKEN   personal access token with repo scope
  GH_REPO    owner/name
  GH_ROOT    local directory to upload (defaults to cwd)

Usage:
  python3 gh_push.py --branch main --message "..." [--release v1.1.0 --asset path]
"""
import argparse
import base64
import json
import os
import sys
import urllib.error
import urllib.parse
import urllib.request

API = "https://api.github.com"
UA = "freebuds-push-script"

TOKEN = os.environ.get("GH_TOKEN", "")
REPO = os.environ.get("GH_REPO", "")
ROOT = os.environ.get("GH_ROOT") or os.getcwd()

SKIP_DIRS = {".git", "build", ".build", "node_modules", ".DS_Store"}
SKIP_FILES = {".DS_Store"}


class HttpError(Exception):
    def __init__(self, code, detail):
        super().__init__(f"HTTP {code}: {detail[:300]}")
        self.code = code


def call(method, url, payload=None, raw=False, extra_headers=None, body=None):
    headers = {
        "Authorization": f"Bearer {TOKEN}",
        "Accept": "application/vnd.github+json",
        "User-Agent": UA,
    }
    if extra_headers:
        headers.update(extra_headers)
    data = None
    if body is not None:
        data = body
        headers.setdefault("Content-Length", str(len(body)))
    elif payload is not None:
        data = json.dumps(payload).encode()
        headers["Content-Type"] = "application/json"
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=120) as resp:
            body = resp.read()
            return body if raw else (json.loads(body) if body else None)
    except urllib.error.HTTPError as exc:
        raise HttpError(exc.code, exc.read().decode("utf-8", "replace"))


def collect_files():
    out = []
    for dirpath, dirnames, filenames in os.walk(ROOT):
        dirnames[:] = [d for d in dirnames if d not in SKIP_DIRS]
        for name in filenames:
            if name in SKIP_FILES:
                continue
            full = os.path.join(dirpath, name)
            rel = os.path.relpath(full, ROOT).replace(os.sep, "/")
            out.append((rel, full))
    return sorted(out)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--branch", default="main")
    ap.add_argument("--message", required=True)
    ap.add_argument("--release")
    ap.add_argument("--asset")
    ap.add_argument("--target", default="")
    args = ap.parse_args()

    if not TOKEN or not REPO:
        print("缺少 GH_TOKEN / GH_REPO")
        return 1

    files = collect_files()
    print(f"待上传 {len(files)} 个文件：")
    for rel, _ in files:
        print("   ", rel)

    # 父提交
    ref = call("GET", f"{API}/repos/{REPO}/git/ref/heads/{args.branch}")
    parent = ref["object"]["sha"]
    commit = call("GET", f"{API}/repos/{REPO}/git/commits/{parent}")
    base_tree = commit["tree"]["sha"]
    print(f"父提交 {parent[:7]}  tree {base_tree[:7]}")

    # blob
    entries = []
    for rel, full in files:
        content = open(full, "rb").read()
        blob = call("POST", f"{API}/repos/{REPO}/git/blobs",
                    {"content": base64.b64encode(content).decode("ascii"), "encoding": "base64"})
        entries.append({"path": rel, "mode": "100644", "type": "blob", "sha": blob["sha"]})
        print(f"  blob {rel} -> {blob['sha'][:7]}")

    tree = call("POST", f"{API}/repos/{REPO}/git/trees",
                {"base_tree": base_tree, "tree": entries})
    print(f"tree {tree['sha'][:7]}")

    new_commit = call("POST", f"{API}/repos/{REPO}/git/commits",
                      {"message": args.message, "tree": tree["sha"], "parents": [parent]})
    print(f"commit {new_commit['sha'][:7]}")

    call("PATCH", f"{API}/repos/{REPO}/git/refs/heads/{args.branch}",
         {"sha": new_commit["sha"], "force": False})
    print(f"分支 {args.branch} 已更新")

    if args.release:
        try:
            rel = call("GET", f"{API}/repos/{REPO}/releases/tags/{args.release}")
            print(f"Release {args.release} 已存在（id={rel['id']}），只补资产")
        except HttpError as exc:
            if exc.code != 404:
                raise
            rel = call("POST", f"{API}/repos/{REPO}/releases", {
                "tag_name": args.release,
                "target_commitish": new_commit["sha"],
                "name": args.release,
                "body": args.target,
                "draft": False,
                "prerelease": False,
            })
            print(f"Release {args.release} 已创建")

        if args.asset:
            name = os.path.basename(args.asset)
            data = open(args.asset, "rb").read()
            for a in rel.get("assets", []):
                if a["name"] == name:
                    call("DELETE", f"{API}/repos/{REPO}/releases/assets/{a['id']}")
                    print("  删除同名旧资产")
            url = f"https://uploads.github.com/repos/{REPO}/releases/{rel['id']}/assets?name={urllib.parse.quote(name)}"
            asset = call("POST", url, extra_headers={"Content-Type": "application/zip"}, body=data)
            print("  资产上传完成:", asset["name"], asset["size"], "B")
    return 0


if __name__ == "__main__":
    sys.exit(main())
