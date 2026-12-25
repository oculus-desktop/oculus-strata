# Strata

Snapshots of your home folder for Oculus Desktop. Get back files you deleted or changed, browse your home as it was,
or roll all of it back at the next restart. Snapshots are on the same disk, so they are not a backup.

## Parts

- `src/`: the app (Vala, Granite). Its sandbox can reach only its own service and its own timers.
  It also answers `com.oculusdesktop.strata.Snapshots` (create, list, restore; `src/SnapshotsApi.vala`) on its own
  bus name, for `oculus-agent`, which the service would refuse. A call starts the app without a window.
- `service/strata-service`: the two user services, `manager` (serves the app) and `snapshot` (run by timers).
- `service/strata-helper`: what runs as root, only through the actions in `data/policy.ini`.
- `data/policy.ini`: what the computer installs, and what Software shows. See `oculus-app-services`.

Needs a home folder that is a btrfs subvolume (encrypted accounts) and a system-wide install.

## Build and test

```bash
meson setup build
ninja -C build
meson test -C build
```

The services and helper are tested against btrfs in a virtual machine, not by `meson test`.
