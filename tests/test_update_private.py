"""Glide's private release feed: the GitHub token goes to the API host only,
and release files are fetched through their API URLs. No network: the HTTPS
connection is replaced with a recorder."""

import http.client
import subprocess
from types import SimpleNamespace

import pytest

from freefall import update
from freefall.update import Feed, UpdateError

TOKEN = "gho_" + "a" * 36


class FakeConn:
    calls: list = []
    script: list = []  # (status, headers, body) per request

    def __init__(self, host, port=None, timeout=None, context=None):
        self.host = host
        self.headers = {}
        self.path = ""

    def putrequest(self, method, path, skip_accept_encoding=False):
        self.path = path

    def putheader(self, k, v):
        self.headers[k] = v

    def endheaders(self):
        FakeConn.calls.append((self.host, self.path, dict(self.headers)))

    def getresponse(self):
        status, headers, body = FakeConn.script.pop(0)
        return SimpleNamespace(status=status, getheader=lambda k: headers.get(k), read=_reader(body))

    def close(self):
        pass


def _reader(body: bytes):
    chunks = [body, b""]
    return lambda n=-1: chunks.pop(0) if chunks else b""


@pytest.fixture
def fake(monkeypatch):
    FakeConn.calls, FakeConn.script = [], []
    monkeypatch.setattr(http.client, "HTTPSConnection", FakeConn)
    return FakeConn


def test_token_goes_to_the_api_host_only(fake):
    feed = Feed(token=TOKEN)
    fake.script = [
        (302, {"Location": "https://objects.githubusercontent.com/x?sig=1"}, b""),
        (200, {}, b"payload"),
    ]
    assert update.fetch(feed, "https://api.github.com/repos/badsoorat/glide/releases/assets/1", 1000) == b"payload"
    (api_host, _, api_headers), (dl_host, _, dl_headers) = fake.calls
    assert api_host == "api.github.com" and api_headers["Authorization"] == f"Bearer {TOKEN}"
    assert dl_host == "objects.githubusercontent.com" and "Authorization" not in dl_headers


def test_no_token_sends_no_authorization(fake):
    fake.script = [(200, {}, b"[]")]
    update.fetch(Feed(), Feed().releases_api, 1000)
    assert "Authorization" not in fake.calls[0][2]


def test_token_is_never_in_repr():
    assert TOKEN not in repr(Feed(token=TOKEN))


def test_private_repo_without_sign_in_says_what_to_do(fake):
    fake.script = [(404, {}, b"")]
    with pytest.raises(UpdateError, match="releases are private"):
        update.fetch(Feed(), Feed().releases_api, 1000)


def test_private_files_come_from_their_api_urls(fake, monkeypatch):
    feed = Feed(token=TOKEN)
    release = {
        "tag_name": "v9.0.0",
        "draft": False,
        "prerelease": False,
        "assets": [
            {"name": update.MANIFEST_NAME, "url": "https://api.github.com/repos/badsoorat/glide/releases/assets/11"},
            {"name": update.SIGNATURE_NAME, "url": "https://api.github.com/repos/badsoorat/glide/releases/assets/12"},
        ],
    }
    import json

    fake.script = [(200, {}, json.dumps([release]).encode()), (200, {}, b"{}"), (200, {}, b"sig")]
    monkeypatch.setattr(update, "verify_signature", lambda *a: (_ for _ in ()).throw(UpdateError("stop here")))
    with pytest.raises(UpdateError, match="stop here"):
        update._find(feed, (0, 1, 0), "macos-arm64", [b"k" * 32], 5)
    paths = [p for _, p, _ in fake.calls]
    assert paths[1].endswith("/releases/assets/11") and paths[2].endswith("/releases/assets/12")


def test_github_token_reads_the_owner_account(monkeypatch, tmp_path):
    seen = {}

    def run(argv, **kw):
        seen["argv"] = argv
        return subprocess.CompletedProcess(argv, 0, stdout=TOKEN + "\n", stderr="")

    from freefall.providers import chatgpt

    monkeypatch.setattr(chatgpt, "trusted_executable", lambda p: p if p.endswith("/gh") else None)
    assert update.github_token("badsoorat/glide", run=run) == TOKEN
    assert seen["argv"][1:] == ["auth", "token", "--hostname", "github.com", "--user", "badsoorat"]

    def bad(argv, **kw):
        return subprocess.CompletedProcess(argv, 1, stdout="", stderr="no account")

    assert update.github_token("badsoorat/glide", run=bad) is None
