"""Offline transport fixture for the Python fallback integration test only."""
import io
import json
import os
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

if os.environ.get("CUMOB_TEST_CATALOG") or os.environ.get("CUMOB_TEST_GEMINI"):
    def gemini_model(name, method="generateContent"):
        return {"name": "models/" + name, "baseModelId": name, "supportedGenerationMethods": [method]}

    class FixtureOpener:
        def open(self, request, timeout):
            url = urllib.parse.urlsplit(request.full_url)
            assert url.netloc in ("api.cumob.com", "api.cumob.cn")
            assert url.scheme == "https"
            assert timeout == 20
            gemini = url.path.startswith("/v1beta/models")
            key = os.environ["CUMOB_TEST_EXPECTED_KEY"]
            if gemini:
                assert request.get_header("X-goog-api-key") == key
            else:
                assert url.path == "/v1/codex/models"
                assert request.get_header("Authorization") == "Bearer " + key
                assert urllib.parse.parse_qs(url.query)["client_version"] == [os.environ["CUMOB_CODEX_CLIENT_VERSION"]]
            if os.environ.get("CUMOB_TEST_REQUESTS"):
                with open(os.environ["CUMOB_TEST_REQUESTS"], "a") as output:
                    output.write(request.full_url + "\n")
            mode = os.environ.get("CUMOB_TEST_MODE")
            if mode in ("401", "redirect"):
                raise urllib.error.HTTPError(request.full_url, 401 if mode == "401" else 302, "fixture", {}, None)
            if mode == "timeout":
                raise TimeoutError("fixture")
            if mode == "invalid-json":
                return io.BytesIO(b"not JSON")
            if mode == "oversize":
                return io.BytesIO(b" " * (1024 * 1024 + 1))
            if gemini:
                if url.path == "/v1beta/models":
                    assert url.query in ("pageSize=1000", "pageSize=1000&pageToken=next")
                    if mode == "empty":
                        body = {"models": []}
                    elif url.query.endswith("pageToken=next"):
                        body = {"models": [gemini_model("gemini-4-argon")]}
                    else:
                        body = {"models": [gemini_model("gemini-media", "embedContent"), gemini_model("gemini-first-chat")]}
                        if mode != "fallback":
                            body["nextPageToken"] = "next"
                else:
                    assert url.path in ("/v1beta/models/gemini-4-argon", "/v1beta/models/gemini-first-chat")
                    body = gemini_model("missing" if mode == "wrong-detail" else url.path.rsplit("/", 1)[-1])
                return io.BytesIO(json.dumps(body).encode("utf-8"))
            return io.BytesIO(Path(os.environ["CUMOB_TEST_CATALOG"]).read_bytes())

    def build_fixture(*handlers):
        assert len(handlers) == 1
        assert handlers[0].redirect_request(None, None, 302, "", {}, "https://untrusted.invalid") is None
        return FixtureOpener()

    urllib.request.build_opener = build_fixture
