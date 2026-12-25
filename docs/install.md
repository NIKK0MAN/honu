# Installing Honu

Before you start, ask the person who runs your Jellyfin server for its address. If it begins with `https://`, include that part. The server needs Jellyfin 12 or newer.

Download the file for your system from the [latest release](https://github.com/NIKK0MAN/honu/releases/latest). You only do this once. When a new version is ready, Home shows "Update ready", and Restart installs it.

- [Windows](#windows)
- [macOS](#macos)
- [Steam Deck and SteamOS](#steam-deck-and-steamos)
- [Other Linux](#other-linux)

## Windows

1. Run `Honu-Windows-Setup.exe`. It installs for your user only and doesn't need an administrator.
2. If Windows says "Windows protected your PC", click **More info**, then **Run anyway**.
3. When Windows asks which networks Honu may use, tick **Private networks** and click **Allow access**.

Step 3 lets Honu find music jams on your home network. If you click Cancel, you can still join jams you're invited to. The "Jam nearby" card just won't appear on that PC.

## macOS

1. Open `Honu.dmg` and drag **Honu** to **Applications**. Honu can't update itself from inside the DMG.
2. Open Honu. When macOS says it can't check it for malicious software, click **Done**.
3. Go to **System Settings › Privacy & Security** and click **Open Anyway** next to Honu.
4. When macOS asks if Honu may find devices on your local network, click **Allow**. Honu can't reach a server in your home without it.

You can change the last answer later in **System Settings › Privacy & Security › Local Network**.

## Steam Deck and SteamOS

1. Switch to **Desktop Mode** and download `Honu-x86_64.AppImage`.
2. Move it to a folder where it can stay, such as `Applications` in your home folder. Updates replace the file where it is.
3. Right-click it, choose **Properties › Permissions**, and tick **Is executable**.
4. In Steam, open **Games › Add a Non-Steam Game to My Library** and click **Browse**. Set the file type to **All Files**, pick the AppImage, and click **Add Selected Programs**.
5. Go back to **Gaming Mode** and open Honu from your library.

The controller works without any setup. If the buttons feel wrong, press the **Steam** button, open **Controller settings › Controller layout**, and pick the **Gamepad** template.

## Other Linux

Make the AppImage executable, then open it:

```sh
chmod +x Honu-x86_64.AppImage
./Honu-x86_64.AppImage
```

Keep it in one place so updates can replace it. SteamOS is the only Linux that Honu is tested on.
