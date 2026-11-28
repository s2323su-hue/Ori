"""Sign Ori in to Google Calendar again.

Run on the Pi:   ori-google-signin
It prints a link. Open it on your phone or laptop, approve, and paste the
code/URL back when asked. The new token replaces the expired one.

Tip: if your Google Cloud OAuth app is still in "Testing", Google expires the
token every 7 days. In Google Cloud Console > OAuth consent screen, press
"Publish app" to stop that.
"""
import sys
from pathlib import Path

from ori.core import config


def main():
    cfg = config.load()["calendar"]
    creds_file = Path(cfg["credentials_file"])
    token_file = Path(cfg["token_file"])
    if not creds_file.exists():
        print(f"Missing {creds_file}. Download an OAuth 'Desktop app' client from Google Cloud Console.")
        return 1
    from google_auth_oauthlib.flow import InstalledAppFlow
    flow = InstalledAppFlow.from_client_secrets_file(
        str(creds_file), ["https://www.googleapis.com/auth/calendar.readonly",
                          "https://www.googleapis.com/auth/calendar.events"])
    print("A sign-in link will appear. If you're on SSH, first run on your laptop:\n"
          "   ssh -L 8085:localhost:8085 <your-pi>\nthen open the link there.\n")
    creds = flow.run_local_server(host="localhost", port=8085, open_browser=False,
                                  authorization_prompt_message="Open this link to sign in:\n{url}\n")
    token_file.write_text(creds.to_json())
    token_file.chmod(0o600)
    print(f"Saved {token_file}. Ori will pick it up within a minute (or restart: systemctl --user restart ori-ui).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
