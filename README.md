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

Both commands are installed in `/usr/local/bin`. Check the installation with:

```sh
mufiz --version
mufizup --help
```

If your shell cannot find the commands, try `/usr/local/bin/mufiz --version`
and `/usr/local/bin/mufizup --help`. If those work, add `/usr/local/bin` to
your shell's `PATH`. If `mufizup` is missing, rerun the install command.

You can also [download the script from GitHub](https://raw.githubusercontent.com/Mufi-Lang/installer/main/installer.sh)
and run `sudo sh ./installer.sh install` from the download directory.

## Install on Windows

In PowerShell, download and run the Windows installer:

```powershell
Invoke-WebRequest -UseBasicParsing -Uri https://install.mufi-lang.org/installer.ps1 -OutFile installer.ps1
.\installer.ps1 install
```

Both commands are installed in `%LOCALAPPDATA%\MufiZ\bin` and added to
your user PATH. Open a new terminal and run `mufiz --version` and
`mufizup --help`. Use the same manager commands below without `sudo`.

## Use mufizup

| Command | What it does |
| --- | --- |
| `sudo mufizup install` | Installs the latest stable release and the version manager. |
| `sudo mufizup update` | Updates an existing script installation. |
| `mufizup list-versions` | Lists published version tags. |
| `sudo mufizup install-version 0.11.0` | Installs a specific release. |
| `sudo mufizup remove` | Removes both installed commands. |
| `mufizup --help` | Shows command usage. |

See the [website maintenance notes](docs/README.md) to preview the site and
update its copy of the installer.

## License

The installer is GPL v2.0, copyright 2024 MoKa Reads. Mufi-lang branding
artwork is distributed under [CC BY-SA 4.0](docs/assets/branding/LICENSE).
