"""Run 修狗TV from its local debug runner and hot reload saved Dart files."""
import json
import os
import shutil
from pathlib import Path
import subprocess
import sys
import threading
import time
import ctypes

root = Path(__file__).resolve().parents[1]
runner = root / "build/windows/x64/runner/Debug/xiugou_tv.exe"
flutter = Path(r"D:\flutter_sdk\flutter")
java = r"D:\build_tools\jdk21\jdk-21.0.12.1+1"
work = root / ".build"
work.mkdir(exist_ok=True)
os.chdir(root)
os.environ.update(
    FLUTTER_ROOT=str(flutter), JAVA_HOME=java,
    PATH=java + r"\bin;" + str(flutter / "bin") + ";" + os.environ["PATH"],
    PUB_CACHE=r"D:\build_tools\pub-cache", PUB_HOSTED_URL="https://pub.flutter-io.cn",
    GRADLE_USER_HOME=r"D:\build_tools\gradle-home",
    ANDROID_HOME=r"D:\build_tools\android-sdk", ANDROID_SDK_ROOT=r"D:\build_tools\android-sdk",
    TEMP=r"D:\build_tools\tmp", TMP=r"D:\build_tools\tmp",
    FLUTTER_SUPPRESS_ANALYTICS="true",
)
ctypes.windll.kernel32.CreateMutexW.restype = ctypes.c_void_p
mutex = ctypes.windll.kernel32.CreateMutexW(None, False, "Local\\修狗TV-Windows-Live")
if ctypes.windll.kernel32.GetLastError() == 183:
    sys.exit(0)

log = (work / "windows-live.log").open("w", encoding="utf-8", buffering=1)
def report(message):
    print(time.strftime("%H:%M:%S"), message, file=log)

def sources():
    return {p:p.stat().st_mtime_ns for p in (root/"lib").rglob("*.dart") if p.is_file()}

def refresh_kernel(tool):
    # --use-application-binary boots the kernel bundled beside the EXE.
    # A hot reload cannot detect edits made before this session started.
    assets = runner.parent / "data/flutter_assets"
    kernel = assets / "kernel_blob.bin"
    inputs = sources()
    for folder in ("assets/fonts", "assets/icons"):
        for asset in (root / folder).glob("*.*"):
            inputs[asset] = asset.stat().st_mtime_ns
    for path in (root / "pubspec.yaml", root / ".dart_tool/package_config.json"):
        if path.is_file():
            inputs[path] = path.stat().st_mtime_ns
    if kernel.exists() and kernel.stat().st_mtime_ns >= max(inputs.values()):
        return
    report("Refreshing Windows Dart kernel")
    stage = work / "windows-live-assets"
    args = [*tool, "build", "bundle", "--debug", "--no-pub",
            "--target-platform=windows-x64", "--asset-dir=" + str(stage),
            "--depfile=" + str(work / "windows-live.d")]
    result = subprocess.run(args, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        text=True, encoding="utf-8", errors="replace", creationflags=subprocess.CREATE_NO_WINDOW)
    if result.returncode or not (stage / kernel.name).is_file():
        for line in result.stdout.splitlines():
            if "Error:" in line:
                report(line[:200])
        raise RuntimeError("Flutter Windows kernel refresh failed")
    # The existing runner needs updated font assets as well as the Dart code.
    for source in [stage / "FontManifest.json", stage / "AssetManifest.bin",
                   *(stage / "assets/fonts").glob("*.*"),
                   *(stage / "assets/icons").glob("*.png")]:
        if not source.is_file():
            continue
        target = assets / source.relative_to(stage)
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, target)
    temp = kernel.with_suffix(".new")
    shutil.copyfile(stage / kernel.name, temp)
    os.replace(temp, kernel)
    report("Windows Dart kernel current")

def ensure_debug_runtime():
    # The Debug EXE prefers its own runtime. Avoid the stale project-wide
    # fallback, which can lack roots required by HTTPS category requests.
    destination = runner.parent / "runtime/jre"
    store = Path("lib/security/cacerts")
    if (destination / store).is_file() and (destination / store).read_bytes() == (Path(java) / store).read_bytes():
        return
    report("Refreshing embedded Java runtime")
    import tempfile
    stage = Path(tempfile.mkdtemp(prefix="jlink-", dir=work))
    subprocess.run(["powershell.exe", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
                    "-File", str(root / "scripts/create_minimal_jre.ps1"),
                    "-OutputDir", str(stage / "jre")], check=True,
                   creationflags=subprocess.CREATE_NO_WINDOW)
    destination.parent.mkdir(parents=True, exist_ok=True)
    if destination.is_symlink() or os.path.isjunction(destination):
        raise RuntimeError("Refusing to replace a linked debug runtime")
    if destination.exists():
        destination.rename(stage / "previous")
    (stage / "jre").rename(destination)


def launch():
    args = [str(flutter/"bin/cache/dart-sdk/bin/dart.exe"), str(flutter/"bin/cache/flutter_tools.snapshot"),
            "--no-version-check", "run", "--machine", "-d", "windows", "--debug", "--no-pub"]
    reuse = runner.exists() and "--prepare" not in sys.argv
    ensure_debug_runtime()
    if reuse:
        refresh_kernel(args[:3])
        args.append("--use-application-binary=" + str(runner))
    report("Launching " + ("existing Debug EXE" if reuse else "Flutter debug session"))
    proc = subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT, text=True, encoding="utf-8", errors="replace",
        creationflags=subprocess.CREATE_NO_WINDOW)
    ready = threading.Event()
    busy = threading.Event()
    app_id = None

    def watch():
        sequence = 0
        # Wait for changes in the source tree without scanning it on every frame.
        kernel = ctypes.windll.kernel32
        notify = kernel.FindFirstChangeNotificationW
        notify.argtypes = [ctypes.c_wchar_p, ctypes.c_int, ctypes.c_ulong]
        notify.restype = ctypes.c_void_p
        handle = ctypes.c_void_p(notify(str(root/"lib"), True, 0x13))
        available = handle.value not in (None, ctypes.c_void_p(-1).value)
        baseline = sources()
        while proc.poll() is None:
            if not ready.wait(.5):
                continue
            if busy.is_set():
                time.sleep(.25)
                continue
            if sequence or not reuse:
                if available:
                    if kernel.WaitForSingleObject(handle, 1000) == 258:
                        continue
                    available = bool(kernel.FindNextChangeNotification(handle))
                time.sleep(.4 if available else 1.5)
            try:
                current = sources()
                if current == baseline and (sequence or not reuse):
                    continue
                if current != baseline:
                    time.sleep(.25)
                    current = sources()
                baseline = current
                sequence += 1
                busy.set()
                # Reload once on launch too, in case files changed while closed.
                request = dict(id=sequence, method="app.restart",
                    params=dict(appId=app_id,fullRestart=False,pause=False))
                proc.stdin.write(json.dumps([request]) + "\n")
                proc.stdin.flush()
                report("Hot reload requested " + str(sequence))
            except OSError:
                busy.clear()
        if available:
            kernel.FindCloseChangeNotification(handle)

    threading.Thread(target=watch, daemon=True).start()
    for line in proc.stdout:
        try:
            event = json.loads(line)[0]
            name = event.get("event")
            if name == "app.start":
                app_id = event["params"]["appId"]
            if name == "app.started":
                ready.set()
                report("修狗TV ready")
            if name == "app.stop":
                report("修狗TV closed")
            if "id" in event and "event" not in event:
                result = event.get("result",event.get("error"))
                report("Hot reload response " + str(result)[:250])
                if (isinstance(result, dict) and result.get("code") == 1
                        and "hot restart" in str(result.get("message","")).lower()
                        and isinstance(event["id"], int) and event["id"] > 0):
                    request = dict(id=-event["id"], method="app.restart",
                        params=dict(appId=app_id,fullRestart=True,pause=False))
                    proc.stdin.write(json.dumps([request]) + "\n")
                    proc.stdin.flush()
                    report("Hot restart requested after rejected reload")
                else:
                    busy.clear()
            if name == "app.log":
                line_text = event["params"].get("log","")
                for marker in ("EXCEPTION CAUGHT BY", "A RenderFlex overflowed", "Unhandled Exception", "Another exception was thrown"):
                    if marker in line_text:
                        report("Flutter error: " + marker)
                        break
            if name == "daemon.logMessage":
                report(str(event["params"].get("message",""))[:350])
        except (ValueError,TypeError,KeyError,IndexError,AttributeError):
            if not ready.is_set():
                report(line.strip()[:350])
    code = proc.wait()
    report("Session exit " + str(code))
    if code and not ready.is_set():
        raise RuntimeError("Flutter startup failed")

try:
    launch()
except Exception as e:
    report(str(e))
    ctypes.windll.user32.MessageBoxW(None, "修狗TV 启动失败，请查看 " + str(work/"windows-live.log"), "修狗TV", 16)
