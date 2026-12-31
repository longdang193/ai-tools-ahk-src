"""Offline Windows native-host/AutoHotkey integration for subtitle translation.

Run with Python 3 (stdlib only). It compiles the actual NativeHost.cs and starts
a copy of the actual AI Tools entry point with unique registry key, receiver,
local app data, settings and loopback provider. Never touches live settings or
the Chrome registration and never contacts a real provider.
"""
import argparse
import ctypes
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess
import tempfile
import time
import winreg
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from threading import Thread

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--ahk", type=Path, default=Path(r"C:/Program Files/AutoHotkey/v2/AutoHotkey64.exe"))
args = parser.parse_args()
repo = Path(__file__).resolve().parents[1]
calls = []
results = ["你好", "đẹp", "😀", "true", "false", r"\u4F60"]
big_text = "中" * 3000
limit = 262144


class MockProvider(BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'
    def log_message(self, *_):
        pass

    def handle(self):
        try:
            super().handle()
        except (ConnectionResetError, ConnectionAbortedError):
            # Client can correctly abort a declared oversized response, or
            # close its HTTP/1.1 connection on shutdown.
            pass

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        gemini = "contents" in body
        prompt = body["contents"][0]["parts"][0]["text"] if gemini else body["messages"][-1]["content"]
        texts = json.loads(prompt.split("\n")[-1])
        calls.append((self.path, body, texts))
        mode = texts[0]
        if mode.startswith("http-error-"):
            self.send_response(int(mode.rsplit("-", 1)[-1]))
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        if mode == "pipe-cap":
            translated = [big_text] * len(texts)
        elif mode == "unicode":
            translated = results
        else:
            translated = ["OK " + x for x in texts]
        # Escaped inner JSON and escaped outer provider envelope: both layers
        # must preserve multilingual and literal true/false strings.
        content = json.dumps(translated, ensure_ascii=True)
        if mode == "count-mismatch":
            content = '["Only one"]'
        elif mode == "bad-json":
            content = '["Missing closing delimiter"'
        elif mode == "empty-response":
            content = ""
        elif mode == "wrapped-result":
            content = json.dumps({"translations": translated})
        if gemini:
            reply = {"candidates": [{"content": {"parts": [{"thought": True, "text": "hidden"}, {"text": content}]},
                                     "finishReason": "STOP"}]}
        else:
            if mode == "typed-result":
                content = [{"type": "reasoning", "text": "not a translation"}, {"type": "text", "text": content}]
            reply = {"choices": [{"message": {"content": content}, "finish_reason": "stop"}]}
        if mode in ("declared-cap", "raw-cap"):
            reply["padding"] = "x" * (limit + 1)
        raw = json.dumps(reply, ensure_ascii=True).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        if mode == "raw-cap":
            self.send_header("Transfer-Encoding", "chunked")
        else:
            self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        # A header-based early abort may close the socket while writing.
        try:
            if mode == "raw-cap":
                for offset in range(0, len(raw), 8192):
                    chunk = raw[offset:offset+8192]
                    self.wfile.write(f"{len(chunk):x}\r\n".encode() + chunk + b"\r\n")
                self.wfile.write(b"0\r\n\r\n")
            else:
                self.wfile.write(raw)
            self.wfile.flush()
        except (BrokenPipeError, ConnectionResetError, ConnectionAbortedError):
            pass


provider = ThreadingHTTPServer(("127.0.0.1", 0), MockProvider)
Thread(target=provider.serve_forever, daemon=True).start()
find_window = ctypes.windll.user32.FindWindowW
find_window.argtypes = [ctypes.c_wchar_p, ctypes.c_wchar_p]
find_window.restype = ctypes.c_void_p

with tempfile.TemporaryDirectory(prefix="ai-tools-subtitle-native-") as tmp:
    root = Path(tmp)
    for folder in ("lib", "res", "chrome-bridge"):
        shutil.copytree(repo / folder, root / folder)
    shutil.copyfile(repo / "AI-Tools.ahk", root / "AI-Tools-fixture.ahk")
    shutil.copyfile(repo / "settings.ini.default", root / "settings.ini.default")
    bridge = root / "lib" / "VocabularyChromeBridge.ahk"
    host_source = root / "chrome-bridge" / "NativeHost.cs"
    unique = "AI Tools Vocabulary Capture Bridge v1 fixture " + str(os.getpid())
    key = rf"Software\AI-Tools\SubtitleReviewTest-{os.getpid()}"
    real_key = r"HKCU\Software\Google\Chrome\NativeMessagingHosts\io.vocabularycapture.subtitle_mine"
    for file in (bridge, host_source):
        source = file.read_text(encoding="utf-8-sig")
        assert source.count("AI Tools Vocabulary Capture Bridge v1") == 1
        source = source.replace("AI Tools Vocabulary Capture Bridge v1", unique)
        if file == bridge:
            assert source.count(real_key) == 1
            source = source.replace(real_key, "HKCU\\" + key)
        file.write_text(source, encoding="utf-8")
    app_env = {**os.environ, "LOCALAPPDATA": str(root / "managed-cache")}
    host_dir = Path(app_env["LOCALAPPDATA"]) / "AI-Tools" / "SubtitleMineBridge"
    host = host_dir / "SubtitleMineBridge.exe"
    origin = "chrome-extension://jmndlcenklhmlgfgdidiebglicgnaocj/"
    manifest = host_dir / "host.json"
    app = None
    owns_registry = False

    def write_settings(gemini=False, independent=False):
        base = f"http://127.0.0.1:{provider.server_port}/"
        def endpoint(use_gemini):
            return base + ("generativelanguage.googleapis.com/{model}:generateContent" if use_gemini else "v1/chat/completions")
        mining_endpoint = endpoint(not gemini if independent else gemini)
        translation = (
            f"[mode_translation]\nendpoint={endpoint(gemini)}\napi_key=mock-translation-key\nmodel=translation-profile\n"
            "[subtitle_translation]\nmode=mode_translation\nmodel=translation-override\nprompt_system=TRANSLATION SYSTEM\n"
            if independent else "[subtitle_translation]\nmodel=wrong-override\nprompt_system=TRANSLATION SYSTEM\n"
        )
        (root / "settings.ini").write_text(
            "[settings]\ndefault_mode=mode_fixture\nconfirm_before_send=false\n"
            "mine_hotkey=^!+F12\nask_hotkey=^!+F8\nmenu_hotkey=^!+F11\ncancel_hotkey=^!+F10\n"
            f"[mode_fixture]\nendpoint={mining_endpoint}\napi_key=mock-key\nmodel=expensive-default\n"
            "[vocabulary_capture]\nmodel=cheap-override\nprompt_system=MINING SYSTEM\n"
            + translation + "[popup_menu]\n",
            encoding="utf-8",
        )

    def start_app():
        global app
        app = subprocess.Popen(
            [str(args.ahk), "/ErrorStdOut", str(root / "AI-Tools-fixture.ahk")],
            cwd=root, env=app_env, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
            creationflags=subprocess.CREATE_NO_WINDOW,
        )
        deadline = time.monotonic() + 10
        while time.monotonic() < deadline:
            if host.is_file() and find_window("AutoHotkeyGUI", unique):
                return
            assert app.poll() is None, app.communicate()
            time.sleep(.1)
        raise AssertionError("Native receiver did not initialize")

    def stop_app():
        global app
        if app:
            app.terminate()
            app.wait(timeout=5)
            app = None

    def native(texts):
        payload = {"type": "translate", "source": "de", "target": "en", "texts": texts}
        raw = json.dumps(payload, ensure_ascii=False).encode()
        start = time.monotonic()
        result = subprocess.run(
            [str(host), origin], input=struct.pack("<I", len(raw)) + raw,
            capture_output=True, timeout=35, creationflags=subprocess.CREATE_NO_WINDOW,
        )
        assert not result.stderr, result.stderr
        length = struct.unpack("<I", result.stdout[:4])[0]
        assert length == len(result.stdout) - 4
        return json.loads(result.stdout[4:]), time.monotonic() - start

    try:
        try:
            with winreg.OpenKey(winreg.HKEY_CURRENT_USER, key):
                raise AssertionError("Existing fixture registration; refuse to touch")
        except FileNotFoundError:
            pass
        with winreg.CreateKey(winreg.HKEY_CURRENT_USER, key) as handle:
            winreg.SetValueEx(handle, None, 0, winreg.REG_SZ, str(manifest))
            owns_registry = True
        for gemini in (False, True):
            write_settings(gemini)
            start_app()
            unicode_inputs = ["unicode", "true", "false", "你好", "đẹp", "😀"]
            answer, elapsed = native(unicode_inputs)
            assert answer == {"status": "ok", "texts": results}, answer
            path, body, actual = calls[-1]
            assert actual == unicode_inputs, actual
            assert (path.endswith("/cheap-override:generateContent") if gemini else body["model"] == "cheap-override"), (path, body)
            assert "MINING SYSTEM" not in json.dumps(body)
            assert "TRANSLATION SYSTEM" in json.dumps(body)
            provider_name = "Gemini" if gemini else "OpenAI"
            print(f"PASS {provider_name} effective model, separate prompt, Unicode + literal string round trip ({elapsed:.2f}s)")
            for fixture,status in [("count-mismatch","translation_count_mismatch"),("bad-json","invalid_json"),("empty-response","empty_response"),("http-error-401","provider_auth"),("http-error-400","provider_rejected"),("http-error-429","rate_limited"),("http-error-503","provider_server_error")]:
                answer, elapsed = native([fixture, "second"])
                assert answer == {"status": status}, (fixture, answer, elapsed)
            for fixture in (["wrapped-result"] if gemini else ["wrapped-result", "typed-result"]):
                answer, elapsed = native([fixture,"second"])
                assert answer == {"status":"ok","texts":["OK "+fixture,"OK second"]}, (fixture, answer, elapsed)
            print(f"PASS {provider_name} precise errors, explicit structured response variants")

            # 7 rows fit transport; 8 rows have individually valid translations
            # but >65,536 bytes in UTF-8. Both paths must terminate promptly.
            answer, elapsed = native(["pipe-cap"] * 7)
            assert answer == {"status": "ok", "texts": [big_text] * 7}, (answer.get("status"), elapsed)
            answer, elapsed = native(["pipe-cap"] * 8)
            assert answer == {"status": "response_too_large"}, (answer, elapsed)
            print(f"PASS {provider_name} explicit pipe cap response ({elapsed:.2f}s)")
            for mode in ("declared-cap", "raw-cap"):
                answer, elapsed = native([mode])
                assert answer == {"status": "response_too_large"}, (answer, elapsed)
                print(f"PASS {provider_name} {mode} provider bytes rejected ({elapsed:.2f}s)")
            assert native(["after-errors"])[0] == {"status": "ok", "texts": ["OK after-errors"]}
            stop_app()
        for gemini in (False, True):
            write_settings(gemini, independent=True)
            start_app()
            answer, elapsed = native(["independent"])
            assert answer == {"status": "ok", "texts": ["OK independent"]}, answer
            path, body, actual = calls[-1]
            assert actual == ["independent"], actual
            assert (path.endswith("/translation-override:generateContent") if gemini
                    else path == "/v1/chat/completions" and body["model"] == "translation-override"), (path, body)
            assert "MINING SYSTEM" not in json.dumps(body)
            assert "TRANSLATION SYSTEM" in json.dumps(body)
            print(f"PASS {'Gemini' if gemini else 'OpenAI-compatible'} independent route with opposite mining provider ({elapsed:.2f}s)")
            stop_app()
    finally:
        stop_app()
        if owns_registry:
            winreg.DeleteKey(winreg.HKEY_CURRENT_USER, key)
        provider.shutdown()
        provider.server_close()
