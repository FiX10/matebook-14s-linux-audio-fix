# Huawei MateBook 14s (2021) – Linux Audio Fix

If you installed Linux (Mint, Ubuntu, Pop!_OS, etc.) on a **Huawei MateBook 14s (2021 / HKD-WXX)** with the **Conexant CX11880** codec, you probably ran into the classic audio routing bug:
* Internal speakers are completely muted.
* Audio only plays if you force the output to Headphones, which breaks the keyboard volume keys.
* Existing daemon scripts use a continuous polling loop (every 0.3s–3s) that rewrites HDA verbs constantly, causing an annoying periodic white noise / faint hiss during silence.

### What this script does differently
Instead of polling on a timer, this self-contained script uses an **event-driven approach (`pactl subscribe`)**:
1. **Zero idle noise & zero polling:** It stays completely idle during silence and only applies the `hda-verb` fix when an audio stream starts/resumes or when the 3.5mm jack state changes.
2. **Full functionality:** Fixes internal speakers, keyboard volume keys, automatic 3.5mm headphone jack switching, and survives reboot, suspend, and hibernation.
3. **Safe & universal:** Automatically checks for the `Conexant CX11880` codec before touching anything, auto-detects any active desktop user/UID, forces `LC_ALL=C` (works on any system locale), and sets `snd_hda_intel power_save=0`.

### Usage
Save the script as `matebook-14s-audio-fix.sh` and run:

**Install:**
```bash
sudo bash matebook-14s-audio-fix.sh
```
*(Reboot once after installation so `power_save=0` takes full effect).*

**Uninstall:**
```bash
sudo bash matebook-14s-audio-fix.sh --uninstall
```

### Credits & Acknowledgments
* Based on `foofly/huawei-matebook-audio-fix`, forked from the original hardware reverse-engineering by `Smoren/huawei-ubuntu-sound-fix`.
* Refactored into a self-contained, event-driven systemd service (`pactl subscribe`) with AI assistance to eliminate polling loops and idle white noise.
