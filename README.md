# MufiZ installer

Install MufiZ and the `mufizup` version manager on macOS, Linux, and Windows. The
[installer website](https://install.mufi-lang.org/) has the same commands
and a downloadable copy of the script.

## Install on macOS and Linux

```sh
curl -fsSL https://install.mufi-lang.org/installer.sh \
  -o mufiz-installer.sh &&
sudo sh ./mufiz-installer.sh install
```

The launchers are installed in `/usr/local/bin`. To install without `sudo`, run `sh ./mufiz-installer.sh --user install`. The
launchers go in `~/.local/bin`, which must be on your `PATH`.

Check the installation with:

```sh
mufiz --version
mufizup --help
```

If your shell cannot find the commands, try `/usr/local/bin/mufiz --version`
and `/usr/local/bin/mufizup --help`. If those work, add `/usr/local/bin` to
your shell's `PATH`. Rerun the install command if either launcher is missing.

You can also [download the script from GitHub](https://raw.githubusercontent.com/Mufi-Lang/installer/main/installer.sh)
and run `sudo sh ./installer.sh install` from the download directory.

## Install on Windows

In PowerShell, download and run the Windows installer:

```powershell
Invoke-WebRequest -UseBasicParsing -Uri https://install.mufi-lang.org/installer.ps1 -OutFile installer.ps1
powershell -ExecutionPolicy Bypass -File .\installer.ps1 install
```

The launchers are installed in `%LOCALAPPDATA%\MufiZ\bin` and added to
your user PATH. Open a new terminal and run `mufiz --version` and
`mufizup --help`. Use the same manager commands below without `sudo`.

## Use mufizup

| Command | What it does |
| --- | --- |
| `sudo mufizup install` | Restores both launchers and reuses the selected toolchain. A fresh install uses the latest stable release. |
| `sudo mufizup update` | Checks for the latest stable release and selects it. |
| `mufizup list-versions` | Lists published version tags. |
| `sudo mufizup install-version 0.11.0` | Selects a specific release, downloading it only if needed. |
| `sudo mufizup remove` | Removes both launchers and keeps your toolchains and WASM cache. |
| `mufizup --help` | Shows command usage. |

### Toolchains and recovery

Native compilers are stored by release under `~/.mufiz/toolchains/<version>/`.
The `~/.mufiz/default` file records the selected release. The `mufiz` launcher
runs that release and forwards arguments and the exit status.

If `mufizup` or the `mufiz` launcher goes missing, rerun the downloaded
installer with `install`. It restores both commands using your selected
toolchain. An existing standalone installation is migrated into the store
when detected. Use `mufizup update` to check for a newer release, or
`mufizup install-version <version>` to switch to a specific release.

### WASM compiler cache

Install, update, and install-version cache the release's WASI compiler at
`~/.mufiz/compilers/<version>/mufiz.wasm` when the release publishes it.
On macOS and Linux, a sudo install writes the cache as the account that
invoked sudo. On Windows, the cache uses `HOME` or `USERPROFILE`.

`mufiz pm docs` uses the cached version pinned by the project. Repeating
`mufizup update` can fill a missing cache even when the native compiler is
already current. Older cached releases are kept, including on uninstall.
If a release has no usable WASM asset or the download fails, the installer
reports a warning and keeps the native installation.

See the [website maintenance notes](docs/README.md) to preview the site and
update its copy of the installer.

### Full uninstall

`remove` keeps your toolchains. To delete them too, remove the `~/.mufiz`
directory afterwards.

## License

The installer is GPL v2.0, copyright 2024 MoKa Reads. Mufi-lang branding
artwork is distributed under [CC BY-SA 4.0](docs/assets/branding/LICENSE).
