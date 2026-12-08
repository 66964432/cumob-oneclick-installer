"""Configure only the Antigravity Gemini gateway; never install media tooling."""

import argparse
import json
import os
from pathlib import Path
import re
import stat
import sys
import tempfile
from urllib.error import HTTPError, URLError
from urllib.parse import quote, urlencode
from urllib.request import HTTPRedirectHandler, Request, build_opener


ORIGINS = ("https://api.cumob.com", "https://api.cumob.cn")
MAX_RESPONSE = 1024 * 1024
MODEL_NAME = re.compile(r"models/([A-Za-z0-9][A-Za-z0-9_.-]{0,127})\Z")


class ConfigError(Exception):
    pass


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *_args, **_kwargs):
        return None


def cumob_origin(url):
    return next((origin for origin in ORIGINS if url.rstrip("/") in (origin, origin + "/v1")), "")


def fetch_json(origin, path, key):
    if origin not in ORIGINS:
        raise ConfigError("The Antigravity gateway must use a supported CUMOB HTTPS domain.")
    request = Request(origin + path, headers={"Accept": "application/json", "x-goog-api-key": key})
    try:
        with build_opener(NoRedirect()).open(request, timeout=20) as response:
            data = response.read(MAX_RESPONSE + 1)
    except HTTPError as exc:
        status = exc.code
        exc.close()
        raise ConfigError(f"Gemini model discovery failed (HTTP {status}; redirects are not followed).") from None
    except (URLError, OSError, ValueError):
        raise ConfigError("Gemini model discovery failed (network error or timeout).") from None
    if len(data) > MAX_RESPONSE:
        raise ConfigError("The Gemini model response exceeds 1 MiB.")
    try:
        return json.loads(data)
    except (ValueError, RecursionError):
        raise ConfigError("The Gemini model response is not valid JSON.") from None


def model_id(resource):
    if not isinstance(resource, dict):
        return None
    name = resource.get("name")
    methods = resource.get("supportedGenerationMethods")
    match = MODEL_NAME.fullmatch(name) if isinstance(name, str) else None
    if match and isinstance(methods, list) and "generateContent" in methods:
        return match.group(1)
    return None


def discover_default(origin, key, existing):
    ids = {}
    token = ""
    seen_tokens = set()
    for _ in range(32):
        query = {"pageSize": 1000}
        if token:
            query["pageToken"] = token
        page = fetch_json(origin, "/v1beta/models?" + urlencode(query), key)
        if not isinstance(page, dict) or not isinstance(page.get("models"), list):
            raise ConfigError("The Gemini model list has an invalid format.")
        for resource in page["models"]:
            name = model_id(resource)
            if name:
                ids[name] = None
        token = page.get("nextPageToken", "")
        if not isinstance(token, str) or len(token) > 2048 or token in seen_tokens:
            raise ConfigError("The Gemini model list returned an invalid page token.")
        if not token:
            break
        seen_tokens.add(token)
    else:
        raise ConfigError("The Gemini model list exceeded the pagination limit.")
    if not ids:
        raise ConfigError("No usable Gemini conversation model is available for this API Key.")
    selected = next((name for name in (existing, "gemini-4-argon") if name in ids), next(iter(ids)))
    if model_id(fetch_json(origin, "/v1beta/models/" + quote(selected, safe=""), key)) != selected:
        raise ConfigError("The selected Gemini model could not be verified.")
    return selected


def read_config(path):
    if path.is_symlink() or (path.exists() and not path.is_file()):
        raise ConfigError("The Antigravity config must be a regular file, not a symlink.")
    if not path.exists():
        return None
    return path.read_bytes()


def parse_config(original):
    try:
        data = json.loads(original.decode("utf-8-sig")) if original is not None else {}
    except (ValueError, RecursionError):
        raise ConfigError("Antigravity config.json is invalid JSON. Repair it before installing.") from None
    if not isinstance(data, dict) or any(not isinstance(data.get(field, {}), dict) for field in ("gateway", "models")):
        raise ConfigError("Antigravity config.json and its gateway/models fields must be JSON objects.")
    return data


def write_config(path, original, value):
    if read_config(path) != original:
        raise ConfigError("Antigravity config.json changed during installation. Quit Antigravity and retry.")
    if original == value and stat.S_IMODE(path.stat().st_mode) == 0o600:
        return None
    path.parent.mkdir(parents=True, exist_ok=True)
    backup = None
    if original is not None:
        with tempfile.NamedTemporaryFile(dir=path.parent, prefix="config.cumob-backup-", suffix=".json", delete=False) as stream:
            backup = stream.name
            stream.write(original)
    temporary = None
    try:
        with tempfile.NamedTemporaryFile(dir=path.parent, prefix=".cumob-config-", delete=False) as stream:
            temporary = Path(stream.name)
            stream.write(value)
        if read_config(path) != original:
            raise ConfigError("Antigravity config.json changed during installation. Quit Antigravity and retry.")
        os.replace(temporary, path)
    finally:
        if temporary is not None and temporary.exists():
            temporary.unlink()
    return backup


def configure(path, requested_url, key, interactive=False, replace_gateway=False):
    original = read_config(path)
    data = parse_config(original)
    gateway = data.setdefault("gateway", {})
    models = data.setdefault("models", {})
    previous_url = gateway.get("url", "")
    if not isinstance(previous_url, str):
        raise ConfigError("gateway.url in Antigravity config.json must be a string.")
    previous_origin = cumob_origin(previous_url)
    origin = cumob_origin(requested_url) if requested_url else (previous_origin or ORIGINS[0])
    if not origin:
        raise ConfigError("CUMOB_BASE_URL must use https://api.cumob.com or https://api.cumob.cn.")
    if interactive and not requested_url:
        choice = input(f"CUMOB gateway: 1) {ORIGINS[0]}  2) {ORIGINS[1]}  [Enter: {origin}] ").strip()
        if choice in ("1", "2"):
            origin = ORIGINS[int(choice) - 1]
        elif choice:
            raise ConfigError("Select gateway 1 or 2, or press Enter to keep the default.")
    if previous_url.strip() and not previous_origin and not replace_gateway:
        if not interactive or input("Replace the existing non-CUMOB Antigravity gateway? [y/N] ").strip().lower() != "y":
            raise ConfigError("Existing Antigravity gateway was not replaced. Use --replace-antigravity-gateway to allow it.")
    if not key and previous_origin == origin and isinstance(gateway.get("apiKey"), str):
        key = gateway["apiKey"]
    if not re.fullmatch(r"[!-~]+", key):
        raise ConfigError("Provide a CUMOB API Key, or reuse a valid Key from the same CUMOB gateway.")
    existing = models.get("defaultModelId")
    selected = discover_default(origin, key, existing if isinstance(existing, str) else "")
    gateway.update(apiKey=key, enabled=True, url=origin, wireProtocol="genai")
    models["defaultModelId"] = selected
    result = (json.dumps(data, indent=2, ensure_ascii=False) + "\n").encode("utf-8")
    backup = write_config(path, original, result)
    print(f"Antigravity config: {path}\nGateway: {origin}\nDefault Gemini model: {selected}")
    if backup:
        print(f"Antigravity backup: {backup}")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("config_path", type=Path)
    parser.add_argument("--interactive", action="store_true")
    parser.add_argument("--replace-gateway", action="store_true")
    args = parser.parse_args()
    try:
        configure(args.config_path.expanduser(), os.environ.get("CUMOB_ANTIGRAVITY_URL", ""),
                  os.environ.get("CUMOB_INSTALL_API_KEY", ""), args.interactive, args.replace_gateway)
    except ConfigError as exc:
        print(f"Antigravity: {exc}", file=sys.stderr)
        return 1
    except (OSError, EOFError, ValueError, RecursionError):
        print("Antigravity: could not safely read or write config.json. Quit Antigravity and check file permissions.", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
