# Sunrise Press home server

This folder is the server for the Sunrise Press app. It runs on your iMac.

## Step 1: start it and check it works

1. Put this folder somewhere it can stay, for example your home folder.
2. Double-click **start.command**.
   - The first time, macOS may say it can't be opened. If so, right-click it,
     choose **Open**, then **Open** again.
   - A Terminal window opens and says "Sunrise Press server is running".
     Leave that window open. Closing it stops the server.
3. In Safari on the iMac, open: http://127.0.0.1:8787/api/health
   You should see a line starting with {"ok": true

That's it for step 1. The app can't reach it yet; that's step 2 (Cloudflare Tunnel).

## What's in here

- server.py: the server (only uses what comes with macOS, nothing to install)
- config.json: settings, made the first time it starts
  - anyone_can_publish: false = only you can write stories for now
  - stories_per_day: 3, reports_to_hide: 3
- data/: the accounts, stories, likes and pictures. Back this folder up.

## Good to know

- The first account made in the app becomes the editor. Make yours first.
- Without a Claude API key, stories from other writers wait for you to
  approve or reject them in the app. Your own stories publish straight away.
- Passwords are stored scrambled (hashed), never as plain text.
- The server only listens on this iMac. Nobody else can reach it until the
  tunnel is set up, and the tunnel never opens ports on your router.
