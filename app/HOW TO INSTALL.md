# Putting Sunrise Press on your iPhone

**What you need:** your Mac with Xcode, your iPhone and its cable, and your
normal Apple ID. You don't pay Apple anything.

**The honest catch:** a free personal build stops opening after 7 days. Plug
the iPhone in and press ▶ again to renew it (Part 5). Your saved stories stay.

---

## Part 1: Open the project

1. Quit Xcode if it's open (**⌘ Q**). Close the old MorningInk project. You
   don't need it any more.
2. Double-click **SunrisePress.zip**. A **SunrisePress** folder appears.
3. Open it and double-click **SunrisePress.xcodeproj**. If Xcode asks, click
   **Trust and Open**.
4. Try it first in the pretend iPhone: choose **iPhone 18 Pro** at the top
   and press **▶**.

## Part 2: Choose your team (once)

1. In Xcode's left column, click the blue **SunrisePress** icon at the top.
2. If the middle says **No Selection**, click those words and choose
   **SunrisePress** under **TARGETS**.
3. Click **Signing & Capabilities**. Tick **Automatically manage signing**.
4. Next to **Team**, choose **your name (Personal Team)**. If your Apple ID
   isn't there, choose **Add an Account…** and sign in.

If red text says the **bundle identifier** isn't available, add a few of your
own letters to the end of the **Bundle Identifier** box and press Return.

## Part 3: Connect the iPhone and turn on Developer Mode

1. Plug in the iPhone and unlock it. If it asks **Trust This Computer?**, tap
   **Trust**.
2. At the top of Xcode, click the device name and choose **your iPhone**.
3. On the iPhone: **Settings → Privacy & Security → Developer Mode** (at the
   very bottom). Turn it on, tap **Restart**, then **Turn On** after the
   restart.
4. Wait while Xcode says "Preparing iPhone". The first time can take 5–10
   minutes.

## Part 4: Run it

1. Press **▶**. If your Mac asks for its password for the "login keychain",
   type it and click **Always Allow**.
2. If the iPhone says **Untrusted Developer**: **Settings → General → VPN &
   Device Management**, tap your Apple ID, then **Trust**.
3. Press **▶** again. Sunrise Press opens with a short welcome tour.

## Part 5: Every 7 days

Plug in the iPhone, open the project, make sure your iPhone is chosen at the
top, press **▶**.

## If something goes wrong

Take a screenshot of the red error (or the whole Xcode window) and send it to
me.
