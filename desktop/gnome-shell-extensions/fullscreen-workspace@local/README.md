# Fullscreen Workspace (Local)

A single-purpose GNOME Shell 51 extension.

- Entering fullscreen moves the window to an empty workspace.
- Leaving fullscreen returns it to its original workspace.
- Independent windows opened on a fullscreen window's workspace move to that fullscreen window's original workspace, or the nearest other non-fullscreen workspace. Transient dialogs and newly fullscreened windows stay with their application.
- Maximizing and unmaximizing are ignored.
- While fullscreen, moving the pointer to the top 2 px of the primary monitor temporarily reveals the panel with an 80%-opaque black background (20% transparent) for readability. Moving away hides it again; open panel menus keep it visible.
- Normal panel visibility is never changed. This works with GNOME's panel and Simple Taskbar's Taskbar mode, without enabling Simple Taskbar's auto-hide or window-dodge features.
- If GNOME removes the original empty dynamic workspace, the window returns to the nearest occupied workspace instead.
- With **Workspaces on primary display only**, fullscreen windows on secondary monitors are left alone.

## Install and enable

Run `setup_desktop.sh` from the dotfiles repository. It syncs this directory to
`~/.local/share/gnome-shell/extensions/fullscreen-workspace@local/` and enables
the extension.

After installing new extension files, GNOME Shell on Wayland must be restarted
by logging out and back in. If necessary, enable it manually with:

```sh
gnome-extensions enable fullscreen-workspace@local
```

Check its status with:

```sh
gnome-extensions info fullscreen-workspace@local
```

Dynamic workspaces are recommended:

```sh
gsettings set org.gnome.mutter dynamic-workspaces true
```

## Disable

```sh
gnome-extensions disable fullscreen-workspace@local
```

No other extension files or system files are required.
