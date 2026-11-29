"""Sign Ori in to Spotify again (after resetting the client secret, say).

Run on the Pi:   ori-spotify-signin
"""
import sys

from ori.core import config
from ori.core.ipc import IPCClient
from ori.services.spotify import SCOPES_FULL


def main():
    cfg = config.load()["spotify"]
    env = config.read_env_file(cfg["env_file"])
    if not env.get("SPOTIFY_CLIENT_ID"):
        print(f"Put SPOTIFY_CLIENT_ID, SPOTIFY_CLIENT_SECRET and SPOTIFY_REDIRECT_URI in {cfg['env_file']}")
        return 1
    from spotipy.oauth2 import SpotifyOAuth
    auth = SpotifyOAuth(
        client_id=env["SPOTIFY_CLIENT_ID"], client_secret=env.get("SPOTIFY_CLIENT_SECRET", ""),
        redirect_uri=env.get("SPOTIFY_REDIRECT_URI", "http://127.0.0.1:8888/callback"),
        scope=SCOPES_FULL,   # playback + reading your playlists, liked songs and history
        cache_path=cfg["cache_file"], open_browser=False, show_dialog=True)
    print("Open this link, approve, then paste the full address you land on:\n")
    print(auth.get_authorize_url())
    url = input("\nPaste here: ").strip()
    auth.get_access_token(auth.parse_response_code(url), as_dict=False)
    IPCClient(config.SOCKET_PATH, timeout=3).command("spotify.reload")
    print("Done. Spotify is signed in, and Ori can now browse your library.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
