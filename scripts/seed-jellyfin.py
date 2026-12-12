"""Populate a fresh, isolated loopback Jellyfin instance with generated samples only."""
import json
import pathlib
import secrets
import urllib.parse
import urllib.request

root = pathlib.Path(__file__).resolve().parents[1] / ".local/jf"
url = "http://127.0.0.1:18792"
headers = {"Authorization": 'MediaBrowser Client="Fixture", Device="Mac", DeviceId="local-seed", Version="1"'}
headers["Content-Type"] = "application/json"


def call(path, body=None, **query):
    address = url + path + "?" + urllib.parse.urlencode(query)
    data = None if body is None else json.dumps(body).encode()
    with urllib.request.urlopen(urllib.request.Request(address, data=data, headers=headers), timeout=12) as res:
        return json.loads(res.read() or b"null")


info = call("/System/Info/Public")
if info.get("StartupWizardCompleted") or not (root/"config/network.xml").exists():
    raise SystemExit("Require a fresh local test server")
secret = root/"test-password"
secret.touch(mode=0o600, exist_ok=False)
secret.write_text(secrets.token_urlsafe(20))
call("/Startup/Configuration", dict(ServerName="Player Tests", UICulture="en-US",
                                    MetadataCountryCode="US", PreferredMetadataLanguage="en"))
call("/Startup/User")
call("/Startup/User", dict(Name="Fixture", Password=secret.read_text()))
call("/Startup/RemoteAccess", dict(EnableRemoteAccess=False, EnableAutomaticPortMapping=False))
call("/Startup/Complete", {})
session = call("/Users/AuthenticateByName", dict(Username="Fixture", Pw=secret.read_text()))
headers["Authorization"] += ', Token="' + session["AccessToken"] + '"'
for name, kind in [("Movies", "movies"), ("Shows", "tvshows")]:
    options = dict(EnableInternetProviders=False, EnableRealtimeMonitor=False,
                   EnableChapterImageExtraction=False, EnableTrickplayImageExtraction=False,
                   PathInfos=[dict(Path=str(root/name))],
                   TypeOptions=[dict(Type=t, MetadataFetchers=[], ImageFetchers=[]) for t in
                                ["Movie", "Season", "Episode", "Series"]])
    call("/Library/VirtualFolders", dict(LibraryOptions=options), name=name,
         collectionType=kind, refreshLibrary="false")
call("/Library/Refresh", {})
call("/Sessions/Logout", {})
print("Fixture library scan started.")
