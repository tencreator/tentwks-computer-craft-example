# Soundtrack Jukebox for CC: Tweaked

Centralised music control for **Soundtrack Speakers**. One controller tells every room what to play. Pocket computers work as remotes, and monitors work as touch screens.

This suite uses the Lua API in [docs.md](docs.md). Stock ComputerCraft speakers are not used.

## Install

On each computer, with HTTP enabled (the CC: Tweaked default):

```
wget run https://raw.githubusercontent.com/tencreator/tentwks-computer-craft-example/main/install.lua
```

The installer downloads the program, asks for a role, writes `/startup`, and reboots.

After that, each computer checks GitHub on boot and every 10 minutes. If a newer version is published, it downloads the files and reboots. Role and zone settings in `/sdjuke.cfg` are kept. The periodic check runs in the background so speaker nodes stay online while it downloads.

Other commands after the first download:

```
install.lua update
install.lua setup
install.lua uninstall
```

To turn auto-update off, set `autoUpdate = false` in `/sdjuke.cfg`.

If HTTP is disabled, copy this repository onto a floppy disk, put the disk in a drive, and run `install` from the disk.

The wget command works after these files are on GitHub `main`.

## Hardware

Use **advanced computers**, **advanced monitors**, and **advanced pocket computers** for colour and touch. Basic hardware still runs a monochrome layout.

| Role | What to build |
| --- | --- |
| Controller | Advanced computer + modem. Optional local speakers and monitors. |
| Zone node | Computer + modem + one or more Soundtrack Speakers attached to that computer (beside it, or on a wired modem network). |
| Pocket remote | Pocket computer with a wireless or ender modem upgrade. |
| Kiosk | Computer + modem + advanced monitor, or a monitor attached to the controller. |
| Standalone | Computer + speakers, no modem. Local playback only. |

Each zone node owns only the speakers attached to **that** computer. Room 1 and room 2 can play different songs.

Give every node a unique zone name, for example `room1`, `room2`, `kitchen`.

## Modems

The installer opens every attached modem, wireless or ender.

- **Ender modems** are recommended for a whole-base system. They have no distance limit.
- **Wireless modems** only reach nearby computers: about 64 blocks at ground level, farther at high altitude.

A pocket remote must stay in range of the controller. For a large house, put an ender modem on the controller, nodes, kiosks, and pockets.

## Example zoning

1. Controller computer in a central room, with an ender modem. Run the installer and choose **controller**.
2. In room 1, place a computer, ender modem, and two Soundtrack Speakers next to the computer. Install as **node**, zone `room1`.
3. In room 2, same hardware. Install as **node**, zone `room2`.
4. Pocket computer with ender modem. Install as **remote**.
5. Optional: advanced monitor on the controller, or a separate kiosk computer.

On the controller, pocket, or kiosk:

- Select `all` or one zone
- Open **Find**, search the catalog, tap a song to play it
- **Stop** / **Skip** / volume apply to the selected zone
- **Queue** adds songs for that zone

The controller is the only machine that sends playback commands. Nodes follow those commands and keep their attached speakers in sync.

## Controls

- Touch or click buttons on advanced computers, pockets, and monitors
- On Find, tap a song to select it, then use Play or Queue
- `1` Home, `2` Find, `3` Queue
- `/` starts search typing
- Space stops the selected zone
- Monitors are scaled to 0.5 automatically when the default 7x5 screen is too small

## Files

| Path | Purpose |
| --- | --- |
| `install.lua` | wget installer |
| `sdjuke/version` | Installed version stamp |
| `sdjuke/update.lua` | Auto-update from GitHub |
| `sdjuke/main.lua` | Boot and event loop |
| `sdjuke/controller.lua` | Zone registry and routing |
| `sdjuke/node.lua` | Room speaker node |
| `sdjuke/ui.lua` | Adaptive UI |
| `sdjuke/speakers.lua` | Attached speaker control |
| `sdjuke/net.lua` | Rednet protocol `sd_jukebox` |
| `docs.md` | Soundtrack Discs Lua API |

## Notes

- Catalog search needs the Soundtrack Discs catalog to be ready on the server.
- Nodes ignore other rooms' speakers, even if `listSpeakers()` can see them.
- Playlists are managed by the jukebox so multi-speaker rooms stay together on skip and song end.
- Computers already running 1.0.0 need one more `wget run` of the installer to receive the updater. After that, updates apply automatically.
