"""Select compatible Apple Simulator devices for Player."""
import json
import subprocess


def output(*args):
    return subprocess.check_output(args, text=True).strip()


def sim(*args):
    return output("xcrun", "simctl", *args)


def destination(kind, platform, accessibility=False):
    runtimes = json.loads(sim("list", "runtimes", "-j"))["runtimes"]
    options = [r for r in runtimes if r["isAvailable"] and r.get("platform") == platform
               and int(r["version"].split(".")[0]) >= 26]
    if not options:
        raise SystemExit(f"Install a compatible {platform} simulator runtime in Xcode.")
    runtime = max(options, key=lambda r: tuple(map(int, r["version"].split("."))))
    family = {"phone": "iPhone", "pad": "iPad", "tv": "Apple TV"}[kind]
    models = [d for d in runtime["supportedDeviceTypes"] if d["name"].startswith(family)]
    if not models:
        raise SystemExit(f"No compatible {family} model for {runtime['name']}.")
    preferred = {"phone": "iPhone 17 Pro", "pad": "iPad Pro 11-inch (M4)", "tv": "Apple TV 4K (3rd generation) (at 1080p)"}
    if accessibility:
        preferred["phone"] = "iPhone SE (3rd generation)"
    model = next((d for d in models if d["name"] == preferred[kind]), models[0])
    return runtime, model
