# MufiZ installer website

This directory serves [install.mufi-lang.org](https://install.mufi-lang.org/).
The main page covers installation, verification, updates, and removal.
The theme selector offers System, Light, and Dark.
The 404 page uses the same theme and navigation.

## Preview locally

Run from the repository root:

```sh
python3 -m http.server 8000 --bind 127.0.0.1 --directory docs
```

Open [http://127.0.0.1:8000/](http://127.0.0.1:8000/). Check the light and
dark themes, the copy button, and the installer download. The 404 template can
be previewed at `/404.html`.

## Update the installer

Edit the root `installer.sh` first. Sync the web copy and check both scripts:

```sh
cp installer.sh docs/installer.sh
sh -n installer.sh
sh -n docs/installer.sh
cmp installer.sh docs/installer.sh
```

The Windows installer is maintained directly in `docs/installer.ps1`.

Keep the commands in `index.html` and the root README in sync with the
installer's help text. GitHub Pages serves the `docs/` directory, with the
custom domain recorded in `docs/CNAME`.

## Branding

The site uses the palette from the Mufi-lang homepage.
The logo and icon variants are unmodified assets from the
[Mufi-lang Branding repository](https://github.com/Mufi-Lang/Branding).
Artwork is licensed under [CC BY-SA 4.0](assets/branding/LICENSE).
